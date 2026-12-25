-- Runs on every player's game: gives the room's objects (scripts/hub_room.lua) their size, which
-- api.gimmicks can't, and lights it. The light of the game's flames only reaches 3 metres,
-- so each one gets a light of ours over it.

local stone_size = require("mech_stone_size")

local M = {}

local SIZES = { room_table = 3.8, room_slab = 6, room_flame = 2.5 }   -- times their own size, by tag
local LIT = { "room_flame", "room_bench", "trainer" }   -- the tags of the objects with a flame
local HEIGHT = 2.5      -- metres over the object's foot
local INTENSITY = 50
local RANGE = 15        -- metres
local COLOR = { 1.0, 0.72, 0.42 }

local lights = {}       -- by the serial of the placed copy; false for one that failed

local function drop(serial)
    local light = lights[serial]
    lights[serial] = nil
    if light then
        if light:get_Valid() then
            light:destroy(light)
        end
        light:release()
    end
end

-- It hangs from the object, which the game keeps in place when it moves the world.
local function add(object, size)
    local go = sdk.find_type_definition("via.GameObject"):get_method("create(System.String)")
        :call(nil, "BossStratRoomLight"):add_ref()
    go:set_DrawSelf(true)
    go:set_UpdateSelf(true)
    local transform = go:get_Transform()
    transform:set_Parent(object:call("get_Transform"))
    transform:set_LocalPosition(Vector3f.new(0, HEIGHT / size, 0))
    local light = go:call("createComponent(System.Type)", sdk.typeof("via.render.PointLight"))
    if not light then
        go:destroy(go)
        go:release()
        return false
    end
    light:call("set_Color(via.vec3)", Vector3f.new(COLOR[1], COLOR[2], COLOR[3]))
    light:call("set_ReferenceEffectiveRange", RANGE)
    light:call("set_Intensity(System.Single)", INTENSITY)
    light:call("set_Enabled", true)
    return go
end

function M.tick(api)
    for tag, size in pairs(SIZES) do
        stone_size.apply(api, tag, size)
    end
    local view = _G.__mode_gimmicks_view
    local wanted = {}       -- the size of each object with a flame, by id
    for _, tag in ipairs(LIT) do
        for id in api.gimmicks.each(tag) do
            wanted[id] = SIZES[tag] or 1
        end
    end
    local there = {}
    for serial, copy in pairs(view and view.copies or {}) do
        if wanted[copy.id] and copy.state == "placed" and copy.go then
            there[serial] = true
            if lights[serial] == nil then
                lights[serial] = add(copy.go, wanted[copy.id])
                if not lights[serial] then
                    api.log.info("room: no light for " .. copy.id)
                end
            end
        end
    end
    for serial in pairs(lights) do
        if not there[serial] then
            drop(serial)
        end
    end
end

function M.stop()
    for serial in pairs(lights) do
        drop(serial)
    end
end

return M
