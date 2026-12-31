-- For finding a place for the fight: F8 notes where the player stands and how much
-- open floor there is around, on screen, in the log and in
-- reframework/data/bossstrat_spots.json. The log also gets the game's names of the
-- objects nearby. Shift+F8 is scripts/dev_places.lua, which travels. To take it out, delete this file and its
-- two lines in init.lua.

local raycast = require("coop/core/raycast")

local M = {}

local F8, SHIFT = 0x77, 0x10
local WINDOW = "spots"
local FILE = "bossstrat_spots.json"
local DIRECTIONS = 16
local REACH = 45        -- metres looked at in each direction
local STEP = 3
local MAX_RISE = 1.5    -- metres the floor may go up or down in one step
local EYE = 3           -- height the walls are looked for at
local SHOW_SECONDS = 8
local OBJECTS_WITHIN = 5    -- metres

local down = false
local shown_until

-- How far the floor goes on at `angle` without a wall, a gap or a steep slope,
-- and how much higher or lower than the start it gets.
local function look(from, angle)
    local dx, dz = math.cos(angle), math.sin(angle)
    local eye = from + Vector3f.new(0, EYE, 0)
    local wall = raycast.first_hit(eye, eye + Vector3f.new(dx * REACH, 0, dz * REACH))
    local limit = wall and (wall - eye):length() or REACH
    local open, height, slope = 0, 0, 0
    for distance = STEP, limit, STEP do
        local above = from + Vector3f.new(dx * distance, height + EYE, dz * distance)
        local floor = height + EYE - raycast.ground_distance(above)
        if math.abs(floor - height) > MAX_RISE then
            break
        end
        open, height = distance, floor
        if math.abs(height) > math.abs(slope) then
            slope = height
        end
    end
    return open, slope
end

local function log_objects(api, here)
    local manager = sdk.get_native_singleton("via.SceneManager")
    local scene = sdk.call_native_func(manager, sdk.find_type_definition("via.SceneManager"), "get_CurrentScene")
    local found = scene and scene:call("findComponents(System.Type)", sdk.typeof("app.GimmickBase"))
    for _, object in ipairs(found and found:get_elements() or {}) do
        local body = object:call("get_GameObject")
        local distance = (body:call("get_Transform"):call("get_Position") - here):length()
        if distance < OBJECTS_WITHIN then
            api.log.info(string.format("object nearby: %s (%s), %.1f m", body:call("get_Name"),
                object:get_type_definition():get_full_name(), distance))
        end
    end
end

local function note(api)
    local player = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    if not player then
        return
    end
    local transform = player:call("get_Transform")
    local here, world = transform:call("get_Position"), transform:call("get_UniversalPosition")
    local from = Vector3f.new(here.x, here.y, here.z)
    local spot = { x = world.x, y = world.y, z = world.z, open = {}, slope = {} }
    local sum, least = 0, REACH
    for n = 1, DIRECTIONS do
        local open, slope = look(from, (n - 1) * 2 * math.pi / DIRECTIONS)
        spot.open[n], spot.slope[n] = open, slope
        sum, least = sum + open, math.min(least, open)
    end
    local spots = json.load_file(FILE) or {}
    spots[#spots + 1] = spot
    json.dump_file(FILE, spots)
    local text = string.format("Spot %d saved: %.0f m open on average, %.0f m at the narrowest",
        #spots, sum / DIRECTIONS, least)
    api.log.info(string.format("%s, at %.2f, %.2f, %.2f", text, spot.x, spot.y, spot.z))
    api.ui.show(WINDOW, {
        anchor = "center", input = "none", frame = false,
        { kind = "text", text = text },
    })
    shown_until = os.clock() + SHOW_SECONDS
    log_objects(api, here)     -- last, so a failure loses nothing else
end

function M.tick(api)
    local pressed = reframework:is_key_down(F8)
    if pressed and not down and not reframework:is_key_down(SHIFT) then
        note(api)
    end
    down = pressed
    if shown_until and os.clock() > shown_until then
        shown_until = nil
        api.ui.hide(WINDOW)
    end
end

return M
