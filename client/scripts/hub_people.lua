-- The people who live in the room between fights: who they are, where they stand, what they wear and
-- its colours. core_people.lua makes them. They say nothing and the game offers no talk with them.
--
-- The list is the one in reframework/data/bossstrat_people.json, which F2 writes
-- (dev_people_menu.lua), or PEOPLE when there is no such file, as on the other players' games. To
-- give everyone the people of that file, copy them to PEOPLE.
--
-- Only the host's game makes them. DD2gether sends the host's people to the others and makes them
-- there, so theirs only leave room for those of PEOPLE. Not tried with a second player yet.

local dye = require("dev_dye")
local people = require("core_people")

local M = {}

-- id: the game's; spot: yaw in degrees, 0 towards +z; outfit, by the names in core_people.PARTS:
--   { style, variant, dye = { metal = { id, name, r, g, b, finish }, cloth = ... } }, each optional
local PEOPLE = {
    -- keeps the closet: between its chest and the candles, facing the room
    { id = "ch310002", name = "Wilhelmina", spot = { x = 725.41, y = 79.95, z = 2054.22, yaw = 90 }, outfit = {} },
}
local FILE = "bossstrat_people.json"
local TRIES = 3
local AGAIN_SECONDS = 10
local PAINT_SECONDS = 0.5       -- the game builds the body again when its clothes change

local list                      -- as PEOPLE
local shown = {}                -- outfits being tried on, by id
local tries, next_try = {}, {}  -- by id
local painted, next_paint = {}, 0

function M.copy(value)
    if type(value) ~= "table" then
        return value
    end
    local new = {}
    for key, each in pairs(value) do
        new[key] = M.copy(each)
    end
    return new
end

local function read()
    local saved = json.load_file(FILE)
    list = {}
    for _, person in ipairs(saved and saved.saved and (saved.people or {}) or M.copy(PEOPLE)) do
        if type(person) == "table" and type(person.id) == "string" and type(person.spot) == "table" then
            person.outfit = type(person.outfit) == "table" and person.outfit or {}
            list[#list + 1] = person
        end
    end
end

function M.save()
    -- saved: an empty list is not written as one, so this tells it from no list
    if json.dump_file(FILE, { saved = true, people = list }) == false then
        log.info("[bossstrat] people: " .. FILE .. " could not be written")
        return false
    end
    return true
end

function M.list()
    return list
end

function M.get(id)
    for index, person in ipairs(list) do
        if person.id == id then
            return person, index
        end
    end
end

-- Not kept until M.save.
function M.add(person)
    if not M.get(person.id) then
        list[#list + 1] = person
    end
end

function M.remove(id)
    local _, index = M.get(id)
    if index then
        table.remove(list, index)
        shown[id], tries[id], next_try[id], painted[id] = nil, nil, nil, nil
        people.release(id)
        people.set_outfit(id, nil)
    end
end

function M.move(id, spot)
    M.get(id).spot = spot
    people.move(id, M.copy(spot))
end

-- Has a person wear an outfit without changing theirs; nil ends it.
function M.show(id, outfit)
    shown[id] = outfit
    next_paint = 0
end

local function outfit_of(person)
    return shown[person.id] or person.outfit
end

-- As dev_dye.lua wants it: the colour of each "piece zone".
local function worn_of(outfit)
    local worn = {}
    for part, choice in pairs(outfit) do
        for zone, color in pairs(choice.dye or {}) do
            worn[part .. " " .. zone] = color
        end
    end
    return worn
end

local function paint(api)
    if os.clock() < next_paint then
        return
    end
    next_paint = os.clock() + PAINT_SECONDS
    for _, person in ipairs(list) do
        local worn, body = worn_of(outfit_of(person)), people.body(person.id)
        if not body then
            painted[person.id] = nil
        elseif next(worn) or painted[person.id] then
            dye.paint(api, body, worn)
            painted[person.id] = next(worn) ~= nil or nil
        end
    end
end

function M.tick(api)
    local chest = _G.__bossstrat_dresser
    local open = api.state.table("trainer"):get("now") ~= nil
    -- the closet's chest is made once the room is there
    if not (open and chest and chest.state == "placed" and people.works) then
        for _, person in ipairs(list) do
            people.release(person.id)
        end
        tries, next_try, painted = {}, {}, {}
        return
    end
    local me = api.players.me()
    if not me then
        return
    end
    for _, person in ipairs(list) do
        local id = person.id
        people.set_outfit(id, outfit_of(person))
        if not people.has(id) and (tries[id] or 0) < TRIES and os.clock() >= (next_try[id] or 0) then
            local place = function() return M.copy(person.spot) end
            if people.want(id, place, nil, api.authority.pid() ~= me.pid) then
                tries[id], next_try[id] = (tries[id] or 0) + 1, os.clock() + AGAIN_SECONDS
            end
        end
    end
    paint(api)
end

function M.stop()
    shown = {}
    for _, person in ipairs(list) do
        people.release(person.id)
    end
end

read()

return M
