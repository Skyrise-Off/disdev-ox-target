-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Entry point of the proximity prompts, called at the end of client/main.lua (upstream) with a few of its locals.
-- Tuning constants live in client/proximity/settings.lua; this file reads the convars, gates (SPEC §3.4) and
-- starts the scan thread. The upstream ALT targeting is untouched: in mode `both` holding ALT pauses everything.

local settings = require 'client.proximity.settings'
local scan = require 'client.proximity.scan'
local dui = require 'client.proximity.dui'
local input = require 'client.proximity.input'
local draw = require 'client.proximity.draw'
local state = require 'client.state'

local proximity = {}

local IsPauseMenuActive = IsPauseMenuActive
local IsNuiFocused = IsNuiFocused
local IsPlayerFreeAiming = IsPlayerFreeAiming
local IsPedDeadOrDying = IsPedDeadOrDying

local progress, progressAt = false, -settings.STATE_POLL_MS

-- lib.progressActive is an export of ox_lib: polled for the threads, read for real right before an action
local function progressActive(live)
    local now = GetGameTimer()

    if live or now - progressAt >= settings.STATE_POLL_MS then
        progress, progressAt = lib.progressActive() and true or false, now
    end

    return progress
end

---True when the proximity prompts must be hidden (SPEC §3.4).
---@param live? boolean nothing cached (check right before an action)
local function blocked(live)
    return state.isDisabled() or state.isActive() or cache.vehicle or IsPauseMenuActive() or IsNuiFocused()
        or IsPlayerFreeAiming(cache.playerId) or IsPedDeadOrDying(cache.ped, true) or progressActive(live)
end

---@param hooks { shouldHide: function, executeOption: function, resetMenu: function, getMenu: function, currentTarget: table }
function proximity.init(hooks)
    local cfg = settings.read(GetConvar, function(msg) lib.print.warn(msg) end)

    if cfg.mode == 'classic' then return end

    local ctx = {
        hooks = hooks,
        cfg = cfg,
        blocked = blocked,
        focusState = {},
        options = {},
        secondary = {}, -- options pressed with F (secondary = true), input.takeSecondary
        index = 1,
        listOpen = false,
        alpha = 0,
        unavailable = false,
        dotAlpha = setmetatable({}, { __mode = 'k' }),
        wantedDots = {},
    }

    scan.init(hooks, cfg)
    dui.init(cfg)
    dui.recolor()

    AddConvarChangeListener('ox_target:*', function()
        local fresh = settings.read(GetConvar)
        for _, name in ipairs(settings.COLORS) do cfg[name] = fresh[name] end
        dui.recolor()
    end)

    input.init(ctx)
    draw.init(ctx)
    input.registerKey()

    -- scan thread: 500 ms when nothing is around, 250 ms otherwise; the draw thread only runs when needed
    -- (500 ms too for a player standing at a prompt)
    CreateThread(function()
        local last, settled

        while true do
            if blocked() then
                if #scan.list > 0 then scan.clear() end
                Wait(settings.SCAN_IDLE_MS)
            else
                local busy = scan.pass({ focused = ctx.displayed or ctx.target, menuOpen = hooks.getMenu() ~= nil, settled = settled })
                local list = scan.list

                for i = 1, #list do
                    if #list[i].visibleList > 0 then
                        draw.ensure()
                        break
                    end
                end

                local coords = GetEntityCoords(cache.ped)
                local still = last and #(coords - last) < settings.STILL_RANGE
                settled = still and ctx.displayed ~= nil and ctx.displayed == ctx.target
                last = coords

                Wait(busy and not settled and settings.SCAN_ACTIVE_MS or settings.SCAN_IDLE_MS)
            end
        end
    end)

    AddEventHandler('onResourceStop', function(resource)
        if resource ~= cache.resource then return end
        dui.destroy()
    end)
end

return proximity
