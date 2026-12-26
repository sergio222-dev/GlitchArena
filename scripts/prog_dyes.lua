-- The colours of each player's gear, kept between sessions for each class. Everyone has those of DYES,
-- and a boss with DYE in its settings gives one of them with a finish, for the ranks that have `dye`. Players choose at the
-- closet's chest (client/scripts/dev_dresser.lua) and each game paints its own player
-- (client/scripts/dev_dye.lua). Runs on the host only.

local gear = require("prog_gear")
local settings = require("core_settings")

local M = {}

local FINISHES = { chrome = "chromatic" }     -- as the players read them

local bosses = {}       -- the settings of each boss, by name

-- What can be painted: a piece and a zone of it, as client/scripts/dev_dye.lua calls them.
local PLACES = { ["wp whole"] = true }
for _, piece in ipairs({ "helm", "tops", "pants", "mantle" }) do
    PLACES[piece .. " metal"], PLACES[piece .. " cloth"] = true, true
end

local function saved(api)
    return api.data("dyes")             -- { <class id> = { <place> = colour id } } by player id; "red" or "red chrome"
end

local function earned(api)
    return api.data("boss_dyes")        -- { <boss name> = true } by player id
end

-- Not the name of a saved one: api.data and api.state share their names.
local function shared(api)
    return api.state.table("dye_box")   -- { palette, worn } by player id
end

-- A boss's colour, or nil. `boss`: who gives it, for a player who doesn't have it yet.
local function boss_dye(name, has_it)
    local boss = bosses[name]
    for _, dye in ipairs(boss and boss.DYE and settings.DYES or {}) do
        if dye.id == boss.DYE.color then
            return { id = dye.id .. " " .. boss.DYE.finish, name = dye.name .. " (" .. FINISHES[boss.DYE.finish] .. ")",
                r = dye[1], g = dye[2], b = dye[3], finish = boss.DYE.finish, boss = not has_it and boss.NAME or nil }
        end
    end
end

-- The name of what a boss gives, or nil.
function M.name_of(name)
    local dye = boss_dye(name, true)
    return dye and dye.name
end

-- Every colour, each boss's after its plain one; those the player doesn't have yet, last.
local function palette(api, pid)
    local mine, list, locked, special = earned(api):get(pid) or {}, {}, {}, {}
    for _, name in ipairs(settings.BOSSES) do
        special[#special + 1] = boss_dye(name, mine[name])
    end
    for _, dye in ipairs(settings.DYES) do
        list[#list + 1] = { id = dye.id, name = dye.name, r = dye[1], g = dye[2], b = dye[3] }
        for _, other in ipairs(special) do
            if other.id:match("^%S+") == dye.id then
                local where = other.boss and locked or list
                where[#where + 1] = other
            end
        end
    end
    table.move(locked, 1, #locked, #list + 1, list)
    return list
end

-- The colours of a palette that can be worn, by id.
local function wearable(list)
    local ids = {}
    for _, dye in ipairs(list) do
        ids[dye.id] = not dye.boss or nil
    end
    return ids
end

local function class_of(api, pid)
    return api.characters.ready(pid) and gear.class_of(api.characters.get(pid).job) or nil
end

-- Tells a player's game the colours it can choose and what their class wears.
function M.show(api, pid)
    local class = class_of(api, pid)
    if not class then
        return
    end
    local list, worn = palette(api, pid), {}
    local allowed = wearable(list)
    for place, id in pairs((saved(api):get(pid) or {})[class.id] or {}) do
        worn[place] = allowed[id] and id or nil     -- one that is no longer in the game goes
    end
    shared(api):set(pid, { palette = list, worn = worn })
end

-- `places`: a list; `id`: a colour's, or nil for the gear's own.
local function wear(api, pid, places, id)
    local class = class_of(api, pid)
    if not class or type(places) ~= "table" or id ~= nil and not wearable(palette(api, pid))[id] then
        return
    end
    local classes = saved(api):get(pid) or {}
    local worn = classes[class.id] or {}
    for _, place in ipairs(places) do
        if PLACES[place] then
            worn[place] = id
        end
    end
    classes[class.id] = worn
    saved(api):set(pid, classes)
    M.show(api, pid)
end

-- Gives a player the colour of the boss of a step. Returns its name, or nil when they had it.
function M.earn(api, pid, step)
    for name, boss in pairs(bosses) do
        local mine = earned(api):get(pid) or {}
        if boss.STEP == step and boss.DYE and not mine[name] then
            mine[name] = true
            earned(api):set(pid, mine)
            M.show(api, pid)
            return M.name_of(name)
        end
    end
end

-- `rules`: every boss's rules, by name.
function M.start(api, rules)
    bosses = {}
    for name, boss in pairs(rules) do
        bosses[name] = boss.settings
    end
    api.mailbox.on("dye", function(data, from)
        if type(data) == "table" then
            wear(api, from, data.places, data.color)
        end
    end)
end

function M.leave(api, pid)
    shared(api):remove(pid)
end

return M
