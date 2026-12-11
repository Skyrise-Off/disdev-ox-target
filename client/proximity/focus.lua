-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Choice of the single focused anchor (SPEC §5.3): cone, score, hysteresis; occlusion with async probes (§5.4).
-- Scoring and hysteresis are pure Lua (tested offline); probes use natives and only run in game.

local settings = require 'client.proximity.settings'

local focus = {}

local rad, deg, sin, cos, acos, sqrt = math.rad, math.deg, math.sin, math.cos, math.acos, math.sqrt

---Forward unit vector of a camera rotation (degrees, rotation order 2).
---@return number x, number y, number z
function focus.forward(rotX, rotZ)
    local rx, rz = rad(rotX), rad(rotZ)
    local c = cos(rx)
    return -sin(rz) * c, cos(rz) * c, sin(rx)
end

---Angle in degrees between the forward vector and the direction camera -> point.
function focus.angle(camX, camY, camZ, fx, fy, fz, px, py, pz)
    local dx, dy, dz = px - camX, py - camY, pz - camZ
    local len = sqrt(dx * dx + dy * dy + dz * dz)

    if len < 1e-6 then return 0 end

    local d = (dx * fx + dy * fy + dz * fz) / len
    if d > 1 then d = 1 elseif d < -1 then d = -1 end

    return deg(acos(d))
end

---Score of a candidate (smaller is better): 0.7 x angle/cone + 0.3 x distance/promptRange.
function focus.score(angle, cone, distance, promptRange)
    return settings.ANGLE_WEIGHT * angle / cone + settings.DISTANCE_WEIGHT * distance / promptRange
end

---Tier of an anchor: 0 = specific (zone, model, entity), 1 = only global options, 2 = large zone (fixed prompt).
---A lower tier always wins; global-only anchors only beat a specific one that is out of the cone.
function focus.tier(anchor)
    if anchor.large then return 2 end
    if anchor.globalOnly then return 1 end
    return 0
end

---Cone of an anchor in degrees.
function focus.cone(anchor)
    if anchor.globalOnly and anchor.kind == 'body' then return settings.GLOBAL_CONE_DEG end
    return settings.CONE_DEG
end

---True when candidate a should replace b (lower tier, or a score 20 % better in the same tier).
function focus.better(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    return a.score < b.score * (1 - settings.SWITCH_MARGIN)
end

---Best candidate of a list (lowest tier, then lowest score).
function focus.best(candidates)
    local best

    for i = 1, #candidates do
        local c = candidates[i]

        if not best or c.tier < best.tier or (c.tier == best.tier and c.score < best.score) then
            best = c
        end
    end

    return best
end

---Hysteresis state machine. `candidates` holds anchors with .tier and .score already set.
---@param state { current?: table, challenger?: table, since?: number, locked?: boolean }
---@param candidates table[]
---@param now number ms
---@return table? focused
function focus.step(state, candidates, now)
    local current = state.current
    local stillCandidate = false

    if current then
        for i = 1, #candidates do
            if candidates[i] == current then
                stillCandidate = true
                break
            end
        end
    end

    if state.locked then
        if stillCandidate then return current end
        state.current, state.challenger, state.since = nil, nil, nil
        return nil
    end

    local best = focus.best(candidates)

    if not stillCandidate then
        state.current, state.challenger, state.since = best, nil, nil
        return best
    end

    if best and best ~= current and focus.better(best, current) then
        if state.challenger ~= best then
            state.challenger, state.since = best, now
        elseif now - state.since >= settings.SWITCH_MS then
            state.current, state.challenger, state.since = best, nil, nil
            return best
        end
    else
        state.challenger, state.since = nil, nil
    end

    return current
end

---Visibility decision of a finished probe: no hit, a hit on the candidate entity, a hit close to the anchor or
---(for zones) a hit inside the zone means visible.
---@param hit boolean
---@param hx number
---@param hy number
---@param hz number
---@param entityHit number
---@param anchor table (los or coords with x/y/z, entity?, zone?)
---@param containsFn? fun(zone: table, x: number, y: number, z: number): boolean
function focus.visibleFromHit(hit, hx, hy, hz, entityHit, anchor, containsFn)
    if not hit then return true end
    if anchor.entity and entityHit == anchor.entity then return true end

    local c = anchor.los or anchor.coords
    local dx, dy, dz = hx - c.x, hy - c.y, hz - c.z

    if dx * dx + dy * dy + dz * dz <= settings.OCCLUSION_TOLERANCE ^ 2 then return true end

    if anchor.zone and containsFn then return containsFn(anchor.zone, hx, hy, hz) == true end

    return false
end

---------------------------------------------------------------- async probes (game only)

local TRACE_FLAGS = 1 + 2 + 16 -- world, vehicles, objects (peds excluded: the player never hides himself)
local TRACE_OPTIONS = 7

local pending = {} -- [handle] = { anchor = , field = 'camOccl' | 'headOccl' }
local pendingCount = 0

local function zoneContains(zone, x, y, z)
    local ok, inside = pcall(zone.contains, zone, vec3(x, y, z))
    return ok and inside
end

---Starts a probe from (x, y, z) to the anchor; the result lands in anchor[field] = { visible, at }.
function focus.probe(anchor, field, fromX, fromY, fromZ, now)
    local c = anchor.los or anchor.coords
    if not c then return end

    local slot = anchor[field]

    if slot and slot.pending then return end

    local handle = StartShapeTestLosProbe(fromX, fromY, fromZ, c.x, c.y, c.z, TRACE_FLAGS, anchor.entity or 0,
        TRACE_OPTIONS)

    if not slot then
        slot = {}
        anchor[field] = slot
    end

    slot.pending = true
    slot.startedAt = now
    pending[handle] = { anchor = anchor, field = field }
    pendingCount = pendingCount + 1
end

---Reads finished probes (non-blocking). Called once per frame by the draw thread.
function focus.pollProbes(now)
    if pendingCount == 0 then return end

    for handle, job in pairs(pending) do
        local status, hit, endCoords, _, entityHit = GetShapeTestResult(handle)

        if status ~= 1 then
            pending[handle] = nil
            pendingCount = pendingCount - 1

            local slot = job.anchor[job.field]
            slot.pending = false

            if status == 2 then
                slot.visible = focus.visibleFromHit(hit == true or hit == 1, endCoords.x, endCoords.y, endCoords.z,
                    entityHit, job.anchor, zoneContains)
                slot.at = now
            end
        end
    end
end

---Forgets every pending probe (resource stop / everything hidden).
function focus.resetProbes()
    for handle, job in pairs(pending) do
        -- a slot left « pending » would never be probed again (focus.probe returns early): the anchor could stay
        -- without prompt if it survives the reset (gate closed for less than one scan period)
        local slot = job.anchor[job.field]
        if slot then slot.pending = false end
        pending[handle] = nil
    end

    pendingCount = 0
end

---Last known visibility of an anchor for a probe field, and whether it should be refreshed.
---@return boolean? visible, boolean stale
function focus.visibility(anchor, field, now, ttl)
    local slot = anchor[field]
    if not slot or not slot.at then return nil, not (slot and slot.pending) end

    return slot.visible, not slot.pending and now - slot.at >= ttl
end

---True when the last result of a probe says visible and is at most `maxAge` ms old (nil maxAge = any age).
function focus.seen(anchor, field, now, maxAge)
    local slot = anchor[field]
    if not slot or not slot.at or slot.visible ~= true then return false end
    return not maxAge or now - slot.at <= maxAge
end

---Line of sight rule shared by the focus choice and the check before execution (SPEC §5.4, security audit m1).
---A large zone has no world anchor: the head probe must reach the zone (its point closest to the player, a hit
---inside the zone counts). Any other anchor needs the camera probe, and the head probe as well when `needHead`.
---@param anchor table
---@param now number
---@param needHead boolean
---@param maxAge? number ms, nil = last result whatever its age
function focus.losOk(anchor, now, needHead, maxAge)
    if anchor.large then return focus.seen(anchor, 'headOccl', now, maxAge) end
    if not focus.seen(anchor, 'camOccl', now, maxAge) then return false end
    return not needHead or focus.seen(anchor, 'headOccl', now, maxAge)
end

return focus
