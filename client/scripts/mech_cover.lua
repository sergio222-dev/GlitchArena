-- Whether a stone stands between the howl and a player, seen from above.

local M = {}

-- `from` and `to` are { x, z }, `stones` a list of them. `radius` is how far a
-- stone covers to each side of its middle.
function M.behind(from, to, stones, radius)
    local dx, dz = to.x - from.x, to.z - from.z
    local length2 = dx * dx + dz * dz
    if length2 == 0 then
        return false
    end
    for _, stone in ipairs(stones) do
        local sx, sz = stone.x - from.x, stone.z - from.z
        -- how far along the line the stone is: 0 at the howl, 1 at the player
        local along = (sx * dx + sz * dz) / length2
        if along > 0 and along < 1 then
            local off_x, off_z = sx - along * dx, sz - along * dz
            if off_x * off_x + off_z * off_z <= radius * radius then
                return true
            end
        end
    end
    return false
end

return M
