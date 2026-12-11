-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Draw thread (SPEC §8.1): runs only while a dot or a prompt is on screen, stops 1 s after the last one.
-- Two speeds: `think` (10 to 20 times a second) decides what is shown, `frame` (every frame) only draws, fades and
-- reads the keys. A new native call belongs in `think` unless the game needs it every frame.
-- No SendNuiMessage and no SendDuiMessage per frame: the page only hears about state changes.

local settings = require 'client.proximity.settings'
local anchors = require 'client.proximity.anchors'
local focus = require 'client.proximity.focus'
local scan = require 'client.proximity.scan'
local dui = require 'client.proximity.dui'
local input = require 'client.proximity.input'

local draw = {}

local ctx, cfg
local running = false
local picked = {} -- anchors chosen to show a dot

local COMPOSITION_W = settings.COMPOSITION_MAX_W -- logical px right of the anchor, upper bound (contract §4)
local ROW_PITCH = 32
local FLIP_MARGIN = 48
local SAFE_INSET = 24
local DIMMED = 0.30
local DOT_MAX_ALPHA = 0.85

function draw.init(c)
    ctx, cfg = c, c.cfg
end

---------------------------------------------------------------- pure helpers (tested offline)

---Width of the composition right of the anchor (logical px), estimated from the content when the page has not
---measured it yet (contract §5 proximityLayout): key cap, badges and ~10 px per label character, capped.
function draw.compositionWidth(options, listOpen, more, keyText)
    local keyHalf = 13
    if keyText and utf8.len(keyText) and utf8.len(keyText) > 1 then keyHalf = math.max(13, (utf8.len(keyText) * 9 + 16) / 2) end
    local width = 0
    local rows = listOpen and #options or math.min(#options, 1)

    for i = 1, rows do
        local o = options[i]
        local half = keyHalf
        if o.hold then half = math.max(half + 4, 17) end
        local chars = type(o.label) == 'string' and (utf8.len(o.label) or #o.label) or 0
        local w = half + 6 + (o.icon and 30 or 0) + ((more and i == 1 and not listOpen) and 28 or 0)
            + math.min(chars * 10, 304) + 8
        if w > width then width = w end
    end

    return math.min(width, COMPOSITION_W)
end

---Flip hysteresis (UI.md §5.3): flip when the far edge passes the limit, unflip only with `margin` of room.
---@param flipped boolean
---@param edge number far edge of the composition when not flipped (px)
---@param limit number safe zone edge (px)
---@param margin number
function draw.flip(flipped, edge, limit, margin)
    if flipped then return edge + margin > limit end
    return edge > limit
end

---Moves `value` toward `target` by `dt / duration` (linear fade).
function draw.approach(value, target, dt, duration)
    if duration <= 0 then return target end

    local step = dt / duration

    if value < target then
        value = value + step
        return value > target and target or value
    end

    value = value - step
    return value < target and target or value
end

---An open list closes as soon as the player walks away from it: `LIST_LEAVE` beyond the closest approach since it
---opened. Relative on purpose: a fixed distance could close a list the moment it opens.
---@param nearest number? closest distance since the list opened (nil = just opened)
---@param distance number
---@return number nearest, boolean leave
function draw.listLeave(nearest, distance)
    nearest = math.min(nearest or distance, distance)
    return nearest, distance - nearest > settings.LIST_LEAVE
end

local function byCentre(a, b) return a.centre2 < b.centre2 end

---Picks the dots to draw: sorted by distance to the screen centre, merged when closer than DOT_MERGE_PX.
---@param list table[] anchors with sx, sy (normalised screen coords)
---@param budget integer
---@param screenW number
---@param screenH number
---@param out table[]
function draw.pickDots(list, budget, screenW, screenH, out)
    -- sort key computed once per dot, comparator shared (no closure per frame)
    for i = 1, #list do
        local a = list[i]
        local cx, cy = a.sx - 0.5, a.sy - 0.5
        a.centre2 = cx * cx + cy * cy
    end

    table.sort(list, byCentre)

    local n = 0
    local merge2 = settings.DOT_MERGE_PX ^ 2

    for i = 1, #list do
        if n >= budget then break end

        local a = list[i]
        local keep = true

        for j = 1, n do
            local b = out[j]
            local dx, dy = (a.sx - b.sx) * screenW, (a.sy - b.sy) * screenH

            if dx * dx + dy * dy < merge2 then
                keep = false
                break
            end
        end

        if keep then
            n = n + 1
            out[n] = a
        end
    end

    for i = #out, n + 1, -1 do out[i] = nil end

    return out
end

local function addExtra(out, n, extra)
    if not extra or extra.dead then return n end

    for i = 1, n do
        if out[i] == extra then return n end
    end

    n = n + 1
    out[n] = extra
    return n
end

---Anchors updated this frame: the scan's draw list, plus the displayed and focused anchors when missing.
---@param drawList table[]
---@param displayed? table
---@param focused? table
---@param out table[]
function draw.workList(drawList, displayed, focused, out)
    local n = #drawList

    for i = 1, n do out[i] = drawList[i] end
    for i = #out, n + 1, -1 do out[i] = nil end

    n = addExtra(out, n, displayed)
    addExtra(out, n, focused)

    return out
end

---------------------------------------------------------------- state helpers

local function optionKey(option)
    if option.name == 'builtin:goback' then return 'back:' .. tostring(option.menuName) end
    return tostring(option) .. '|' .. tostring(option.label)
end

local function contentSignature()
    local second = ctx.secondLine
    local parts = { ctx.listOpen and ('L' .. (ctx.listKind or '')) or 'P', type(second) == 'number' and 'F' or '' }

    if type(second) == 'table' then
        for i = 1, #second do
            parts[#parts + 1] = 'F' .. optionKey(second[i])
        end
    end

    for i = 1, #ctx.options do
        parts[#parts + 1] = optionKey(ctx.options[i])
    end

    return table.concat(parts, ';')
end

local function sendContent()
    local options = ctx.options

    if ctx.listOpen then
        local payload = {}

        for i = 1, #options do
            payload[i] = dui.optionPayload(options[i], cfg.holdAsPress)
        end

        -- a list opened with F shows F on its key cap
        local glyph, glyphText = dui.glyphId, dui.glyphText
        if ctx.listKind == 'secondary' then glyph, glyphText = dui.controlGlyph(input.ENTER) end

        dui.send({
            action = 'list',
            glyph = glyph,
            glyphText = glyphText,
            options = payload,
            index = ctx.index - 1,
            submenu = (ctx.submenuChange and not ctx.listFresh) or nil,
            disabled = ctx.unavailable or nil,
            flipX = ctx.flipX or nil,
            flipY = ctx.flipY or nil,
        }, true)
    else
        local enter
        local second = ctx.secondLine

        if second then
            local id, text = dui.controlGlyph(input.ENTER)
            local option = type(second) == 'table' and dui.optionPayload(second[1], true) or nil
            enter = {
                glyph = id,
                glyphText = text,
                label = option and option.label or locale('enter_seat'),
                icon = option and option.icon or (not option and 'fa-solid fa-right-to-bracket') or nil,
                more = option and #second > 1 or nil,
            }
        end

        dui.send({
            action = 'prompt',
            enter = enter,
            option = dui.optionPayload(options[1], cfg.holdAsPress),
            more = #options > 1,
            disabled = ctx.unavailable or nil,
            flipX = ctx.flipX or nil,
            glyph = dui.glyphId,
            glyphText = dui.glyphText,
        }, true)
    end

    ctx.submenuChange, ctx.listFresh = false, false
end

local function hidePrompt()
    if ctx.hold then input.cancelHold() end
    input.closeList()

    if ctx.displayed or ctx.alpha > 0 then dui.send({ action = 'hide' }, true) end

    ctx.displayed, ctx.alpha, ctx.signature, ctx.shown = nil, 0, nil, false
    ctx.signedStamp, ctx.signedList, ctx.paintedSignature = nil, nil, nil
    ctx.flipX, ctx.flipY, ctx.drawFlipX, ctx.drawFlipY = false, false, false, false
    table.wipe(ctx.options)
end

---Hides everything at once (gate closed, mode change, resource stop).
function draw.hideAll()
    hidePrompt()
    ctx.focusState.current, ctx.focusState.challenger, ctx.focusState.since = nil, nil, nil
    ctx.focusState.locked = false
    ctx.target = nil

    for anchor in pairs(ctx.dotAlpha) do
        ctx.dotAlpha[anchor] = nil
    end

    table.wipe(ctx.wantedDots)
    table.wipe(picked)

    focus.resetProbes()
end

-- LocalPlayer.state.invBusy builds a state bag proxy and decodes the value on every read
local invBusy, invBusyAt = false, -settings.STATE_POLL_MS

local function unavailable(now)
    local ped = cache.ped

    if now - invBusyAt >= settings.STATE_POLL_MS then
        invBusyAt = now
        invBusy = LocalPlayer.state.invBusy == true
    end

    return invBusy or IsPedRagdoll(ped) or IsPedFalling(ped) or IsPedSwimming(ped) or IsPedCuffed(ped)
end

---------------------------------------------------------------- frame

local pre, candidates, dotList, work = {}, {}, {}, {}
local NO_ANCHORS = {}
local probesLeft = 0

local function probe(anchor, field, ttl, from, now)
    if probesLeft <= 0 then return end

    local _, stale = focus.visibility(anchor, field, now, ttl)

    if stale then
        probesLeft = probesLeft - 1
        focus.probe(anchor, field, from.x, from.y, from.z, now)
    end
end

local function sortByScore(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    return a.score < b.score
end

---Flags an anchor whose point moved since the last decision (a car, a ped, a body the player walks around): only
---those are read again every frame.
local function trackMove(anchor, coords)
    local last = anchor.thinkCoords
    anchor.moving = last ~= nil and #(coords - last) > settings.MOVE_EPSILON
    anchor.thinkCoords = coords
end

---Decides what is shown: focused target, dots and their opacity. Never draws.
local function think(now)
    local ped = cache.ped
    local player = GetEntityCoords(ped)
    local cam = GetFinalRenderedCamCoord()
    local rot = GetFinalRenderedCamRot(2)
    local fx, fy, fz = focus.forward(rot.x, rot.z)
    local m = dui.metrics(now)
    local u = m.u
    local safe = m.safe
    local safeLeft = safe * m.screenW + SAFE_INSET * u
    local safeRight = (1 - safe) * m.screenW - SAFE_INSET * u
    local safeTop = safe * m.screenH + SAFE_INSET * u
    local safeBottom = (1 - safe) * m.screenH - SAFE_INSET * u

    -- an open list or a hold keeps its target: the other anchors are left alone until it ends
    local locked = ctx.displayed ~= nil and (ctx.listOpen or ctx.hold ~= nil)

    input.refreshEnterSeat()

    probesLeft = settings.PROBES_PER_PASS
    table.wipe(pre)
    table.wipe(candidates)
    if not locked then table.wipe(dotList) end

    ---------------------------------------------------------------- candidates and dots
    -- positions are only updated for the nearest anchors chosen by the scan (SPEC §8.1, perf audit), plus the
    -- displayed and focused ones so an open prompt never freezes
    local list = draw.workList(locked and NO_ANCHORS or scan.drawList, ctx.displayed, ctx.focusState.current, work)

    for i = 1, #list do
        local anchor = list[i]

        if not anchor.dead and #anchor.visibleList > 0 and anchor.promptRange then
            local c = anchors.update(anchor, player)

            if c and anchors.sameFloor(anchor.nearest.z, player.z) then
                trackMove(anchor, c)
                local ready = input.ready(anchor, now)
                local reach = anchors.reach(anchor, anchor == ctx.focusState.current)

                if anchor.large then
                    anchor.onScreen = true

                    if ready and anchor.distance <= reach then
                        anchor.tier, anchor.score = 2, anchor.distance / anchor.promptRange
                        pre[#pre + 1] = anchor
                    end
                else
                    local on, sx, sy = GetScreenCoordFromWorldCoord(c.x, c.y, c.z)
                    anchor.onScreen, anchor.sx, anchor.sy = on, sx, sy

                    if on then
                        local px, py = sx * m.screenW, sy * m.screenH

                        if ready and anchor.distance <= reach and px >= safeLeft and px <= safeRight
                            and py >= safeTop and py <= safeBottom then
                            local angle = focus.angle(cam.x, cam.y, cam.z, fx, fy, fz, c.x, c.y, c.z)
                            local cone = focus.cone(anchor)

                            if angle <= cone then
                                anchor.tier = focus.tier(anchor)
                                anchor.score = focus.score(angle, cone, anchor.distance, anchor.promptRange)
                                pre[#pre + 1] = anchor
                            end
                        end

                        if not locked and not anchor.noDot and not anchor.globalOnly and anchor.distance <= anchor.dotRange then
                            dotList[#dotList + 1] = anchor
                        end
                    end
                end
            end
        end
    end

    -- occlusion: camera probes for the best few candidates (head probe toward the closest point for a large zone,
    -- which has no world anchor), then the dots in turn
    table.sort(pre, sortByScore)
    local head

    for i = 1, #pre do
        local anchor = pre[i]

        if i <= settings.OCCLUSION_TOP then
            if anchor.large then
                head = head or GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
                probe(anchor, 'headOccl', settings.OCCLUSION_TTL, head, now)
            else
                probe(anchor, 'camOccl', settings.OCCLUSION_TTL, cam, now)
            end
        end

        if focus.losOk(anchor, now, false) then
            candidates[#candidates + 1] = anchor
        end
    end

    -- walking away closes the list well before the prompt itself goes
    if ctx.listOpen and ctx.displayed and ctx.displayed.distance then
        local leave
        ctx.listNearest, leave = draw.listLeave(ctx.listNearest, ctx.displayed.distance)
        if leave then input.closeList() end
    end
    if not ctx.listOpen then ctx.listNearest = nil end

    ctx.focusState.locked = ctx.listOpen or ctx.hold ~= nil
    local target = focus.step(ctx.focusState, candidates, now)

    -- second probe from the head for the focused anchor (no prompt through a wall in third person)
    if target and not target.large then
        head = head or GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
        probe(target, 'headOccl', settings.OCCLUSION_TTL, head, now)

        if not focus.seen(target, 'headOccl', now) then target = nil end
    end

    -- player momentarily unable to act (UI.md §2.8): dimmed prompt, back to a dot after 2 s
    local busy = target and unavailable(now)

    if busy then
        ctx.busySince = ctx.busySince or now
        if now - ctx.busySince > 2000 then target = nil end
    else
        ctx.busySince = nil
    end

    if (busy and true or false) ~= ctx.unavailable then
        ctx.unavailable = busy and true or false
        if ctx.displayed and ctx.alpha > 0 then dui.send({ action = 'disabled', value = ctx.unavailable }, false) end
    end

    ctx.target = target

    ---------------------------------------------------------------- dots
    local displayed = ctx.displayed

    if not locked then
        for i = #dotList, 1, -1 do
            local anchor = dotList[i]
            if anchor == displayed or focus.visibility(anchor, 'camOccl', now, settings.DOT_PROBE_MS) == false then
                table.remove(dotList, i)
            end
        end

        draw.pickDots(dotList, settings.dotBudget(cfg), m.screenW, m.screenH, picked)
    end

    local wanted = ctx.wantedDots
    table.wipe(wanted)

    for i = 1, #picked do
        local anchor = picked[i]

        if locked and not anchor.dead then
            local c = anchors.update(anchor, player)
            if c then trackMove(anchor, c) end
        end

        probe(anchor, 'camOccl', settings.DOT_PROBE_MS, cam, now)

        if anchor ~= displayed and focus.visibility(anchor, 'camOccl', now, settings.DOT_PROBE_MS) == true then
            local a = anchors.dotAlpha(anchor.distance, cfg.promptDistance, anchor.dotRange) * DOT_MAX_ALPHA

            -- dots under the open prompt / list are dimmed (UI.md §8)
            if displayed and ctx.alpha > 0 and displayed.onScreen and not displayed.large then
                local ox = (anchor.sx - displayed.sx) * m.screenW / u
                local oy = (anchor.sy - displayed.sy) * m.screenH / u
                if ctx.drawFlipX then ox = -ox end
                local rows = ctx.listOpen and math.min(#ctx.options, 5) or 0
                local bottom = rows > 0 and (rows * ROW_PITCH + 24) or 20
                if ctx.drawFlipY then oy = -oy end

                if ox >= -28 and ox <= COMPOSITION_W and oy >= -28 and oy <= bottom + 8 then
                    a = math.min(a, DIMMED)
                end
            end

            wanted[anchor] = a
        end
    end
end

---Side of the anchor the composition opens on (only while on screen).
local function updateFlips(displayed, now)
    if displayed.large then
        ctx.flipX, ctx.flipY = false, false
        return
    end

    if not displayed.onScreen then return end

    local m = dui.metrics(now)
    local u = m.u
    local inset = SAFE_INSET * u
    local safeRight, safeBottom = (1 - m.safe) * m.screenW - inset, (1 - m.safe) * m.screenH - inset
    local px, py = displayed.sx * m.screenW, displayed.sy * m.screenH
    local compW = dui.layoutWidth
        or draw.compositionWidth(ctx.options, ctx.listOpen, #ctx.options > 1, dui.glyphText)
    local fxNew = draw.flip(ctx.flipX, px + compW * u, safeRight, FLIP_MARGIN * u)
    local rows = ctx.listOpen and math.min(#ctx.options, 5) or 0
    local fyNew = rows > 1 and draw.flip(ctx.flipY, py + (rows * ROW_PITCH + 24) * u, safeBottom, FLIP_MARGIN * u)
        or false

    if fxNew ~= ctx.flipX or fyNew ~= ctx.flipY then
        ctx.flipX, ctx.flipY = fxNew, fyNew

        if ctx.signature then dui.send({ action = 'flip', x = fxNew, y = fyNew }, true) end
    end
end

---Keeps what is drawn on something that moves in place between two decisions.
local function followMoving()
    local player

    local displayed = ctx.displayed
    if displayed and displayed.moving and not displayed.large and not displayed.dead then
        player = GetEntityCoords(cache.ped)
        anchors.update(displayed, player)
    end

    for anchor in pairs(ctx.dotAlpha) do
        if anchor.moving and anchor ~= displayed and not anchor.dead then
            player = player or GetEntityCoords(cache.ped)
            anchors.update(anchor, player)
        end
    end
end

---Draws what `think` decided, one frame.
---@param thought boolean `think` just ran
---@return boolean busy something is on screen
local function frame(now, dt, thought)
    local target = ctx.target
    if target and target.dead then target = nil end

    ---------------------------------------------------------------- prompt / list
    local drew = false
    local refreshed = thought
    local promptsAllowed = dui.isReady() or dui.isFallback()
    ---@type table?
    local displayed = ctx.displayed
    local pressHold = ctx.pressedAt and now - ctx.pressedAt < settings.PRESS_MS

    if displayed and (displayed ~= target or displayed.dead) and not pressHold then
        -- the old prompt fades out first, then the new one opens (one DUI, never two prompts)
        if ctx.listOpen and displayed ~= target then input.closeList() end
        if ctx.hold then input.cancelHold() end

        ctx.alpha = draw.approach(ctx.alpha, 0, dt, settings.FADE_OUT_MS)

        if ctx.alpha <= 0 then
            hidePrompt()
            displayed = nil
        end
    end

    if not displayed and target and promptsAllowed then
        ctx.displayed, displayed = target, target
        ctx.index, ctx.listOpen, ctx.signature = 1, false, nil
        ctx.contentDirty = true
        ctx.pressedAt = nil
    end

    local painted = dui.tick()
    followMoving()

    if displayed then
        if ctx.contentDirty or ctx.scanVersion ~= scan.version then
            ctx.scanVersion = scan.version
            ctx.contentDirty = false
            refreshed = true
            input.refreshOptions()

            if #ctx.options == 0 and ctx.listOpen then input.closeList() end
        end

        if refreshed then updateFlips(displayed, now) end

        -- F line under the prompt: a secondary option of a script, or the free seat behind a vehicle door
        local second = input.secondLine()

        -- the signature (strings + table) is only rebuilt when the options, the list state or the F line changed
        if #ctx.options > 0
            and (ctx.signedStamp ~= ctx.optionsStamp or ctx.signedList ~= ctx.listOpen or ctx.secondLine ~= second) then
            ctx.signedStamp, ctx.signedList, ctx.secondLine = ctx.optionsStamp, ctx.listOpen, second
            local sig = contentSignature()

            if sig ~= ctx.signature then
                ctx.signature = sig
                sendContent()
                painted = false
            end
        end

        if painted then
            ctx.drawFlipX, ctx.drawFlipY = ctx.flipX, ctx.flipY
            ctx.paintedSignature = ctx.signature
        end

        local visible = displayed == target and #ctx.options > 0 and not displayed.dead

        if visible then
            if painted or ctx.alpha > 0 then
                ctx.alpha = draw.approach(ctx.alpha, 1, dt, settings.PROMPT_IN_MS)
            end
        elseif not pressHold then
            ctx.alpha = draw.approach(ctx.alpha, 0, dt, settings.FADE_OUT_MS)
        end

        ctx.shown = visible and ctx.alpha > 0

        local coords = not displayed.large and displayed.coords or nil

        -- no coords = its entity was deleted: nothing to draw on (nil means the fixed prompt of a large zone)
        if ctx.alpha > 0 and (coords or displayed.large) then
            local scale = 1
            drew = true

            if not cfg.reducedMotion and visible and ctx.alpha < 1 then scale = 0.92 + 0.08 * ctx.alpha end

            if dui.isFallback() then
                local option = ctx.options[ctx.listOpen and ctx.index or 1]

                if option then
                    dui.drawFallback(coords, ctx.alpha, dui.glyphText or (dui.glyphId or 'kb:E'):match(':(.+)$'),
                        option.label, not ctx.listOpen and #ctx.options > 1)
                end
            else
                dui.drawPrompt(coords, ctx.alpha, scale, ctx.drawFlipX, ctx.drawFlipY, now)
            end
        end

        if ctx.shown then input.controls() end
        input.updateHold(now)

        if not visible and ctx.alpha <= 0 and not pressHold then hidePrompt() end
    end

    ---------------------------------------------------------------- dots
    local budget = settings.dotBudget(cfg)
    local drawn = 0

    local wanted = ctx.wantedDots

    -- fade every dot toward its target (0 when no longer wanted), within the per-frame budget
    for anchor in pairs(wanted) do
        if not ctx.dotAlpha[anchor] then ctx.dotAlpha[anchor] = 0 end
    end

    for anchor, a in pairs(ctx.dotAlpha) do
        local goal = wanted[anchor] or 0
        local duration = goal > a and settings.FADE_IN_MS or settings.FADE_OUT_MS
        a = draw.approach(a, goal, dt, duration)

        if a <= 0 or anchor.dead or not anchor.coords then
            ctx.dotAlpha[anchor] = nil
        else
            ctx.dotAlpha[anchor] = a

            if drawn < budget then
                drawn = drawn + 1
                dui.drawDot(anchor.coords, a, 1, now)
            end
        end
    end

    if drew or drawn > 0 then ClearDrawOrigin() end

    if cfg.debug then
        local list = scan.list

        for i = 1, #list do
            local anchor = list[i]
            local c = anchor.coords

            if c and not anchor.dead then
                local isTarget = anchor == target
                DrawMarker(28, c.x, c.y, c.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.04, 0.04, 0.04, isTarget and 40 or 255,
                    isTarget and 220 or (#anchor.visibleList > 0 and 200 or 60), 60, 160, false, false, 0, false,
                    ---@diagnostic disable-next-line: param-type-mismatch
                    nil, nil, false)
            end
        end
    end

    return ctx.alpha > 0 or drawn > 0 or next(ctx.dotAlpha) ~= nil or ctx.displayed ~= nil
end

---------------------------------------------------------------- thread

local function loop()
    local lastBusy = GetGameTimer()
    local last = lastBusy
    local thinkAt = 0

    dui.ensure()

    while true do
        local now = GetGameTimer()
        local dt = now - last
        last = now

        local due = now >= thinkAt

        if due and ctx.blocked() then
            draw.hideAll()
            break
        end

        -- probe results are lost when they are not read on the following frames
        focus.pollProbes(now)

        if due then
            think(now)
            local steady = ctx.displayed ~= nil and ctx.displayed == ctx.target
            thinkAt = now + (steady and settings.THINK_STEADY_MS or settings.THINK_MS)
        end

        if frame(now, dt, due) or #scan.list > 0 and ctx.target then
            lastBusy = now
        elseif now - lastBusy > settings.DRAW_LINGER_MS then
            break
        end

        if now - (ctx.glyphAt or 0) >= settings.GLYPH_POLL_MS and ctx.keybind and dui.isReady() then
            ctx.glyphAt = now
            dui.updateGlyph(ctx.keybind)
        end

        Wait(0)
    end

    running = false
end

---Starts the draw thread if it is not running.
function draw.ensure()
    if running then return end
    running = true
    CreateThread(loop)
end

function draw.isRunning()
    return running
end

return draw
