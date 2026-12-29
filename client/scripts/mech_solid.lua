-- Lets bodies go through an object of the game that this mode made, or stops them again. It only
-- switches the object's own collision, so the floor and every other thing stay solid.

local M = {}

-- What an object's collision can be made of. The first two are in coop/maps/loader.lua too.
local KINDS = { "via.physics.Colliders", "via.physics.CompositeColliderSet" }

local function switch(go, solid)
    local count = 0
    for _, kind in ipairs(KINDS) do
        local part = go:call("getComponent(System.Type)", sdk.typeof(kind))
        local class = part and part:get_type_definition()
        if class and class:get_method("set_Enabled") then
            part:call("set_Enabled", solid)
            count = count + 1
        end
    end
    local child = go:call("get_Transform"):call("get_Child")
    while child do
        count = count + switch(child:call("get_GameObject"), solid)
        child = child:call("get_Next")
    end
    return count
end

-- Returns how many parts it switched: 0 means the object's collision was not found.
function M.set(go, solid)
    return switch(go, solid)
end

return M
