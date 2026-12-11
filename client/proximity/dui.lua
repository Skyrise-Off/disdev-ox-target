-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- The DUI page of the prompt and list (contract: docs/DUI-CONTRACT.md, version 1), the dot texture, the glyphs
-- and a native text fallback when the DUI cannot be created (UI.md §2.10).
-- Messages are only sent on state changes, never per frame.

local settings = require 'client.proximity.settings'

local dui = {}

local TXD_NAME = 'ox_target_prox'
local PROMPT_TXN = 'prompt'
local DOT_TXN = 'dot'
local KEYCAP_TXN = 'keycap'
local DUI_W, DUI_H = 1024, 512
local DOT_RING_RATIO = 64 / 36 -- the visible ring (10 px at 1080p) uses the centre 36 px of the 64 px image
local DOT_PX = 10

local cfg
local duiObject, txd
local status = 'none' -- none | creating | waiting | ready | fallback
local availableAt
local frame = 0
local showFrom = 0
local lastConfig = {}
local lastGlyph
local metrics = { at = -1 }
local dotR, dotG, dotB = 255, 255, 255

---------------------------------------------------------------- pure helpers (tested offline)

---Scale factor u and DUI density r (contract §1).
function dui.scaleFor(screenH, scaleConvar)
    local u = math.min(2.0, math.max(0.8, screenH / 1080)) * scaleConvar
    local r = math.min(math.ceil(u * 2) / 2, 2)
    if r < 1 then r = 1 end
    return u, r
end

---Anchor point of the composition in physical DUI pixels (contract §1).
function dui.anchorPx(flipX, flipY)
    return flipX and 960 or 64, flipY and 448 or 64
end

---Sprite size and centre offset from the anchor, normalised to the screen.
---@return number w, number h, number dx, number dy
function dui.spriteGeometry(screenW, screenH, u, r, flipX, flipY)
    local ax, ay = dui.anchorPx(flipX, flipY)
    local k = u / r

    return DUI_W * k / screenW, DUI_H * k / screenH, (DUI_W / 2 - ax) * k / screenW, (DUI_H / 2 - ay) * k / screenH
end

---Cuts a label to settings.LABEL_MAX utf8 characters (never in the middle of a character).
function dui.cutLabel(label)
    if type(label) ~= 'string' then label = tostring(label or '') end

    local ok, len = pcall(utf8.len, label)

    if not ok or not len then
        return label:sub(1, settings.LABEL_MAX)
    end

    if len <= settings.LABEL_MAX then return label end

    return label:sub(1, utf8.offset(label, settings.LABEL_MAX + 1) - 1)
end

---Text for the native fallback (security audit): cut to LABEL_MAX utf8 characters and without the game's text
---codes (~r~, ~h~, ~n~, ~INPUT_…~): every « ~ » is removed, so a label never formats or injects anything.
---@param label any
---@param upper boolean
---@return string
function dui.fallbackText(label, upper)
    local text = dui.cutLabel(label):gsub('~', '')
    if upper then text = text:upper() end
    return text
end

-- built-in vehicle options (client/defaults.lua, kept as upstream): short label and clearer icon on the prompt
local CAR_DOOR = { 'vehicle_door', 'dd:car-door' } -- dd: = icon drawn by DisDev (web/prompt/glyphs)
local VEHICLE_OPTIONS = {
    ['ox_target:driverF'] = CAR_DOOR,
    ['ox_target:passengerF'] = CAR_DOOR,
    ['ox_target:driverR'] = CAR_DOOR,
    ['ox_target:passengerR'] = CAR_DOOR,
    ['ox_target:bonnet'] = { 'vehicle_hood', 'fa-solid fa-car' },
    ['ox_target:trunk'] = { 'vehicle_trunk', 'fa-solid fa-car-rear' },
}

---Option as sent to the page (contract §2 Option).
function dui.optionPayload(option, holdAsPress)
    if option.name == 'builtin:goback' then
        return { label = dui.cutLabel(option.label), back = true }
    end

    local builtin = VEHICLE_OPTIONS[option.name]
    if builtin and option.resource == 'ox_target' then
        return { label = dui.cutLabel(locale(builtin[1])), icon = builtin[2] }
    end

    return {
        label = dui.cutLabel(option.label),
        icon = type(option.icon) == 'string' and option.icon or nil,
        iconColor = type(option.iconColor) == 'string' and option.iconColor or nil,
        hold = settings.holdDuration(option, holdAsPress),
        inspect = option.inspect == true or nil,
    }
end

-- keyboard names of `b_<code>` instructional buttons (best effort, unknown codes fall back to the convar key)
local KB_CODES = {
    ['1000'] = 'kb:shift', ['1001'] = 'kb:shift', ['1002'] = 'kb:tab', ['1003'] = 'kb:enter', ['1004'] = 'kb:backspace',
    ['1013'] = 'kb:ctrl', ['1014'] = 'kb:ctrl', ['1015'] = 'kb:alt', ['1016'] = 'kb:alt', ['2000'] = 'kb:space',
    ['100'] = 'mouse:left', ['101'] = 'mouse:right', ['102'] = 'mouse:middle',
    ['115'] = 'mouse:wheel', ['116'] = 'mouse:wheel',
    ['194'] = 'kb:up', ['195'] = 'kb:down', ['196'] = 'kb:left', ['197'] = 'kb:right',
}

-- gamepad icon ids (docs/fivem/game-references/instructional-buttons.md, « Icon list »)
local PAD_ICONS = {
    [4] = 'pad:dpad-up', [5] = 'pad:dpad-down', [6] = 'pad:dpad-left', [7] = 'pad:dpad-right',
    [16] = 'pad:stick-l-press', [17] = 'pad:stick-l-press', [25] = 'pad:stick-r-press', [26] = 'pad:stick-r-press',
    [30] = 'pad:face-south', [31] = 'pad:face-east', [32] = 'pad:face-west', [33] = 'pad:face-north',
    [34] = 'pad:bumper-r', [35] = 'pad:trigger-l', [36] = 'pad:bumper-r', [37] = 'pad:trigger-r',
    [38] = 'pad:menu', [39] = 'pad:view',
}

-- PAD_DIGITALBUTTON names (input mapper ids) -> glyph
local PAD_NAMES = {
    LUP_INDEX = 'pad:dpad-up', LDOWN_INDEX = 'pad:dpad-down', LLEFT_INDEX = 'pad:dpad-left',
    LRIGHT_INDEX = 'pad:dpad-right', RUP_INDEX = 'pad:face-north', RDOWN_INDEX = 'pad:face-south',
    RLEFT_INDEX = 'pad:face-west', RRIGHT_INDEX = 'pad:face-east', L1_INDEX = 'pad:bumper-l',
    R1_INDEX = 'pad:bumper-r', L2_INDEX = 'pad:trigger-l', R2_INDEX = 'pad:trigger-r', L3_INDEX = 'pad:stick-l-press',
    R3_INDEX = 'pad:stick-r-press', START_INDEX = 'pad:menu', SELECT_INDEX = 'pad:view',
}

-- KEYBOARD mapper ids -> glyph (for the convar default when the game gives an unknown code)
local KB_NAMES = {
    RETURN = 'kb:enter', SPACE = 'kb:space', BACK = 'kb:backspace', TAB = 'kb:tab', LSHIFT = 'kb:shift',
    RSHIFT = 'kb:shift', LCONTROL = 'kb:ctrl', RCONTROL = 'kb:ctrl', LMENU = 'kb:alt', RMENU = 'kb:alt',
    UP = 'kb:up', DOWN = 'kb:down', LEFT = 'kb:left', RIGHT = 'kb:right',
}

local NAMED_TEXT = {
    ['kb:enter'] = 'key_enter', ['kb:space'] = 'key_space', ['kb:backspace'] = 'key_backspace',
    ['kb:shift'] = 'key_shift', ['kb:ctrl'] = 'key_ctrl', ['kb:alt'] = 'key_alt', ['kb:tab'] = 'key_tab',
}

---Glyph id for the key currently bound (contract §3).
---@param instructional string result of GetControlInstructionalButton ('t_E', 'b_1015', ...)
---@param usingKeyboard boolean
---@param defaultKey string convar ox_target:interactKey
---@param defaultPad string convar ox_target:interactPad
---@return string id, string? text
function dui.glyphFor(instructional, usingKeyboard, defaultKey, defaultPad)
    instructional = type(instructional) == 'string' and instructional or ''
    local prefix, value = instructional:sub(1, 2), instructional:sub(3)

    if not usingKeyboard then
        local code = prefix == 'b_' and tonumber(value)

        if code and PAD_ICONS[code] then return PAD_ICONS[code] end

        return PAD_NAMES[defaultPad] or 'pad:dpad-right'
    end

    if prefix == 't_' and value ~= '' then
        return 'kb:' .. value:upper()
    end

    if prefix == 'b_' and KB_CODES[value] then
        return KB_CODES[value]
    end

    local named = KB_NAMES[defaultKey]
    if named then return named end

    if defaultKey:match('^%w+$') and #defaultKey <= 4 then return 'kb:' .. defaultKey:upper() end

    return 'raw:' .. (value ~= '' and value or '?')
end

---Glyph of the enter-vehicle control (F, Y on a gamepad) for the "get in" line under a door prompt.
---@param control integer
---@return string id, string? text
function dui.controlGlyph(control)
    local id, text = dui.glyphFor(GetControlInstructionalButton(0, control, true), IsUsingKeyboard(0), 'F', 'RUP_INDEX')
    local key = dui.namedKeyText(id)
    if key then text = locale(key) end

    return id, text
end

---Translation key of the pill text of a named key (nil for letters, arrows, mouse, pad).
function dui.namedKeyText(id)
    return NAMED_TEXT[id]
end

---------------------------------------------------------------- lifecycle (game only)

function dui.init(s)
    cfg = s
    txd = CreateRuntimeTxd(TXD_NAME)
    CreateRuntimeTextureFromImage(txd, DOT_TXN, 'web/prompt/sprites/dot_64.png')
    CreateRuntimeTextureFromImage(txd, KEYCAP_TXN, 'web/prompt/sprites/keycap_fallback.png')

    -- optional page -> Lua notifications (contract §5); harmless if the page cannot reach them
    RegisterNUICallback('proximityReady', function(_, cb)
        cb(1)
        if status == 'waiting' then status = 'ready' end
    end)

    RegisterNUICallback('proximityPainted', function(_, cb)
        cb(1)
    end)

    -- measured width of the composition right of the anchor (logical px), used for the flipX threshold
    RegisterNUICallback('proximityLayout', function(data, cb)
        cb(1)
        local width = type(data) == 'table' and tonumber(data.width)
        if width then dui.layoutWidth = math.max(0, math.min(width, settings.COMPOSITION_MAX_W)) end
    end)
end

local function sendRaw(msg)
    if duiObject then SendDuiMessage(duiObject, json.encode(msg)) end
end

local function currentConfig()
    local _, screenH = GetActualScreenResolution()
    local _, r = dui.scaleFor(screenH, cfg.scale)

    return {
        density = r,
        accent = cfg.accent or '#A78BFA',
        color = cfg.color or '#FFFFFF',
        textColor = cfg.textColor or '#FFFFFF',
        backgroundColor = cfg.backgroundColor or '#0C0C12',
        reducedMotion = cfg.reducedMotion,
        uppercase = cfg.uppercase,
        backdrop = cfg.backdrop,
        alwaysLabel = cfg.alwaysLabel,
        lang = lib.getLocaleKey and lib.getLocaleKey() or 'en',
        texts = { goBack = locale('go_back'), close = locale('close_list'), hold = locale('hold_hint') },
    }
end

---The colours changed (convars or Admin Center): the dots and the page follow at once.
function dui.recolor()
    dotR, dotG, dotB = settings.rgb(cfg.color)
    if next(lastConfig) then dui.syncConfig() end
end

---Sends the config fields that changed since the last time (contract: config is partial).
function dui.syncConfig()
    if not duiObject then return end

    local now = currentConfig()
    ---@type table<string, any>
    local diff, changed = { action = 'config' }, false

    for k, v in pairs(now) do
        local old = lastConfig[k]
        local same = old == v

        if type(v) == 'table' and type(old) == 'table' then
            same = json.encode(v) == json.encode(old)
        end

        if not same then
            diff[k] = v
            lastConfig[k] = v
            changed = true
        end
    end

    if changed then sendRaw(diff) end
end

---Creates the DUI on first need (kept for the life of the resource).
function dui.ensure()
    if status ~= 'none' then return end

    status = 'creating'

    CreateThread(function()
        duiObject = CreateDui(('nui://%s/web/prompt/index.html'):format(GetCurrentResourceName()), DUI_W, DUI_H)
        local started = GetGameTimer()

        while not IsDuiAvailable(duiObject) do
            if GetGameTimer() - started > settings.DUI_TIMEOUT_MS then
                status = 'fallback'
                warn('ox_target: the prompt page (DUI) did not start, using the native text fallback')
                return
            end

            Wait(50)
        end

        CreateRuntimeTextureFromDuiHandle(txd, PROMPT_TXN, GetDuiHandle(duiObject))
        availableAt = GetGameTimer()
        status = 'waiting'
        lastConfig = {}
        lastGlyph = nil
        dui.syncConfig()

        Wait(settings.DUI_READY_FALLBACK_MS)

        if status == 'waiting' then status = 'ready' end
    end)
end

---True once prompts may be shown (fonts loaded or fallback wait elapsed).
function dui.isReady()
    return status == 'ready'
end

function dui.isFallback()
    return status == 'fallback'
end

function dui.destroy()
    if duiObject then
        DestroyDui(duiObject)
        duiObject = nil
    end

    status = 'none'
end

---------------------------------------------------------------- messages

---Sends a message. Content messages keep the sprite hidden for REPAINT_FRAMES (contract « Repaint rule »).
---@param msg table
---@param content boolean
function dui.send(msg, content)
    if not duiObject then return end

    sendRaw(msg)

    if content then showFrom = frame + settings.REPAINT_FRAMES end
    if msg.action == 'prompt' or msg.action == 'list' or msg.action == 'glyph' then dui.layoutWidth = nil end
end

---Updates the key glyph if the device or binding changed (only sends on change).
function dui.updateGlyph(keybind)
    local id, text = dui.glyphFor(GetControlInstructionalButton(0, keybind.hash, true), IsUsingKeyboard(0),
        cfg.interactKey, cfg.interactPad)

    local key = dui.namedKeyText(id)
    if key then text = locale(key) end

    local sig = id .. '|' .. (text or '')
    if sig == lastGlyph then return id, text end

    lastGlyph = sig
    dui.glyphId, dui.glyphText = id, text
    dui.send({ action = 'glyph', id = id, text = text }, true)

    return id, text
end

---------------------------------------------------------------- drawing

---Per-frame bookkeeping; returns false while fresh content is not painted yet.
function dui.tick()
    frame = frame + 1
    return frame >= showFrom
end

local function refreshMetrics(now)
    if now - metrics.at < 500 then return metrics end

    local w, h = GetActualScreenResolution()

    if w ~= metrics.screenW or h ~= metrics.screenH then
        metrics.screenW, metrics.screenH = w, h
        metrics.u, metrics.r = dui.scaleFor(h, cfg.scale)
        metrics.dotW = DOT_PX * metrics.u * DOT_RING_RATIO / w
        metrics.dotH = DOT_PX * metrics.u * DOT_RING_RATIO / h

        if lastConfig.density and lastConfig.density ~= metrics.r then dui.syncConfig() end
    end

    metrics.safe = (1 - GetSafeZoneSize()) / 2
    metrics.at = now
    return metrics
end

function dui.metrics(now)
    return refreshMetrics(now)
end

---Draws a dot at a world position (caller has set nothing; this sets and keeps the draw origin).
function dui.drawDot(coords, alpha, sizeScale, now)
    local m = refreshMetrics(now)
    local s = sizeScale or 1
    SetDrawOrigin(coords.x, coords.y, coords.z, 0)
    DrawSprite(TXD_NAME, DOT_TXN, 0.0, 0.0, m.dotW * s, m.dotH * s, 0.0, dotR, dotG, dotB, math.floor(alpha * 255))
end

---Draws the prompt / list sprite. coords = nil draws the fixed prompt (large zones) at the bottom centre.
function dui.drawPrompt(coords, alpha, scale, flipX, flipY, now)
    if not duiObject then return end

    local m = refreshMetrics(now)
    local w, h, dx, dy = dui.spriteGeometry(m.screenW, m.screenH, m.u, m.r, flipX, flipY)
    local s = scale or 1
    local a = math.floor(alpha * 255)

    if coords then
        SetDrawOrigin(coords.x, coords.y, coords.z, 0)
        DrawSprite(TXD_NAME, PROMPT_TXN, dx * s, dy * s, w * s, h * s, 0.0, 255, 255, 255, a)
    else
        DrawSprite(TXD_NAME, PROMPT_TXN, 0.42 + dx * s, 0.86 + dy * s, w * s, h * s, 0.0, 255, 255, 255, a)
    end
end

---Native fallback: key cap sprite + native text (only used when the DUI never started).
function dui.drawFallback(coords, alpha, keyText, label, more)
    local m = refreshMetrics(GetGameTimer())
    local a = math.floor(alpha * 255)
    local capW, capH = 26 * m.u / m.screenW * (64 / 52), 26 * m.u / m.screenH * (64 / 52)
    local x, y = 0.0, 0.0

    if coords then
        SetDrawOrigin(coords.x, coords.y, coords.z, 0)
    else
        x, y = 0.42, 0.86
    end

    DrawSprite(TXD_NAME, KEYCAP_TXN, x, y, capW, capH, 0.0, 255, 255, 255, a)

    local textScale = 0.35 * m.u

    SetTextFont(4)
    SetTextScale(textScale, textScale)
    SetTextColour(255, 255, 255, a)
    SetTextOutline()
    SetTextCentre(true)
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(dui.fallbackText(keyText or 'E', false))
    EndTextCommandDisplayText(x, y - capH * 0.32)

    SetTextFont(4)
    SetTextScale(textScale, textScale)
    SetTextColour(255, 255, 255, a)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(dui.fallbackText(label, cfg.uppercase) .. (more and '  ...' or ''))
    EndTextCommandDisplayText(x + capW * 0.7, y - capH * 0.32)
end

return dui
