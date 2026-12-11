-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Fixed tuning values (named constants, not convars: SPEC §10) and convar parsing.
-- Pure Lua: no native is called here, so the offline tests can load it as is.

local settings = {}

settings.CONE_DEG = 35 -- max angle between the camera forward and an anchor for a prompt
settings.GLOBAL_CONE_DEG = 15 -- same, for "body" anchors that only carry global options (any car, ped, player)
settings.SWITCH_MARGIN = 0.20 -- a challenger must score 20 % better than the focused anchor...
settings.SWITCH_MS = 150 -- ...for this long before it takes the focus
settings.ANGLE_WEIGHT = 0.7
settings.DISTANCE_WEIGHT = 0.3
settings.LARGE_ZONE = 4.0 -- zones whose largest dimension is above this get a fixed prompt and no dot
settings.BODY_HALF = 1.0 -- m: an entity up to twice this size gets its prompt on its middle, a larger one slides along
settings.HANDLE_MAX = 1.6 -- m: a door handle bone further than this from its door bone is badly placed (addon car): ignored
settings.HEIGHT_GATE = 2.5 -- anchors more than this above/below the player are ignored (other floor)
settings.CANINTERACT_BUDGET = 12 -- canInteract calls per scan pass
settings.RECHECK_MS = 500 -- every anchor is re-evaluated at least this often
settings.OBJECT_EVERY = 2 -- the object pool (the largest) is read one pass out of this many...
settings.OBJECT_EVERY_SETTLED = 4 -- ...and this many while the player stands at a prompt
settings.OBJECT_SLICE = 128 -- object pool handled in slices of this size, one frame apart (2 natives per object)
settings.SCAN_IDLE_MS = 500 -- scan period when nothing is around
settings.SCAN_ACTIVE_MS = 250 -- scan period when something is around
settings.STILL_RANGE = 0.3 -- m: a player who moved less than this in front of a settled prompt is scanned at the idle period
settings.ENTITY_MARGIN = 5.0 -- entities whose origin is within (range + margin) are considered (large vehicles)
settings.OBJECT_SPEED = 15.0 -- m/s: a far object is only re-read once the player could have reached it (sprint, push)
settings.MAX_DRAW_ANCHORS = 8 -- anchors whose position the draw thread updates per frame (nearest first, SPEC §8.1)
settings.EXEC_RANGE_SLACK = 0.25 -- m: tolerance on promptRange when the press is re-checked
settings.MULTI_RANGE = 1.4 -- m: an anchor with several options must be approached closer than promptDistance
settings.MULTI_KEEP = 0.2 -- m: tolerance before the focused one is dropped again (no flicker at the edge)
settings.LIST_LEAVE = 0.5 -- m: an open list closes once the player backs off this far from its closest approach
settings.EXEC_LOS_MAX_AGE = 400 -- ms: line-of-sight results older than this refuse the press (probes refresh at 200)
settings.GLOBAL_PREFILTER_MARGIN = 1.0 -- global-only entities: anchors within promptDistance + model radius + this
settings.OCCLUSION_TTL = 200 -- a line-of-sight result is trusted this long (focus candidates)
settings.DOT_PROBE_MS = 300 -- dots are re-probed at least this often
settings.OCCLUSION_TOLERANCE = 0.35 -- a hit this close to the anchor still counts as visible
settings.OCCLUSION_TOP = 4 -- best focus candidates that get a camera probe each refresh
settings.PROBES_PER_PASS = 4 -- new async probes started per decision of the draw thread at most
settings.THINK_MS = 60 -- the draw thread decides what to show this often...
settings.THINK_STEADY_MS = 150 -- ...and this often once the prompt is settled
settings.MOVE_EPSILON = 0.005 -- m: an anchor that moved more than this between two decisions is followed every frame
settings.COOLDOWN_MS = 500 -- an anchor cannot be triggered again right after an action
settings.DRAW_LINGER_MS = 1000 -- draw thread stops after this long with nothing on screen
settings.HOLD_DEFAULT = 800
settings.HOLD_MIN = 250
settings.HOLD_MAX = 3000
settings.LABEL_MAX = 64 -- utf8 characters sent to the DUI page
settings.DOT_MERGE_PX = 14 -- two dots closer than this on screen are drawn once
settings.REPAINT_FRAMES = 2 -- frames to wait after a content message before showing the DUI sprite
settings.COMPOSITION_MAX_W = 450 -- logical px right of the anchor: widest prompt / list (contract §4)
settings.DUI_READY_FALLBACK_MS = 1500
settings.DUI_TIMEOUT_MS = 5000
settings.FADE_IN_MS = 150
settings.FADE_OUT_MS = 100
settings.PROMPT_IN_MS = 140
settings.PRESS_MS = 90
settings.GLYPH_POLL_MS = 500
settings.STATE_POLL_MS = 300 -- progress bar and invBusy: read through another resource / a state bag, never every frame

local MODES = { proximity = true, classic = true, both = true }

---@class ProximitySettings
---@field mode 'proximity' | 'classic' | 'both'
---@field interactKey string
---@field interactPad string
---@field promptDistance number
---@field dotDistance number
---@field maxDots integer
---@field scale number
---@field holdAsPress boolean
---@field alwaysLabel boolean
---@field backdrop boolean
---@field uppercase boolean
---@field reducedMotion boolean
---@field enterSeat boolean
---@field accent string?
---@field color string?
---@field textColor string?
---@field backgroundColor string?
---@field drawSprite integer
---@field debug boolean

---Parses every convar of SPEC §10. Out of range values are clamped with one warning each.
---@param getConvar fun(name: string, default: string): string
---@param warnFn? fun(msg: string)
---@return ProximitySettings
function settings.read(getConvar, warnFn)
    local warned = {}

    local function warnOnce(name, msg)
        if warnFn and not warned[name] then
            warned[name] = true
            warnFn(('ox_target: convar %s %s'):format(name, msg))
        end
    end

    local function number(name, default, min, max, integer)
        local raw = getConvar(name, tostring(default))
        local value = tonumber(raw)

        if not value then
            warnOnce(name, ("'%s' is not a number, using %s"):format(tostring(raw), default))
            return default
        end

        if integer then value = math.floor(value + 0.5) end

        if value < min or value > max then
            local clamped = value < min and min or max
            warnOnce(name, ('%s is out of range [%s, %s], using %s'):format(value, min, max, clamped))
            value = clamped
        end

        return value
    end

    local function flag(name, default)
        local raw = getConvar(name, default and '1' or '0')
        raw = tostring(raw):lower()

        if raw == '1' or raw == 'true' or raw == 'yes' or raw == 'on' then return true end
        if raw == '0' or raw == 'false' or raw == 'no' or raw == 'off' then return false end

        warnOnce(name, ("'%s' is not 0/1, using %s"):format(raw, default and 1 or 0))
        return default
    end

    local mode = tostring(getConvar('ox_target:mode', 'proximity')):lower()

    if not MODES[mode] then
        warnOnce('ox_target:mode', ("'%s' is not proximity/classic/both, using proximity"):format(mode))
        mode = 'proximity'
    end

    ---@return string? hex nil = the default colour of the page
    local function color(name)
        local raw = tostring(getConvar(name, ''))

        if raw:match('^#%x%x%x%x%x%x$') then return raw end
        if raw ~= '' then warnOnce(name, ("'%s' is not #RRGGBB, using the default colour"):format(raw)) end
    end

    local key = getConvar('ox_target:interactKey', 'E')
    if key == '' then key = 'E' end

    local pad = getConvar('ox_target:interactPad', 'LRIGHT_INDEX')
    if pad == '' then pad = 'LRIGHT_INDEX' end

    return {
        mode = mode,
        interactKey = key,
        interactPad = pad,
        promptDistance = number('ox_target:promptDistance', 2.0, 1.0, 5.0),
        dotDistance = number('ox_target:dotDistance', 6.0, 0.0, 15.0),
        maxDots = number('ox_target:maxDots', 8, 0, 16, true),
        scale = number('ox_target:scale', 1.0, 0.75, 1.5),
        holdAsPress = flag('ox_target:holdAsPress', false),
        alwaysLabel = flag('ox_target:alwaysLabel', false),
        backdrop = flag('ox_target:backdrop', false),
        uppercase = flag('ox_target:uppercase', true),
        reducedMotion = flag('ox_target:reducedMotion', false),
        enterSeat = flag('ox_target:enterSeat', true),
        accent = color('ox_target:accent'),
        color = color('ox_target:color'),
        textColor = color('ox_target:textColor'),
        backgroundColor = color('ox_target:backgroundColor'),
        -- upstream convar: also caps the dots (0 = no dot, same intent as upstream)
        drawSprite = math.max(0, math.floor(tonumber(getConvar('ox_target:drawSprite', '24')) or 24)),
        debug = flag('ox_target:debug', false),
    }
end

settings.COLORS = { 'color', 'accent', 'textColor', 'backgroundColor' }

---Red, green and blue of a colour (white when missing).
---@param hex string?
---@return integer r, integer g, integer b
function settings.rgb(hex)
    local n = tonumber((hex or '#FFFFFF'):sub(2), 16) or 0xFFFFFF
    return n >> 16 & 255, n >> 8 & 255, n & 255
end

---Hold duration of an option in ms, or nil for a simple press (SPEC §3.3).
---@param option table
---@param holdAsPress boolean
---@return integer?
function settings.holdDuration(option, holdAsPress)
    local hold = option.hold

    if holdAsPress or not hold then return nil end

    if hold == true then return settings.HOLD_DEFAULT end
    if type(hold) ~= 'number' or hold ~= hold then return nil end
    if hold <= 0 then return nil end

    return math.floor(math.min(settings.HOLD_MAX, math.max(settings.HOLD_MIN, hold)))
end

---Number of dots allowed per frame.
---@param s ProximitySettings
---@return integer
function settings.dotBudget(s)
    if s.dotDistance <= 0 then return 0 end
    return math.min(s.maxDots, s.drawSprite)
end

return settings
