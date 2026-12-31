-- For finding a place for a fight: Shift+F8 opens a list of places of the game's own map and takes
-- the player to the chosen one, where F8 (client/scripts/dev_spots.lua) measures the open floor.
-- The last tab has the spots F8 saved, the newest first. The list also turns day into night and back,
-- until the mode starts again. Alone and between fights only. The positions are those of github.com/o8sume/dd2-teleport (MIT).
-- Runs on the host only. To take it out, delete this file and its lines in authority.lua.

local arenas = require("core_arenas")
local to_ring = require("dev_to_ring")
local wolf = require("boss_wolf_settings")

local M = {}

local F8, SHIFT = 0x77, 0x10
local WINDOW = "places"
local SPOTS = "bossstrat_spots.json"     -- written by F8
local HOUR = "hour"
local DAY, NIGHT = 12, 20   -- NIGHT is start_hour in package.json
local ARENA = "arena"       -- the way back: from there the circle's door leads to the room
local RING = "ring"         -- where the wolf is fought
local GROUPS = {
    { id = "towns", label = "Towns", places = {
        { name = "Vernworth", x = 472.87, y = 27.79, z = -1043.21 },
        { name = "Bakbattahl", x = -1370.93, y = 108.40, z = 386.95 },
        { name = "Melve", x = 140.60, y = 153.46, z = -2121.79 },
        { name = "Harve Village", x = -403.74, y = 2.83, z = -719.72 },
        { name = "Checkpoint Rest Town", x = -1925.31, y = 236.48, z = -917.07 },
        { name = "Sacred Arbor", x = -503.59, y = 125.33, z = -2196.58 },
        { name = "Nameless Village", x = 1591.94, y = 35.92, z = -1371.44 },
    } },
    { id = "ruins", label = "Ruins and shrines", places = {
        { name = "Ancient Ruins", x = -1433.19, y = 94.71, z = -1304.27 },
        { name = "Mountain Shrine (Sphinx)", x = -1242.96, y = 193.37, z = -1654.86 },
        { name = "Frontier Shrine (Sphinx)", x = -2382.91, y = 272.15, z = -678.73 },
        { name = "Reverent Shrine", x = -1847.94, y = 82.59, z = -256.02 },
        { name = "Seafloor Shrine - Sacred Grounds", x = -483.63, y = -16.33, z = -255.67 },
    } },
    { id = "other", label = "Other places", places = {
        { name = "Dragonsbreath Tower", x = -2139.95, y = 254.65, z = 1036.64 },
        { name = "Moonglint Tower 3F", x = 323.27, y = 530.56, z = 1667.20 },
        { name = "Nera'Battahl Windrift (Medusa)", x = -1980.15, y = 74.04, z = 845.27 },
        { name = "Volcanic Island Camp", x = -258.60, y = 28.78, z = 1104.79 },
        { name = "Excavation Site", x = 319.19, y = 101.41, z = 1283.23 },
        { name = "Borderwatch Outpost", x = 360.55, y = 202.09, z = -2523.44 },
        { name = "Dragonforged", x = -1024.07, y = -0.83, z = -229.07 },
        { name = "Eini's Home", x = 161.01, y = 247.74, z = -2779.45 },
        { name = "Windwalker's Home", x = -977.07, y = 15.14, z = 1121.04 },
    } },
}

local down = false
local open = false
local is_day = false
local spots = {}            -- what F8 saved, read when the list opens

local function find(name)
    local spot = spots[tonumber(name:match("^Spot (%d+)$"))]
    if spot then
        return { name = name, x = spot.x, y = spot.y, z = spot.z }
    end
    for _, group in ipairs(GROUPS) do
        for _, place in ipairs(group.places) do
            if place.name == name then
                return place
            end
        end
    end
end

local function me_alone(api)
    return api.players.count() == 1 and api.players.me() or nil
end

local function close(api)
    if open then
        open = false
        api.ui.hide("all", WINDOW)
    end
end

local function show(api, me)
    local tabs = {}
    for index, group in ipairs(GROUPS) do
        local options = {}
        for n, place in ipairs(group.places) do
            options[n] = { id = place.name, label = place.name }
        end
        tabs[index] = { id = group.id, label = group.label, content = {
            { kind = "list", id = "list_" .. group.id, rows = "fill", options = options },
        } }
    end
    spots = json.load_file(SPOTS) or {}
    if #spots > 0 then
        local options = {}
        for n = #spots, 1, -1 do
            local sum = 0
            for _, metres in ipairs(spots[n].open) do
                sum = sum + metres
            end
            local name = "Spot " .. n
            options[#options + 1] = { id = name, label = name, detail = string.format("%.0f m open", sum / #spots[n].open) }
        end
        tabs[#tabs + 1] = { id = "spots", label = "My spots", content = {
            { kind = "list", id = "list_spots", rows = "fill", options = options },
        } }
    end
    open = true
    api.ui.show(me.pid, WINDOW, {
        title = "Travel to", input = "hold", closable = true, size = { w = 0.4, h = 0.6 }, z = 10,
        { kind = "tabs", id = "group", value = GROUPS[1].id, tabs = tabs },
        { kind = "button", id = HOUR, label = is_day and "Make it night" or "Make it day" },
        { kind = "button", id = RING, label = "The wolf's ring" },
        { kind = "button", id = ARENA, label = "Back to the arena" },
        { kind = "button", id = "exit", label = "Exit" },
    })
end

local function on_event(api, pid, event)
    if event.closed then
        open = false
        return
    end
    if event.element == HOUR then
        if open and me_alone(api) then
            is_day = not is_day
            api.world.set_time(is_day and DAY or NIGHT)
            api.log.info("places: it is " .. (is_day and "day" or "night"))
        end
        close(api)
        return
    end
    local place = event.value and find(event.value) or nil
    local ring = event.element == RING and arenas[wolf.ARENA] or nil
    local to = event.element == ARENA and to_ring.landing() or ring and ring.landing or place
    if not to and event.element ~= "exit" then
        return
    end
    local allowed = open and me_alone(api)
    close(api)
    if to and allowed then
        if ring then
            api.world.set_time(ring.hour)
            is_day = ring.hour == DAY
        end
        api.log.info(string.format("places: to %s, at %.2f, %.2f, %.2f",
            place and place.name or ring and "the wolf's ring" or "the arena", to.x, to.y, to.z))
        api.players.warp(pid, { x = to.x, y = to.y, z = to.z })
    end
end

function M.start(api)
    open, is_day = false, false
    api.ui.on(WINDOW, function(pid, event)
        on_event(api, pid, event)
    end)
end

function M.tick(api, between_fights)
    local pressed = reframework:is_key_down(F8) and reframework:is_key_down(SHIFT)
    local me = between_fights and me_alone(api)
    if not me then
        if pressed and not down then
            api.log.info("places: Shift+F8 only works alone and between fights")
        end
        close(api)
    elseif pressed and not down then
        if open then
            close(api)
        else
            show(api, me)
        end
    end
    down = pressed
end

return M
