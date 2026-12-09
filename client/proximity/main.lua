-- DisDev — ox_target proximity fork, MIT, https://discord.gg/HdTVHwM38r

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

---True when the proximity prompts must be hidden (SPEC §3.4).
local function blocked()
    return state.isDisabled() or state.isActive() or cache.vehicle or IsPauseMenuActive() or IsNuiFocused()
        or IsPlayerFreeAiming(cache.playerId) or IsPedDeadOrDying(cache.ped, true) or lib.progressActive()
        or false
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
        index = 1,
        listOpen = false,
        alpha = 0,
        unavailable = false,
        dotAlpha = setmetatable({}, { __mode = 'k' }),
        wantedDots = {},
    }

    scan.init(hooks, cfg)
    dui.init(cfg)
    input.init(ctx)
    draw.init(ctx)
    input.registerKey()

    -- scan thread: 500 ms when nothing is around, 250 ms otherwise; the draw thread only runs when needed
    CreateThread(function()
        while true do
            if blocked() then
                if #scan.list > 0 then scan.clear() end
                Wait(settings.SCAN_IDLE_MS)
            else
                local busy = scan.pass({ focused = ctx.displayed or ctx.target, menuOpen = hooks.getMenu() ~= nil })
                local list = scan.list

                for i = 1, #list do
                    if #list[i].visibleList > 0 then
                        draw.ensure()
                        break
                    end
                end

                Wait(busy and settings.SCAN_ACTIVE_MS or settings.SCAN_IDLE_MS)
            end
        end
    end)

    AddEventHandler('onResourceStop', function(resource)
        if resource ~= cache.resource then return end
        dui.destroy()
    end)
end

return proximity
