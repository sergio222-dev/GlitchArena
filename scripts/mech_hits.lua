-- Tells every player's game that an attack landed. Each game then checks whether it
-- reached its own player (client/scripts/mech_cone.lua). Runs on the host only.
--
-- A hit is a shape of core_cone_shape.lua plus: name, damage in HP, and maybe
--   near, full    metres: it takes nothing up to `near`, more and more up to `full`, then all
--   slow          how it slows whoever it hits, { first, most, seconds } (client/scripts/mech_slow.lua)
--   quiet         whether it leaves what the player is doing alone, instead of making them flinch
--   only          the id of the one player it can hurt
--   launch, lift  metres per second it sends a player off with
--   debuff        whether it leaves one more stack of the debuff (mech_debuff.lua)
--   wave          hits with the same one hurt a player only once
--   y, blast      the height and size of the explosions that show it

local M = {}

local SECONDS = 1       -- how long a hit stays shared, so every game sees it

local count = 0         -- how many hits landed, to tell them apart
local shared = {}       -- seconds until each one is taken away, by its key

function M.share(api, hit)
    count = count + 1
    hit.number = count
    local key = tostring(count)
    api.state.table("cone"):set(key, hit)
    shared[key] = SECONDS
    api.log.info(hit.name .. " lands")
end

function M.tick(api, dt)
    for key, left in pairs(shared) do
        shared[key] = left - dt
        if shared[key] <= 0 then
            shared[key] = nil
            api.state.table("cone"):remove(key)
        end
    end
end

function M.stop(api)
    for key in pairs(shared) do
        api.state.table("cone"):remove(key)
    end
    shared = {}
end

return M
