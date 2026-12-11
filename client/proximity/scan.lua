-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Scan thread (SPEC §8.1): nearby zones and entities, anchors, option filters with a canInteract budget.
-- Options are never modified: the visibility of each option is cached per anchor in a weak-keyed table.

local settings = require 'client.proximity.settings'
local anchors = require 'client.proximity.anchors'

local scan = {}

---@type table<string, table> every live anchor by key
scan.byKey = {}
---@type table[] live anchors (array, rebuilt every pass)
scan.list = {}
---@type table[] at most MAX_DRAW_ANCHORS anchors with visible options, nearest first (positions updated per frame)
scan.drawList = {}
---@type integer incremented after every pass (the draw thread refreshes the focused options on change)
scan.version = 0

local hooks, cfg, api
local globalOptions -- addGlobalOption list (api.getTargetOptions().__global)
local passId = 0
local objectPasses = 0 -- passes since the object pool was last read
local nearSkipped = false -- a prefiltered global-only entity is close enough to keep the fast scan period
local budget = { left = 0 } -- canInteract budget of the current pass (reused, no allocation per pass)

-- object pool at idle (perf audit): a far object is only read again once the player could have reached it
local objectNext, objectNextSwap = {}, {} -- [handle] = game time of the next read
local lastObjectPlayer, lastObjectAt = { x = 0, y = 0, z = 0 }, nil

local function byCheckedAt(a, b) return a.checkedAt < b.checkedAt end

local function hasAny(list) return list ~= nil and #list > 0 end

local LIST_ORDER = { 'entity', 'global', 'localEntity', 'model' } -- upstream menu order (sorted keys)
local weakKeys = { __mode = 'k' }

---@param h table hooks from client/main.lua
---@param s ProximitySettings
function scan.init(h, s)
    hooks, cfg = h, s
    api = require 'client.api'
    globalOptions = api.getTargetOptions().__global
end

---@return table anchor
local function getAnchor(key, pool)
    local anchor = scan.byKey[key]

    if not anchor then
        anchor = {
            key = key,
            pool = pool,
            visible = setmetatable({}, weakKeys),
            entries = {},
            visibleList = {},
            checkedAt = 0,
        }
        scan.byKey[key] = anchor
    end

    anchor.seen = passId
    return anchor
end

---Adds one option to an anchor's entry list (rebuilt each pass).
local function addEntry(anchor, option, isGlobal)
    local entries = anchor.entries
    entries[#entries + 1] = option

    if not isGlobal then anchor.globalOnly = false end

    local d = option.distance or 7
    if d > anchor.maxDistance then anchor.maxDistance = d end
end

local function resetEntries(anchor)
    table.wipe(anchor.entries)
    anchor.globalOnly = true
    anchor.maxDistance = 0
end

---------------------------------------------------------------- zones

local function scanZones()
    if not Zones then return end

    local nearby = lib.zones.getNearbyZones()

    for i = 1, #nearby do
        local zone = nearby[i]
        local options = zone.options

        if options and #options > 0 then
            local anchor = getAnchor('z' .. zone.id, 'zone')
            anchor.kind = 'zone'
            anchor.zone = zone
            anchor.entity = nil
            anchor.large = anchors.zoneSize(zone) > settings.LARGE_ZONE
            anchor.noDot = anchor.large or zone.drawSprite == false
            resetEntries(anchor)

            for j = 1, #options do
                addEntry(anchor, options[j], false)
            end
        end
    end
end

---------------------------------------------------------------- entities

local function scanEntity(entity, player, radius2, ped, wanted2)
    if entity == ped then return end

    local coords = GetEntityCoords(entity)
    local dx, dy, dz = coords.x - player.x, coords.y - player.y, coords.z - player.z
    local dist2 = dx * dx + dy * dy + dz * dz

    local distance = math.sqrt(dist2)

    if dist2 > radius2 then return distance end

    local entityType = GetEntityType(entity)
    if entityType == 0 then return distance end

    local model = GetEntityModel(entity)
    local lists = api.getTargetOptions(entity, entityType, model)
    local pool = entityType == 3 and 'obj' or 'ent'

    -- dense streets: an entity that only has global options (every car's door bones) builds no anchor until it is
    -- within promptDistance + its radius, since such anchors never show a dot (anchors.globalOutOfReach)
    local farGlobal = hasAny(lists.global)
        and not (hasAny(lists.model) or hasAny(lists.entity) or hasAny(lists.localEntity))
        and anchors.globalOutOfReach(dist2, cfg.promptDistance, anchors.radius(model))

    if farGlobal and dist2 <= wanted2 then nearSkipped = true end

    local ahead = false
    if entityType == 2 then
        local forward = GetEntityForwardVector(entity)
        ahead = dx * forward.x + dy * forward.y < 0.0 -- dx, dy: from the player to the entity
    end

    for l = 1, #LIST_ORDER do
        local name = LIST_ORDER[l]
        local options = lists[name]

        if options and #options > 0 then
            local isGlobal = name == 'global'

            for i = 1, #options do
                local option = options[i]
                -- an offset can sit outside the model: never prefiltered
                local place = anchors.placeOf(option, entityType, ahead)
                local skip = farGlobal and not place.offset
                local boneIndex, boneName
                if not skip and option.bones then
                    boneIndex, boneName = anchors.resolveBone(entity, model, option.bones)
                end
                local key, kind

                if not skip then key, kind = anchors.optionKey(place, boneIndex) end

                if key then
                    key = 'e' .. entity .. ':' .. key
                    local anchor = scan.byKey[key]

                    if not anchor or anchor.seen ~= passId then
                        anchor = getAnchor(key, pool)
                        anchor.kind = kind
                        anchor.entity = entity
                        anchor.entityType = entityType
                        anchor.model = model
                        anchor.boneIndex = boneIndex
                        anchor.boneName = boneName
                        anchor.handleIndex = anchors.handleBone(entity, model, boneName)
                        anchor.dims = anchors.dims(model)
                        anchor.offset = kind == 'offset' and anchors.offsetFor(place, model) or nil
                        anchor.large = false
                        anchor.noDot = false
                        resetEntries(anchor)
                    end

                    addEntry(anchor, option, isGlobal)
                end
            end
        end
    end

    return distance
end

---Delay before a far object is read again: the time the player needs to cover the gap at OBJECT_SPEED.
---@param distance number player -> object origin
---@param radius number scan radius
---@return number ms
function scan.objectRecheckDelay(distance, radius)
    local gap = distance - radius
    if gap <= 0 then return 0 end
    return gap / settings.OBJECT_SPEED * 1000
end

---Forgets the object position cache when the player moved faster than OBJECT_SPEED allows (teleport, respawn).
---@return boolean wiped
function scan.checkObjectCache(px, py, pz, now)
    local last = lastObjectPlayer
    local wiped = false

    if lastObjectAt then
        local dx, dy, dz = px - last.x, py - last.y, pz - last.z
        local allowed = settings.OBJECT_SPEED * (now - lastObjectAt) / 1000 + 2.0

        if dx * dx + dy * dy + dz * dz > allowed * allowed then
            table.wipe(objectNext)
            wiped = true
        end
    end

    last.x, last.y, last.z, lastObjectAt = px, py, pz, now
    return wiped
end

---@return boolean objectsScanned
local function scanEntities(player, ped, wanted2, settled)
    local radius = math.max(cfg.dotDistance, cfg.promptDistance) + settings.ENTITY_MARGIN
    local radius2 = radius * radius

    local pool = GetGamePool('CVehicle')
    for i = 1, #pool do scanEntity(pool[i], player, radius2, ped, wanted2) end

    pool = GetGamePool('CPed')
    for i = 1, #pool do scanEntity(pool[i], player, radius2, ped, wanted2) end

    objectPasses = objectPasses + 1
    if objectPasses < (settled and settings.OBJECT_EVERY_SETTLED or settings.OBJECT_EVERY) then return false end
    objectPasses = 0

    -- the object pool never shares a frame with the vehicle and ped pools (no resmon peak)
    Wait(0)
    player = GetEntityCoords(cache.ped)
    local now = GetGameTimer()
    scan.checkObjectCache(player.x, player.y, player.z, now)
    pool = GetGamePool('CObject')
    local read = 0

    for i = 1, #pool do
        local entity = pool[i]
        local nextAt = objectNext[entity]

        if nextAt and now < nextAt then
            objectNextSwap[entity] = nextAt -- still too far to matter: no native call
        else
            -- slices count real reads only, so a cached pool costs one frame
            read = read + 1

            if read % settings.OBJECT_SLICE == 0 then
                Wait(0)
                player = GetEntityCoords(cache.ped)
                now = GetGameTimer()
            end

            if DoesEntityExist(entity) then
                local distance = scanEntity(entity, player, radius2, ped, wanted2)
                if distance then objectNextSwap[entity] = now + scan.objectRecheckDelay(distance, radius) end
            end
        end
    end

    -- handles no longer in the pool are dropped (they may be reused by another object)
    objectNext, objectNextSwap = objectNextSwap, table.wipe(objectNext)

    return true
end

---------------------------------------------------------------- filters

---Visible options of an anchor, re-evaluated now. Options with canInteract consume the budget.
---@param anchor table
---@param player vector3
---@param now number
---@param budget? { left: integer } nil = unlimited (focused anchor, check before execution)
---@return boolean evaluated
function scan.evaluate(anchor, player, now, budget)
    local coords = anchors.update(anchor, player)

    if not coords then
        table.wipe(anchor.visibleList)
        return true
    end

    local entries = anchor.entries
    local promptRange, dotRange = anchors.ranges(anchor.maxDistance, cfg)
    anchor.promptRange, anchor.dotRange = promptRange, dotRange

    local reach = (anchor.noDot or anchor.globalOnly) and promptRange or math.max(promptRange, dotRange)
    local list = anchor.visibleList

    if anchor.distance > reach or not anchors.sameFloor(anchor.nearest.z, player.z) then
        table.wipe(list)
        anchor.checkedAt = now
        return true
    end

    if budget then
        local cost = 0

        for i = 1, #entries do
            if entries[i].canInteract then cost = cost + 1 end
        end

        -- an anchor costing more than the whole budget (13+ canInteract, e.g. many addGlobalPlayer options) would
        -- starve forever: it runs alone when the budget is still full (oldest checkedAt comes first in the pass)
        if cost > 0 and budget.left < cost and budget.left < settings.CANINTERACT_BUDGET then return false end
        budget.left = budget.left - cost
    end

    local visible = anchor.visible
    local entity = anchor.entity or 0
    local filterCoords = anchor.nearest
    local n = 0
    table.wipe(list)

    for i = 1, #entries do
        local option = entries[i]
        local hide

        if anchor.kind == 'zone' then
            hide = hooks.shouldHide(option, anchor.distance, filterCoords, entity)
        else
            hide = hooks.shouldHide(option, anchor.distance, filterCoords, entity, anchor.entityType, anchor.model)
        end

        visible[option] = not hide

        if not hide then
            n = n + 1
            list[n] = option
        end
    end

    anchor.checkedAt = now
    return true
end

---Options shown for the focused anchor: its own visible options, then addGlobalOption options (distance 0, as
---upstream). Global options alone never make a prompt (SPEC §5.1).
---@param anchor table
---@param out table
---@return table out
function scan.focusedOptions(anchor, out)
    table.wipe(out)
    local list = anchor.visibleList
    local n = #list

    if n == 0 then return out end

    for i = 1, n do out[i] = list[i] end

    local entity = anchor.entity or 0

    for i = 1, #globalOptions do
        local option = globalOptions[i]

        if option.name ~= 'builtin:goback' then
            local hide

            if anchor.kind == 'zone' then
                hide = hooks.shouldHide(option, 0, anchor.nearest, entity)
            else
                hide = hooks.shouldHide(option, 0, anchor.nearest, entity, anchor.entityType, anchor.model)
            end

            if not hide then
                n = n + 1
                out[n] = option
            end
        end
    end

    return out
end

---addGlobalOption list (shared with upstream; may hold the upstream « go back » row while ALT is used).
function scan.globalList()
    return globalOptions
end

---One scan pass. Returns true when something is close enough to use the fast period.
---@param ctx { focused?: table, menuOpen: boolean, settled?: boolean }
---@return boolean busy
function scan.pass(ctx)
    passId = passId + 1

    local ped = cache.ped
    local player = GetEntityCoords(ped)
    local now = GetGameTimer()

    local wanted = math.max(cfg.dotDistance, cfg.promptDistance) + 2
    nearSkipped = false

    scanZones()
    local objectsScanned = scanEntities(player, ped, wanted * wanted, ctx.settled)
    player = GetEntityCoords(ped)

    -- drop anchors that disappeared (objects are only checked on their turn)
    local list = scan.list
    table.wipe(list)

    for key, anchor in pairs(scan.byKey) do
        local stale = anchor.seen ~= passId and (anchor.pool ~= 'obj' or objectsScanned)

        if anchor.pool == 'zone' and anchor.zone and not Zones[anchor.zone.id] then stale = true end

        if stale then
            scan.byKey[key] = nil
            anchor.dead = true
        else
            list[#list + 1] = anchor
        end
    end

    -- filters: focused anchor first (unlimited), then the others in turn within the canInteract budget
    local focused = ctx.focused
    budget.left = settings.CANINTERACT_BUDGET

    if focused and not focused.dead then
        scan.evaluate(focused, player, now)
    end

    if not ctx.menuOpen then
        table.sort(list, byCheckedAt)

        for i = 1, #list do
            local anchor = list[i]

            if anchor ~= focused and (now - anchor.checkedAt >= settings.RECHECK_MS or anchor.checkedAt == 0
                    or not anchor.hasCanInteract) then
                scan.evaluate(anchor, player, now, budget)
            end
        end
    end

    local busy = nearSkipped

    for i = 1, #list do
        local anchor = list[i]
        if anchor.distance and anchor.distance <= wanted then
            busy = true
        end

        local has = false
        local entries = anchor.entries
        for j = 1, #entries do
            if entries[j].canInteract then has = true break end
        end
        anchor.hasCanInteract = has
    end

    scan.pickNearest(list, math.max(settings.MAX_DRAW_ANCHORS, settings.dotBudget(cfg)), scan.drawList)
    scan.version = scan.version + 1
    return busy
end

local function byDistance(a, b) return a.distance < b.distance end

---Keeps the `n` nearest anchors that have visible options (the only ones the draw thread updates per frame).
---@param list table[]
---@param n integer
---@param out table[]
function scan.pickNearest(list, n, out)
    table.wipe(out)

    for i = 1, #list do
        local anchor = list[i]
        if not anchor.dead and anchor.distance and #anchor.visibleList > 0 then out[#out + 1] = anchor end
    end

    table.sort(out, byDistance)

    for i = #out, n + 1, -1 do out[i] = nil end

    return out
end

---Forgets every anchor (gate closed, mode change, resource stop).
function scan.clear()
    for key, anchor in pairs(scan.byKey) do
        anchor.dead = true
        scan.byKey[key] = nil
    end

    table.wipe(scan.list)
    table.wipe(scan.drawList)
    table.wipe(objectNext)
    lastObjectAt = nil
end

return scan
