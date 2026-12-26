-- The classes: each player chooses one when they arrive, and can change it in the
-- picker's window between fights. A class brings its weapon skills and the gear the
-- player last wore as that class. Changing takes away everything they don't wear. Runs on the host only.

local dyes = require("prog_dyes")
local gear = require("prog_gear")
local potions = require("prog_potions")
local settings = require("core_settings")
local skills = require("prog_skills")

local M = {}

local WINDOW = "classes"

-- F9 starts the mode again: what each player chose is kept here, so it doesn't ask twice.
local KEPT = "bossstrat/chosen_classes"
local chosen = package.loaded[KEPT] or {}    -- job by player id
package.loaded[KEPT] = chosen

local HEALS = 5         -- once a second: the new class's health takes a moment to reach the game
local healing = {}      -- { left, wait } of each player who just got their class, by player id

local asked = {}    -- the players who have the first window open, by player id

M.of = gear.class_of

local function try(api, class, what, ok, reason)
    if not ok then
        api.log.info(class.name .. ": no " .. what .. ": " .. tostring(reason))
    end
end

local function become(api, pid, class)
    local characters, job = api.characters, class.job
    local before = M.of(characters.get(pid).job)
    local changes = before ~= class
    if changes and before then
        gear.remember(api, pid, before)
        potions.remember(api, pid, before)
    end
    try(api, class, "unlock", characters.unlock_vocation(pid, job, true))
    local ok, reason = characters.set_vocation(pid, job)
    if not ok then
        try(api, class, "class", ok, reason)
        return
    end
    if changes then
        gear.wear_kept(api, pid, class)
        gear.tidy(api, pid)
        potions.restore(api, pid, class)
    else
        gear.wear_best(api, pid, class)
        potions.begin(api, pid, class)
    end
    skills.give(api, pid, class)
    dyes.show(api, pid)
    chosen[pid] = job
    healing[pid] = { left = HEALS, wait = 1 }
    api.log.info(pid .. " is now a " .. class.name)
end

local function row(api, pid, class)
    local character = api.characters.get(pid)
    local now = character.job == class.job
    local level = now and gear.level(character) or gear.kept_level(api, pid, class)
    local color = now and api.ui.GREEN or nil
    local info = {
        { text = class.name, big = true },
        class.weapon,
        "Level " .. level .. " with the gear it keeps",
        { text = now and "Your class now" or "Choose it to change to this class", color = color },
        "",
        class.about,
        "",
        { text = "Weapon skills", color = api.ui.YELLOW },
    }
    for _, name in ipairs(skills.names(api, pid, class)) do
        info[#info + 1] = name
    end
    return { id = tostring(class.job), label = class.name, detail = "level " .. level, color = color, info = info }
end

-- A warning and the list of classes, for a window with a size. Its picks have the element "class".
function M.list(api, pid)
    local options = {}
    for index, class in ipairs(settings.CLASSES) do
        options[index] = row(api, pid, class)
    end
    return { kind = "text", text = "Each class keeps the gear you wear and its potions. Items you are not wearing are taken away." },
        { kind = "list", id = "class", rows = "fill", options = options }
end

-- Takes a pick from the list and closes its window. Returns true when it was one.
function M.pick(api, pid, event, window)
    local class = event.element == "class" and M.of(tonumber(event.value))
    if not class then
        return false
    end
    api.ui.hide(pid, window)    -- first, so an error in the change can't leave it open
    become(api, pid, class)
    return true
end

-- Fills the health of those who just got their class.
function M.tick(api, dt)
    for pid, heal in pairs(healing) do
        heal.wait = heal.wait - dt
        if heal.wait <= 0 then
            heal.left, heal.wait = heal.left - 1, 1
            api.players.heal(pid)
            if heal.left <= 0 then
                healing[pid] = nil
            end
        end
    end
end

function M.start(api)
    asked, healing = {}, {}
    api.ui.on(WINDOW, function(pid, event)
        if asked[pid] and M.pick(api, pid, event, WINDOW) then
            asked[pid] = nil
        end
    end)
end

-- For a player whose character has just loaded.
function M.arrive(api, pid)
    local class = M.of(chosen[pid])
    if not class then
        asked[pid] = true
        api.ui.show(pid, WINDOW, { title = "Choose your class", size = settings.PICKER.size, M.list(api, pid) })
    else
        become(api, pid, class)     -- again, for skills and gear that changed since
    end
end

function M.leave(pid)
    asked[pid], chosen[pid], healing[pid] = nil, nil, nil
end

return M
