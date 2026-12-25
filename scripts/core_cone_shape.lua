-- Whether a point is inside a cone, or a straight line,, seen from above. The same file is in client/scripts/.

local M = {}

-- With `half_width` instead of `half_angle` it is a line that wide to each side.
-- `cone` is { x, z, dx, dz, length, half_angle }: where it starts, the way it
-- goes (length 1), metres, and degrees to each side. `size` is how far the thing
-- at `pos` reaches around its middle.
function M.holds(cone, pos, size)
    local x, z = pos.x - cone.x, pos.z - cone.z
    if cone.half_width then
        local along, across = x * cone.dx + z * cone.dz, math.abs(x * cone.dz - z * cone.dx)
        return along >= -size and along <= cone.length + size and across <= cone.half_width + size
    end
    local distance = math.sqrt(x * x + z * z)
    if distance <= size + 0.01 then
        return true
    elseif distance > cone.length + size then
        return false
    end
    local off = math.acos(math.max(-1, math.min(1, (x * cone.dx + z * cone.dz) / distance)))
    return off <= math.rad(cone.half_angle) + math.asin(size / distance)
end

return M
