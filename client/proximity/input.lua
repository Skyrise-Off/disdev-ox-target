-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Interact key `ox_target_interact`, list navigation, hold, re-check before execution, anti double press,
-- and the call to upstream executeOption once currentTarget is filled (SPEC §3.2, §3.3, §3.5, §6).

local settings = require 'client.proximity.settings'
local anchors = require 'client.proximity.anchors'
local scan = require 'client.proximity.scan'
local dui = require 'client.proximity.dui'
local focus = require 'client.proximity.focus'

local input = {}

local ctx, hooks, cfg

function input.init(c)
    ctx, hooks, cfg = c, c.hooks, c.cfg
end

---------------------------------------------------------------- options shown for the focused anchor

local gobackIcon = 'fa-solid fa-circle-chevron-left'

---Rebuilds ctx.options for the displayed anchor: in a submenu the upstream « go back » row comes first.
function input.refreshOptions()
    local anchor = ctx.displayed
    local out = ctx.options
    local selected = ctx.listOpen and out[ctx.index] or nil
    ctx.optionsStamp = (ctx.optionsStamp or 0) + 1 -- the draw thread rebuilds its content signature on change

    local secondary = ctx.secondary or {}
    ctx.secondary = secondary
    table.wipe(secondary)

    if not anchor then
        table.wipe(out)
        return out
    end

    scan.focusedOptions(anchor, out)
    input.takeSecondary(out, secondary)

    -- list opened with F: it shows the F options
    if ctx.listOpen and ctx.listKind == 'secondary' then
        table.wipe(out)
        for i = 1, #secondary do out[i] = secondary[i] end
    end

    local menu = hooks.getMenu()

    if menu and (#out > 0 or ctx.listOpen) then
        table.insert(out, 1, {
            icon = gobackIcon,
            label = locale('go_back'),
            name = 'builtin:goback',
            menuName = menu,
            openMenu = 'home',
        })
    end

    -- the selection follows the option, not its row: a row that disappears never moves the press onto another one
    ctx.index = input.indexOf(out, selected) or 1

    return out
end

---Moves the options with `secondary = true` out of the E options into `secondary`: they get their own line,
---pressed with F (enter vehicle control); several of them open their own list. Without any E option left, they stay
---normal E options.
---@param out table[]
---@param secondary table[]
function input.takeSecondary(out, secondary)
    local n = 0

    for i = 1, #out do
        if out[i].secondary == true then n = n + 1 end
    end

    if n == 0 or n == #out then return end

    for i = #out, 1, -1 do
        if out[i].secondary == true then table.insert(secondary, 1, table.remove(out, i)) end
    end
end

---Row of an option in a list by identity (the « go back » row is rebuilt each time: matched by name and menu).
---@return integer?
function input.indexOf(list, option)
    if not option then return nil end

    for i = 1, #list do
        local o = list[i]

        if o == option or (option.name == 'builtin:goback' and o.name == 'builtin:goback'
                and o.menuName == option.menuName) then
            return i
        end
    end
end

---------------------------------------------------------------- list

---Closes the list and returns the shared upstream menu to its root (SPEC §3.4).
function input.closeList()
    if ctx.hold then input.cancelHold() end

    local wasOpen = ctx.listOpen
    ctx.listOpen = false
    ctx.listKind = nil
    ctx.index = 1

    if hooks.getMenu() ~= nil then
        hooks.resetMenu()

        if ctx.displayed and not ctx.displayed.dead then
            scan.evaluate(ctx.displayed, GetEntityCoords(cache.ped), GetGameTimer())
        end
    end

    if wasOpen then ctx.contentDirty = true end
end

function input.openList(index)
    ctx.listOpen = true
    ctx.index = index or 1
    ctx.listFresh = true
    ctx.contentDirty = true
end

---Moves the selection (no wrap-around, UI.md §2.6).
function input.move(step)
    if ctx.hold then return end

    local n = #ctx.options

    if not ctx.listOpen then
        if step > 0 and n > 1 then input.openList(2) end
        return
    end

    local index = math.max(1, math.min(n, ctx.index + step))

    if index ~= ctx.index then
        ctx.index = index
        dui.send({ action = 'select', index = index - 1 }, false)
    end
end

---Moves the selection in screen direction (+1 = down). A list opened above the anchor (flipY) is drawn in
---reversed order (first option on the anchor, list going up), so « down » goes back towards the first option.
function input.moveVisual(dir)
    input.move(ctx.flipY and -dir or dir)
end

---Back: one level up in a submenu, otherwise closes the list.
function input.back()
    if not ctx.listOpen then return end

    local first = ctx.options[1]

    if first and first.name == 'builtin:goback' then
        return input.select(first)
    end

    input.closeList()
end

---------------------------------------------------------------- execution

local function isGlobalOption(option)
    local list = scan.globalList()

    for i = 1, #list do
        if list[i] == option then return true end
    end

    return false
end

---------------------------------------------------------------- cooldown (per entity or zone, security audit m5)

local cooldowns = {}

---Cooldown key: the entity (every anchor of it shares the key) or the zone.
function input.cooldownKey(anchor)
    if anchor.entity then return anchor.entity end
    if anchor.zone then return 'z' .. tostring(anchor.zone.id) end
    return anchor.key
end

---True when the entity / zone of the anchor may be triggered again.
function input.ready(anchor, now)
    local key = input.cooldownKey(anchor)
    local untilMs = cooldowns[key]

    if not untilMs then return true end

    if now >= untilMs then
        cooldowns[key] = nil
        return true
    end

    return false
end

function input.startCooldown(anchor, now)
    for key, untilMs in pairs(cooldowns) do
        if now >= untilMs then cooldowns[key] = nil end
    end

    cooldowns[input.cooldownKey(anchor)] = now + settings.COOLDOWN_MS + settings.PRESS_MS
end

function input.resetCooldowns()
    table.wipe(cooldowns)
end

---------------------------------------------------------------- checks before execution

---True when the page shows exactly the current content (security audit m4): a press during the repaint window of a
---changed prompt or list (2 frames) is ignored instead of running a row the player has not seen yet.
function input.contentPainted()
    return ctx.signature ~= nil and ctx.paintedSignature == ctx.signature and ctx.signedStamp == ctx.optionsStamp
        and ctx.signedList == ctx.listOpen
end

---Re-runs every check right before execution (SPEC §3.5, security audit m2): blocking states (vehicle, ALT, NUI,
---progress bar, death, aiming…), « unavailable » states, floor, range, line of sight, then every upstream filter.
---@return boolean ok
function input.recheck(anchor, option, now)
    if ctx.blocked(true) or ctx.unavailable then return false end
    if option.name == 'builtin:goback' then return true end
    if anchor.dead then return false end

    local player = GetEntityCoords(cache.ped)
    if not anchors.update(anchor, player) then return false end
    if not anchors.sameFloor(anchor.nearest.z, player.z) then return false end
    if anchor.distance > anchors.reach(anchor, true) + settings.EXEC_RANGE_SLACK then return false end
    if not focus.losOk(anchor, now, true, settings.EXEC_LOS_MAX_AGE) then return false end

    local distance = isGlobalOption(option) and 0 or anchor.distance
    local hide

    if anchor.kind == 'zone' then
        hide = hooks.shouldHide(option, distance, anchor.nearest, 0)
    else
        hide = hooks.shouldHide(option, distance, anchor.nearest, anchor.entity, anchor.entityType, anchor.model)
    end

    if hide then
        scan.evaluate(anchor, player, now)
        ctx.contentDirty = true
        return false
    end

    return true
end

---Runs an option of the displayed anchor through upstream executeOption.
function input.select(option)
    local anchor = ctx.displayed
    local now = GetGameTimer()
    if not anchor or not input.recheck(anchor, option, now) then return end

    -- target of this press: written to the shared currentTarget only inside the executing thread (audit m3)
    local entity, coords, distance = anchor.entity or 0, anchor.nearest, anchor.distance
    local zone = anchor.zone
    local opensMenu = option.openMenu ~= nil

    if opensMenu then
        ctx.listOpen = true
        ctx.index = 1
        ctx.submenuChange = true
    else
        dui.send({ action = 'press' }, false)
        ctx.pressedAt = now
        input.startCooldown(anchor, now)
        ctx.listOpen, ctx.listKind = false, nil
        ctx.index = 1

        if hooks.getMenu() ~= nil then hooks.resetMenu() end
    end

    -- a new thread per action, like each upstream NUI callback (onSelect may yield; an error stays isolated).
    -- It starts on a later frame: if ALT (or any gate) took over in between, nothing runs; otherwise currentTarget
    -- is filled right before executeOption, with no yield in between.
    CreateThread(function()
        if ctx.blocked(true) then return end

        local target = hooks.currentTarget
        target.entity, target.coords, target.distance = entity, coords, distance
        hooks.executeOption(option, zone)

        if opensMenu then
            if not anchor.dead then scan.evaluate(anchor, GetEntityCoords(cache.ped), GetGameTimer()) end
            ctx.contentDirty = true
        end
    end)
end

---------------------------------------------------------------- hold

function input.cancelHold()
    if not ctx.hold then return end

    ctx.hold = nil
    dui.send({ action = 'holdStop', complete = false }, false)
end

---Called each frame by the draw thread.
function input.updateHold(now)
    local hold = ctx.hold
    if not hold then return end

    if hold.anchor ~= ctx.displayed or ctx.unavailable or hold.signature ~= ctx.signature then
        return input.cancelHold()
    end

    if now - hold.startedAt >= hold.ms then
        ctx.hold = nil
        dui.send({ action = 'holdStop', complete = true }, false)
        input.select(hold.option)
    end
end

---------------------------------------------------------------- key

---True when the displayed prompt accepts a press right now.
local function interactive(now)
    local anchor = ctx.displayed
    if not anchor or not ctx.shown or ctx.unavailable then return false end
    if not input.ready(anchor, now) then return false end
    return #ctx.options > 0 and input.contentPainted()
end

function input.press()
    local now = GetGameTimer()
    if not interactive(now) or ctx.hold then return end

    local option

    if ctx.listOpen then
        option = ctx.options[ctx.index]
    elseif #ctx.options > 1 then
        return input.openList(1)
    else
        option = ctx.options[1]
    end

    if not option then return end

    local ms = option.name ~= 'builtin:goback' and settings.holdDuration(option, cfg.holdAsPress)

    if ms then
        ctx.hold = { option = option, anchor = ctx.displayed, startedAt = now, ms = ms, signature = ctx.signature }
        dui.send({ action = 'holdStart', ms = ms }, false)
        return
    end

    input.select(option)
end

function input.release()
    if ctx.hold then input.cancelHold() end
end

---Registers the interact key (Settings > Key Bindings > FiveM).
function input.registerKey()
    ctx.keybind = lib.addKeybind({
        name = 'ox_target_interact',
        description = locale('interact_keybind'),
        defaultKey = cfg.interactKey,
        defaultMapper = 'keyboard',
        secondaryKey = cfg.interactPad,
        secondaryMapper = 'PAD_DIGITALBUTTONANY',
        onPressed = function() input.press() end,
        onReleased = function() input.release() end,
    })
end

local DisableControlAction = DisableControlAction
local IsDisabledControlJustPressed = IsDisabledControlJustPressed

---------------------------------------------------------------- F at a door: get in on that seat

-- door (or seat) bone of a vehicle -> seat index of TaskEnterVehicle
local SEATS = {
    door_dside_f = -1, seat_dside_f = -1,
    door_pside_f = 0, seat_pside_f = 0,
    door_dside_r = 1, seat_dside_r = 1,
    door_pside_r = 2, seat_pside_r = 2,
}

---Seat behind the door the prompt is on, nil for anything else.
---@param anchor table?
---@return integer?
function input.seatFor(anchor)
    if not anchor or anchor.kind ~= 'bone' or anchor.entityType ~= 2 then return nil end
    return SEATS[anchor.boneName]
end

local ENTER = 23 -- F / Y: enter vehicle
input.ENTER = ENTER

---Checks the seat behind the displayed door prompt (called by draw's think, not every frame).
---F keeps the game's behaviour when the setting is off, the list is open, there is no door or the seat is taken.
function input.refreshEnterSeat()
    local anchor = ctx.displayed
    local seat = cfg.enterSeat and not ctx.listOpen and input.seatFor(anchor)

    if seat and not IsVehicleSeatFree(anchor.entity, seat) then seat = nil end

    ctx.enterSeat, ctx.enterAnchor = seat or nil, anchor
end

---Seat F gets in on right now, nil if none (a seat found for another prompt does not count).
---@return integer?
function input.enterSeat()
    if ctx.enterAnchor ~= ctx.displayed or ctx.listOpen then return nil end
    return ctx.enterSeat
end

---What F does under the prompt: the options of a script (`secondary = true`) first, else the free seat of a door.
---@return table[]|integer|nil
function input.secondLine()
    if ctx.listOpen then return nil end
    if ctx.secondary and #ctx.secondary > 0 then return ctx.secondary end
    return input.enterSeat()
end

---Opens the list of the F options.
local function openSecondaryList()
    ctx.listKind = 'secondary'
    input.openList(1)
    input.refreshOptions()
end

---F on a prompt: one F option runs (same checks as E), several open their list, a door seat gets in.
---In a list opened with F, F confirms the row like E.
local function enterControls()
    local fromF = ctx.listOpen and ctx.listKind == 'secondary'
    local second = input.secondLine()
    if not second and not fromF then return end

    DisableControlAction(0, ENTER, true)

    if not IsDisabledControlJustPressed(0, ENTER) or ctx.hold then return end

    if fromF then
        input.press()
    elseif type(second) == 'number' then
        if not ctx.blocked(true) then TaskEnterVehicle(cache.ped, ctx.displayed.entity, 10000, second, 1.0, 1, 0) end
    elseif interactive(GetGameTimer()) then
        if #second > 1 then return openSecondaryList() end
        input.select(second[1])
    end
end

---------------------------------------------------------------- per frame controls (only while focused)

-- Escape (199, 200, 322) is never read nor disabled: it opens the game menu, which hides the list like any other gate
-- 241 and 242 (cursor wheel) are only read: they do nothing on foot
local LIST_CONTROLS = { 14, 15, 16, 17, 172, 173, 177, 194, 25 }

---Disables E (38/51) while a prompt is focused; navigation controls only while the list is open.
function input.controls()
    DisableControlAction(0, 38, true)
    DisableControlAction(0, 51, true)
    enterControls()

    if ctx.listOpen then
        for i = 1, #LIST_CONTROLS do
            DisableControlAction(0, LIST_CONTROLS[i], true)
        end

        if IsDisabledControlJustPressed(0, 242) or IsDisabledControlJustPressed(0, 173) then
            input.moveVisual(1)
        elseif IsDisabledControlJustPressed(0, 241) or IsDisabledControlJustPressed(0, 172) then
            input.moveVisual(-1)
        elseif IsDisabledControlJustPressed(0, 194) or IsDisabledControlJustPressed(0, 25) then
            -- 194 = Backspace / pad B, 25 = right click (177 and 202 would also catch Escape)
            input.back()
        end
    elseif #ctx.options > 1 and IsDisabledControlJustPressed(0, 173) then
        -- arrow down / D-pad down on a « ⋮ » prompt opens the list on the second option (UI.md §2.5)
        input.move(1)
    end
end

return input
