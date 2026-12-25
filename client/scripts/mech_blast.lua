-- Explosions to look at, where an attack of the boss lands. They hurt nobody: the
-- damage is mech_cone.lua's.

local cast = require("coop/sync/shells/cast")
local lane = require("coop/core/hook_lane")
local shared = require("coop/sync/shells/shared")

local M = {}

-- enemies/golem.json uses it too, so the game has it loaded
local PATH = "AppSystem/ch/ch228/002/60/UserData/ch228002_60ShellParamData.user"
local ID = 2
local COLOR = { 1, 0.25, 0.02, 1 }
local STEP = 5      -- metres between two along a line
local CONE_STEP = 11    -- and in a cone

local function explode(x, y, z, size)
    lane.post(function()
        local characters = sdk.get_managed_singleton("app.CharacterManager")
        local player = characters and characters:call("get_ManualPlayer")
        if not player then
            return
        end
        local lx, ly, lz = shared.world_to_local(player, x, y, z)
        local rid, reason = cast.cast(player,
            { path = PATH, id = ID, size = size, cosmetic = true, marker = true, colors = { color = COLOR } },
            { position = Vector3f.new(lx, ly, lz), rotation = Quaternion.new(1, 0, 0, 0) })
        if not rid then
            log.info("[bossstrat] no explosion to see: " .. tostring(reason))
        end
    end, "bossstrat:blast")
end

-- One in the middle of a circle, a row of them along a line, or a cone full of them.
function M.show(hit)
    if not hit.half_width and hit.half_angle < 180 then
        local aim, half = math.atan(hit.dz, hit.dx), math.rad(hit.half_angle)
        for along = STEP, hit.length / 2, CONE_STEP do
            local sides = math.ceil(along * half / CONE_STEP)
            for side = -sides, sides do
                local angle = aim + half * 0.8 * side / sides
                explode(hit.x + math.cos(angle) * along, hit.y, hit.z + math.sin(angle) * along, hit.blast)
            end
        end
        return
    end
    if not hit.half_width then
        explode(hit.x, hit.y, hit.z, hit.blast)
        return
    end
    for along = STEP, hit.length, STEP do
        explode(hit.x + hit.dx * along, hit.y, hit.z + hit.dz * along, hit.blast)
    end
end

return M
