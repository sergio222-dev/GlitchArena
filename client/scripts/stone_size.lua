-- Makes the howl's stones and the arena's posts bigger. api.gimmicks has no size option, so this
-- scales each one's object on this game once DD2gether has placed it.

local M = {}

local scaled = {}   -- the size each placed copy got, by serial

-- Scales the objects with this tag.
function M.apply(api, tag, scale)
    local view = _G.__mode_gimmicks_view
    if not view then
        return
    end
    local wanted = {}
    for id in api.gimmicks.each(tag) do
        wanted[id] = true
    end
    for serial, copy in pairs(view.copies) do
        if wanted[copy.id] and copy.state == "placed" and copy.go and scaled[serial] ~= scale then
            scaled[serial] = scale
            copy.go:call("get_Transform"):call("set_LocalScale", Vector3f.new(scale, scale, scale))
            api.log.info(tag .. " " .. copy.id .. " scaled x" .. scale)
        end
    end
end

return M
