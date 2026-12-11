-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Anchors (SPEC §5.1). Two points per anchor:
--   coords   where the dot / prompt is drawn: the middle of what the player aims at (the key cap sits exactly on it)
--   nearest  the point of the entity or zone closest to the player: distances, option filters, line of sight of bodies
-- The geometry helpers work on plain numbers so the offline tests can run them without the game.

local settings = require 'client.proximity.settings'

local anchors = {}

local CHEST_HEIGHT = 0.35 -- above the ped origin (pelvis)
local sqrt, max, min = math.sqrt, math.max, math.min

---@param v number
---@param lo number
---@param hi number
---@return number
local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

anchors.clamp = clamp

---------------------------------------------------------------- pure geometry

---Closest point of a sphere to p (p itself when inside).
---@return number x, number y, number z, number distance
function anchors.closestOnSphere(px, py, pz, cx, cy, cz, radius)
    local dx, dy, dz = px - cx, py - cy, pz - cz
    local d = sqrt(dx * dx + dy * dy + dz * dz)

    if d <= radius then return px, py, pz, 0 end

    local k = radius / d
    return cx + dx * k, cy + dy * k, cz + dz * k, d - radius
end

---Even-odd point in polygon test (2D).
---@param points { x: number, y: number }[]
function anchors.pointInPolygon(px, py, points)
    local inside = false
    local n = #points
    local j = n

    for i = 1, n do
        local a, b = points[i], points[j]

        if (a.y > py) ~= (b.y > py) and px < (b.x - a.x) * (py - a.y) / (b.y - a.y) + a.x then
            inside = not inside
        end

        j = i
    end

    return inside
end

---Closest point of segment ab to p (2D).
local function closestOnSegment(px, py, ax, ay, bx, by)
    local abx, aby = bx - ax, by - ay
    local len2 = abx * abx + aby * aby
    local t = 0

    if len2 > 0 then t = clamp(((px - ax) * abx + (py - ay) * aby) / len2, 0, 1) end

    return ax + abx * t, ay + aby * t
end

---Closest point of an extruded polygon (box and poly zones) to p: 2D distance to the outline (0 inside),
---combined with the vertical gap to [baseZ - halfHeight, baseZ + halfHeight].
---@param points { x: number, y: number, z?: number }[]
---@return number x, number y, number z, number distance
function anchors.closestOnPrism(px, py, pz, points, baseZ, halfHeight)
    local cx, cy

    if anchors.pointInPolygon(px, py, points) then
        cx, cy = px, py
    else
        local best = math.huge
        local n = #points

        for i = 1, n do
            local a, b = points[i], points[i % n + 1]
            local qx, qy = closestOnSegment(px, py, a.x, a.y, b.x, b.y)
            local d = (px - qx) ^ 2 + (py - qy) ^ 2

            if d < best then best, cx, cy = d, qx, qy end
        end
    end

    local cz = clamp(pz, baseZ - halfHeight, baseZ + halfHeight)
    local dx, dy, dz = px - cx, py - cy, pz - cz

    return cx, cy, cz, sqrt(dx * dx + dy * dy + dz * dz)
end

---Largest horizontal dimension of a zone (box: width/length, sphere: diameter, poly: 2 x radius).
---@param zone table
---@return number
function anchors.zoneSize(zone)
    if zone.__type == 'sphere' then return (zone.radius or 2) * 2 end
    if zone.__type == 'box' then return max(zone.width or 0, zone.length or 0) end
    return (zone.radius or 0) * 2
end

---Closest point of a zone to p and its distance (SPEC §5.1).
---@param zone table ox_lib CZone (coords, __type, radius, polygon, thickness)
---@return number x, number y, number z, number distance
function anchors.closestOnZone(zone, px, py, pz)
    local c = zone.coords

    if zone.__type == 'sphere' then
        return anchors.closestOnSphere(px, py, pz, c.x, c.y, c.z, zone.radius or 2)
    end

    local polygon = zone.polygon

    if not polygon or #polygon < 3 then
        local dx, dy, dz = px - c.x, py - c.y, pz - c.z
        return c.x, c.y, c.z, sqrt(dx * dx + dy * dy + dz * dz)
    end

    local baseZ = polygon[1].z or c.z
    return anchors.closestOnPrism(px, py, pz, polygon, baseZ, (zone.thickness or 4) / 2)
end

---Point of a model bounding box closest to a point given in the entity's local frame, at chest height.
---@return number x, number y, number z (local frame)
function anchors.closestOnBox(lx, ly, lz, minX, minY, minZ, maxX, maxY, maxZ)
    return clamp(lx, minX, maxX), clamp(ly, minY, maxY), clamp(lz + CHEST_HEIGHT, minZ, maxZ)
end

---Middle of one axis of a model box, or for a long axis the point nearest to `v` that stays BODY_HALF inside the ends.
local function middle(v, lo, hi)
    local centre = (lo + hi) / 2
    local slack = max(0, (hi - lo) / 2 - settings.BODY_HALF)

    return clamp(v, centre - slack, centre + slack)
end

---Point of a model bounding box where the prompt is drawn: its middle. Something larger than 2 x BODY_HALF (car,
---container, lamp post) keeps the prompt in front of the player along its long axes. A ped gets it on the chest.
---@param lx number player in the entity's local frame
---@param isPed boolean?
---@return number x, number y, number z (local frame)
function anchors.bodyMiddle(lx, ly, lz, minX, minY, minZ, maxX, maxY, maxZ, isPed)
    local z = isPed and clamp(CHEST_HEIGHT, minZ, maxZ) or middle(lz + CHEST_HEIGHT, minZ, maxZ)

    return middle(lx, minX, maxX), middle(ly, minY, maxY), z
end

---Offset of an option in the entity's local frame (same maths as upstream shouldHide).
---@return number x, number y, number z
function anchors.localOffset(offset, absolute, minX, minY, minZ, maxX, maxY, maxZ)
    if absolute then return offset.x, offset.y, offset.z end

    return (maxX - minX) * offset.x + minX, (maxY - minY) * offset.y + minY, (maxZ - minZ) * offset.z + minZ
end

---Radius of the sphere around the model origin that holds its whole bounding box.
---@param d number[] {minX, minY, minZ, maxX, maxY, maxZ}
---@return number
function anchors.boundingRadius(d)
    local x = max(math.abs(d[1]), math.abs(d[4]))
    local y = max(math.abs(d[2]), math.abs(d[5]))
    local z = max(math.abs(d[3]), math.abs(d[6]))
    return sqrt(x * x + y * y + z * z)
end

---Prefilter of entities that only carry global options (addGlobalVehicle/Ped/Object/Player). Their anchors never
---show a dot and only prompt within promptDistance (SPEC §5.2); bone and body anchors stay inside the model bounding
---sphere (+ GLOBAL_PREFILTER_MARGIN for open doors). Beyond that, none of their anchors can ever be shown.
---@param dist2 number squared distance player -> entity origin
---@param promptDistance number
---@param radius number model bounding radius
---@return boolean
function anchors.globalOutOfReach(dist2, promptDistance, radius)
    local reach = promptDistance + radius + settings.GLOBAL_PREFILTER_MARGIN
    return dist2 > reach * reach
end

---Ranges of an anchor (SPEC §5.2).
---@param maxOptionDistance number largest option.distance of the anchor (default 7 per option)
---@param s ProximitySettings
---@return number promptRange, number dotRange
function anchors.ranges(maxOptionDistance, s)
    return min(s.promptDistance, maxOptionDistance), min(s.dotDistance, maxOptionDistance + 2)
end

---Interaction range of an anchor right now: shorter when it offers several options.
---@param anchor table
---@param focused boolean? the anchor already has the prompt
---@return number
function anchors.reach(anchor, focused)
    local range = anchor.promptRange or 0
    if #anchor.visibleList < 2 or anchor.large then return range end
    return min(range, settings.MULTI_RANGE + (focused and settings.MULTI_KEEP or 0))
end

---Dot alpha (0..1) from the distance (UI.md §2.2): full until promptDistance + 1, then linear to 0 at dotRange.
function anchors.dotAlpha(distance, promptDistance, dotRange)
    local full = promptDistance + 1

    if distance <= full then return 1 end
    if distance >= dotRange or dotRange <= full then return distance <= full and 1 or 0 end

    return 1 - (distance - full) / (dotRange - full)
end

---Offset keys, formatted once per option (options are rebuilt by their scripts, hence the weak keys).
local offsetKeys = setmetatable({}, { __mode = 'k' })

---Anchor key of an entity option: one anchor per bone, per offset, or the shared body anchor.
---@param option table
---@param boneIndex integer?
---@return string? key, 'bone' | 'offset' | 'body' kind
function anchors.optionKey(option, boneIndex)
    if option.bones then
        if not boneIndex then return nil, 'bone' end
        return 'b' .. boneIndex, 'bone'
    end

    local o = option.offset

    if o then
        local key = offsetKeys[option]

        if not key then
            key = ('o%.3f,%.3f,%.3f%s'):format(o.x, o.y, o.z, option.absoluteOffset and 'a' or '')
            offsetKeys[option] = key
        end

        return key, 'offset'
    end

    return 'body', 'body'
end

-- the storage of a vehicle (ox_inventory) has no place of its own: it goes with the trunk, or the hood when the player
-- is at the front (rear engines); its own canInteract says which one really opens
local TRUNK, HOOD = { offset = { x = 0.5, y = 0.0, z = 0.5 } }, { offset = { x = 0.5, y = 1.0, z = 0.5 } }

---Where an option goes: the option itself, or a stand-in with the place of the storage of a vehicle.
---@param option table
---@param entityType integer
---@param ahead boolean the player is in front of the middle of the entity
---@return table
function anchors.placeOf(option, entityType, ahead)
    if entityType == 2 and option.resource == 'ox_inventory' and not option.offset and not option.bones then
        return ahead and HOOD or TRUNK
    end
    return option
end

---------------------------------------------------------------- natives (game only)

---First bone of the option that exists on the entity (a list is ordered by preference: door before seat).
---Bone indexes only depend on the model: cached per model and bone name.
local boneCache = {}

---Bone index of a model by name (-1 is cached too), nil when missing. No closure: called per option and per pass.
local function boneIndex(byName, entity, name)
    local id = byName[name]

    if not id then
        id = GetEntityBoneIndexByName(entity, name)
        byName[name] = id
    end

    return id ~= -1 and id or nil
end

---@param entity number
---@param model number
---@param bones string | string[]
---@return integer? index, string? name
function anchors.resolveBone(entity, model, bones)
    local byName = boneCache[model]

    if not byName then
        byName = {}
        boneCache[model] = byName
    end

    if type(bones) == 'string' then return boneIndex(byName, entity, bones), bones end

    if type(bones) == 'table' then
        for i = 1, #bones do
            local id = boneIndex(byName, entity, bones[i])
            if id then return id, bones[i] end
        end
    end
end

-- the door bones of a vehicle are their hinges: the prompt is drawn on the handle instead, when the model has one
local HANDLES = {
    door_dside_f = 'handle_dside_f',
    door_pside_f = 'handle_pside_f',
    door_dside_r = 'handle_dside_r',
    door_pside_r = 'handle_pside_r',
}

---Bone the prompt is drawn on when it is not the bone of the option (door -> handle).
---@param boneName string?
---@return integer?
function anchors.handleBone(entity, model, boneName)
    local handle = HANDLES[boneName]
    return handle and (anchors.resolveBone(entity, model, handle)) or nil
end

---World position of an anchor for the given player position. Updates anchor.coords / nearest / los / distance.
---@param anchor table
---@param player vector3
---@return vector3? coords
function anchors.update(anchor, player)
    local kind = anchor.kind
    local x, y, z, distance

    if kind == 'zone' then
        local zone = anchor.zone
        x, y, z, distance = anchors.closestOnZone(zone, player.x, player.y, player.z)
        anchor.nearest = vec3(x, y, z)
        anchor.distance = distance

        if anchor.large then
            anchor.coords = anchor.nearest
        else
            anchor.coords = zone.coords
        end

        anchor.los = anchor.coords
        return anchor.coords
    end

    local entity = anchor.entity

    if not DoesEntityExist(entity) then
        anchor.coords = nil
        return
    end

    local coords, shown

    if kind == 'bone' then
        coords = GetEntityBonePosition_2(entity, anchor.boneIndex)

        if anchor.handleIndex then
            local handle = GetEntityBonePosition_2(entity, anchor.handleIndex)
            if #(handle - coords) <= settings.HANDLE_MAX then shown = handle end
        end
    elseif kind == 'offset' then
        local o = anchor.offset
        coords = GetOffsetFromEntityInWorldCoords(entity, o.x, o.y, o.z)
    else
        local d = anchor.dims
        local l = GetOffsetFromEntityGivenWorldCoords(entity, player.x, player.y, player.z)
        x, y, z = anchors.closestOnBox(l.x, l.y, l.z, d[1], d[2], d[3], d[4], d[5], d[6])
        coords = GetOffsetFromEntityInWorldCoords(entity, x, y, z)
        x, y, z = anchors.bodyMiddle(l.x, l.y, l.z, d[1], d[2], d[3], d[4], d[5], d[6], anchor.entityType == 1)
        shown = GetOffsetFromEntityInWorldCoords(entity, x, y, z)
    end

    anchor.coords = shown or coords
    anchor.nearest = coords
    anchor.los = coords
    anchor.distance = #(player - coords)

    return anchor.coords
end

---Model dimensions as a flat array {minX, minY, minZ, maxX, maxY, maxZ}, cached per model.
local dimsCache = {}

function anchors.dims(model)
    local d = dimsCache[model]

    if not d then
        local mn, mx = GetModelDimensions(model)
        d = { mn.x, mn.y, mn.z, mx.x, mx.y, mx.z }
        dimsCache[model] = d
    end

    return d
end

---Bounding radius of a model, cached per model.
local radiusCache = {}

function anchors.radius(model)
    local r = radiusCache[model]

    if not r then
        r = anchors.boundingRadius(anchors.dims(model))
        radiusCache[model] = r
    end

    return r
end

---Local offset vector of an offset option for an entity model.
function anchors.offsetFor(option, model)
    local d = anchors.dims(model)
    local x, y, z = anchors.localOffset(option.offset, option.absoluteOffset, d[1], d[2], d[3], d[4], d[5], d[6])
    return vec3(x, y, z)
end

---True when the anchor is within the height gate of the player (other floor = hidden).
function anchors.sameFloor(anchorZ, playerZ)
    return math.abs(anchorZ - playerZ) <= settings.HEIGHT_GATE
end

return anchors
