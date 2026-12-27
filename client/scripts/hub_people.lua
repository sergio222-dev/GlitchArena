-- The people who live in the room between fights: who they are, where they stand, what they wear and
-- its colours. core_people.lua makes them. They say nothing and the game offers no talk with them.
--
-- The list is hub_people_list.lua, part of the mode, so every player's game has the same people with
-- the same clothes and colours. F2 (dev_people_menu.lua) writes that file, only where the mode is
-- made; the other players get it when the package is saved or published from the Forge Studio.
--
-- Only the host's game makes them. DD2gether sends the host's people to the others and makes them
-- there, so theirs only leave room for them, and dress and paint them. Not tried with a second player yet.

local dye = require("dev_dye")
local files = require("coop/modes/package_files")
local people = require("core_people")

local M = {}

local PACKAGE = "sergiodev/bossstrat"
local LIST = "hub_people_list"
local LIST_FILE = files.client_root(PACKAGE) .. "scripts/" .. LIST .. ".lua"
local HEADER = [[
-- The people who live in the room, for every player. F2 writes this file (hub_people.lua, M.save).
-- id: the game's; spot: yaw in degrees, 0 towards +z; outfit: what they wear instead of their own, by
-- part: a style of coop/forge/human_styles.lua ("None" for nothing), its variant and its dyes;
-- pose: the action of the game they are kept in, none for just standing.

return ]]
local TRIES = 3
local AGAIN_SECONDS = 10
local PAINT_SECONDS = 0.5       -- the game builds the body again when its clothes change

local list                      -- as hub_people_list.lua
local shown = {}                -- outfits being tried on, by id
local posing = {}               -- poses being tried, by id; false for just standing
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
    list = M.copy(require(LIST))
    for _, person in ipairs(list) do
        person.outfit = person.outfit or {}
    end
end

-- A table as Lua code, its keys in order so that git shows only what changed.
local function code(value, indent)
    if type(value) == "number" then
        return (string.format("%.3f", value):gsub("%.?0+$", ""))
    elseif type(value) ~= "table" then
        return type(value) == "string" and string.format("%q", value) or tostring(value)
    end
    local inner, lines = indent .. "    ", {}
    for _, each in ipairs(value) do
        lines[#lines + 1] = inner .. code(each, inner)
    end
    local keys = {}
    for key in pairs(value) do
        if type(key) == "string" then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        lines[#lines + 1] = inner .. key .. " = " .. code(value[key], inner)
    end
    return #lines == 0 and "{}" or "{\n" .. table.concat(lines, ",\n") .. ",\n" .. indent .. "}"
end

-- Whether this is where the mode is made: its git repository is there, which players do not get.
function M.can_edit()
    local head = fs.read(files.root(PACKAGE) .. ".git/HEAD")
    return head ~= nil and head ~= ""
end

function M.save()
    local text = HEADER .. code(list, "") .. "\n"
    fs.write(LIST_FILE, text)
    local written = fs.read(LIST_FILE)
    if not written or written:gsub("\r\n", "\n") ~= text then      -- the game writes Windows' line ends
        log.info("[bossstrat] people: " .. LIST_FILE .. " could not be written")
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
        posing[id] = nil
        people.set_pose(id, nil)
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

-- The same with a pose: false for just standing, nil ends it.
function M.show_pose(id, pose)
    posing[id] = pose
end

local function pose_of(person)
    if posing[person.id] ~= nil then
        return posing[person.id] or nil
    end
    return person.pose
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
        people.set_pose(id, pose_of(person))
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
    shown, posing = {}, {}
    for _, person in ipairs(list) do
        people.release(person.id)
    end
end

read()

return M