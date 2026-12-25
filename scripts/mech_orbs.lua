-- The coloured orbs and the shields they give. An orb lies on the floor until a
-- player walks into it; then a shield of its colour stands on that spot for a few
-- seconds, and everyone inside it takes no damage. Runs on the host only: each
-- player's game holds the damage back (client/scripts/mech_shield.lua).

local harpy = require("boss_harpy_settings")

local M = {}

local orbs = {}       -- by colour: { pos, armed }, armed once nobody stood on it
local shields = {}    -- by colour: seconds left

local function show_orb(api, color, pos)
    local id, argb = "orb_" .. color, harpy.ORB_COLORS[color]
    api.markers.show(id, { pos = pos, radius = harpy.ORB_RADIUS, color = argb, label = harpy.ORB_LABELS[color] })
    for n, share in ipairs(harpy.ORB_GLOW) do
        api.markers.show(id .. "_glow" .. n, { pos = pos, radius = harpy.ORB_RADIUS * share, color = argb })
    end
end

local function hide_orb(api, color)
    api.markers.hide("orb_" .. color)
    for n in ipairs(harpy.ORB_GLOW) do
        api.markers.hide("orb_" .. color .. "_glow" .. n)
    end
end

function M.drop(api, color, pos)
    orbs[color] = { pos = pos }
    show_orb(api, color, pos)
    api.log.info(string.format("%s orb at %.1f, %.1f, %.1f", color, pos.x, pos.y, pos.z))
end

-- Whether an orb lies closer than `distance` to `pos`.
function M.near(pos, distance)
    for _, orb in pairs(orbs) do
        local dx, dz = pos.x - orb.pos.x, pos.z - orb.pos.z
        if dx * dx + dz * dz < distance * distance then
            return true
        end
    end
    return false
end

local function take(api, color, pid)
    local pos = orbs[color].pos
    orbs[color] = nil
    hide_orb(api, color)
    shields[color] = harpy.SHIELD_SECONDS
    api.markers.show("shield_" .. color, { pos = pos, radius = harpy.SHIELD_RADIUS, color = harpy.ORB_COLORS[color] })
    api.state.table("shield"):set(color, { x = pos.x, z = pos.z, radius = harpy.SHIELD_RADIUS })
    api.log.info(color .. " shield, taken by " .. tostring(pid))
end

local function end_shield(api, color)
    shields[color] = nil
    api.markers.hide("shield_" .. color)
    api.state.table("shield"):remove(color)
end

function M.tick(api, dt)
    for color, left in pairs(shields) do
        shields[color] = left - dt
        if shields[color] <= 0 then
            end_shield(api, color)
        end
    end
    for _, color in ipairs(harpy.COLORS) do
        local orb = orbs[color]
        if orb then
            local pid = api.markers.inside("orb_" .. color)[1]
            if not pid then
                orb.armed = true
            elseif orb.armed then    -- whoever made it drop has to step off first
                take(api, color, pid)
            end
        end
    end
end

function M.stop(api)
    for _, color in ipairs(harpy.COLORS) do
        hide_orb(api, color)
        end_shield(api, color)
    end
    orbs, shields = {}, {}
end

return M
