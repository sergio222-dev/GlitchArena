-- The gear: each boss has a set, a piece of it for every slot that counts, and what a
-- player wears makes their level, the game's own. Runs on the host only.
--
-- The pieces are files in items/, named <set>_<class>_<piece> (the cloak is the same
-- for every class: <set>_cloak).

local settings = require("core_settings")

local M = {}

local WINDOW = "gear_level"
local BONUS = "gear_level"      -- the tag of the class's starting stats
local CHECK_SECONDS = 0.5

-- piece -> equipment slot. The shield counts as part of the weapon.
local SLOTS = { weapon = 0, shield = 1, head = 2, body = 3, legs = 4, cloak = 5 }
local ORDER = { "weapon", "shield", "head", "body", "legs", "cloak" }

local applied = {}      -- the level and class each player was set to, by player id
local wait = 0
local cap               -- the most a piece counts for while the level sync is on, or nil

local function try(api, what, ok, reason)
    if not ok then
        api.log.info("gear: no " .. what .. ": " .. tostring(reason))
    end
end

local function class_of(job)
    for _, class in ipairs(settings.CLASSES) do
        if class.job == job then
            return class
        end
    end
    return nil
end
M.class_of = class_of

-- The item of a set for a class, or nil when it has none for that slot.
local function item_of(set, class, piece)
    if piece == "shield" and not class.shield then
        return nil
    elseif piece == "cloak" then
        return set.level > 0 and set.id .. "_cloak" or nil
    end
    return set.id .. "_" .. class.id .. "_" .. piece
end

-- The set an item is of, or nil for one of the game's own.
local function set_of(item)
    for _, set in ipairs(settings.SETS) do
        if type(item) == "string" and item:sub(1, #set.id + 1) == set.id .. "_" then
            return set
        end
    end
    return nil
end

local function level_of(item)
    local set = set_of(item)
    return set and set.level or 0
end

local function owns(character, item)
    for _, place in pairs(character.items) do
        if (place[item] or 0) > 0 then
            return true
        end
    end
    for _, worn in pairs(character.equipment) do
        if worn == item then
            return true
        end
    end
    return false
end

-- The set a boss of a step gives: its own, or the last one before it.
function M.set_for(step)
    local found = settings.SETS[1]
    for _, set in ipairs(settings.SETS) do
        if set.level <= step then
            found = set
        end
    end
    return found
end

-- The character's level for a gear level: the game has no level 0.
local function character_level(gear_level)
    return math.max(1, math.floor(gear_level + 0.001))
end

-- What the levels up to one give of a stat of STEP_STATS.
local function step_gain(amount, level)
    return level <= 1 and 0 or math.floor(amount * (settings.STEP_RATE ^ (level / 5) - 1) + 0.5)
end

-- The level rules' "caps": the game's own would stop these stats around level 40.
M.CAPS = { Hitpoint = 10000, Attack = 10000, MagicAttack = 10000, Defence = 10000, MagicDefence = 10000 }

-- The level a whole set makes, from the level of its pieces: five of them count.
function M.set_level(piece_level)
    return character_level(piece_level * 5)
end

-- The most each piece counts for from now on; nil for no limit (scripts/prog_level_sync.lua).
function M.cap(piece_level)
    cap = piece_level
end

-- The level rules' "growth": what each level up to the best set's gives.
function M.growth()
    local top = 0
    for _, set in ipairs(settings.SETS) do
        top = math.max(top, M.set_level(set.level))
    end
    local growth = {}
    for level = 2, top do
        growth[level] = {}
        for stat, amount in pairs(settings.LEVEL_STATS) do
            growth[level][stat] = amount
        end
        for stat, amount in pairs(settings.STEP_STATS) do
            growth[level][stat] = step_gain(amount, level) - step_gain(amount, level - 1)
        end
    end
    return growth
end

-- The level of what a character wears, each piece counting for `most` at most.
function M.level(character, most)
    local level = 0
    for piece, slot in pairs(SLOTS) do
        if piece ~= "shield" then
            level = level + math.min(level_of(character.equipment[slot]), most or math.huge)
        end
    end
    return character_level(level)
end

-- Puts on the best the player has for a class; the first set is everyone's.
function M.wear_best(api, pid, class)
    local character = api.characters.get(pid)
    for _, piece in ipairs(ORDER) do
        local best = 0      -- 0 leaves the slot empty
        for index, set in ipairs(settings.SETS) do
            local item = item_of(set, class, piece)
            if item and (index == 1 or owns(character, item)) then
                best = item
            end
        end
        try(api, piece .. " " .. best, api.characters.equip(pid, SLOTS[piece], best))
    end
end

-- ── each class's gear ───────────────────────────────────────────────────────
-- What a player wore as each class is kept between sessions, until F9: by player id,
-- { <class id> = { <piece> = item } }.

local function outfits(api)
    return api.data("outfits")
end

function M.remember(api, pid, class)
    local character = api.characters.get(pid)
    local outfit = {}
    for piece, slot in pairs(SLOTS) do
        outfit[piece] = character.equipment[slot]
    end
    local kept = outfits(api):get(pid) or {}
    kept[class.id] = outfit
    outfits(api):set(pid, kept)
end

function M.forget(api, pid)
    outfits(api):remove(pid)
end

-- The level a class was left with, 1 when it was never played.
function M.kept_level(api, pid, class)
    local outfit, level = (outfits(api):get(pid) or {})[class.id] or {}, 0
    for piece, item in pairs(outfit) do
        level = level + (piece ~= "shield" and level_of(item) or 0)
    end
    return character_level(level)
end

-- Puts on what the player last wore as a class, and the first set where that was nothing.
function M.wear_kept(api, pid, class)
    local outfit = (outfits(api):get(pid) or {})[class.id] or {}
    for _, piece in ipairs(ORDER) do
        local item = outfit[piece] or item_of(settings.SETS[1], class, piece) or 0
        try(api, piece .. " " .. item, api.characters.equip(pid, SLOTS[piece], item))
    end
end

-- Takes away the set pieces up to a level that the player isn't wearing.
local function drop_outgrown(api, pid, level)
    local character = api.characters.get(pid)
    local worn = {}
    for _, item in pairs(character.equipment) do
        worn[item] = true
    end
    for item, count in pairs(character.items.arisen) do
        local set = set_of(item)
        if set and set.level <= level and not worn[item] then
            try(api, "taking " .. item, api.characters.give_item(pid, item, -count))
        end
    end
end

-- Puts a set on a player, except the pieces in `without` and where they wear something
-- better, and takes away the pieces it replaces.
function M.award(api, pid, class, set_id, without)
    for _, set in ipairs(settings.SETS) do
        if set.id == set_id then
            local character = api.characters.get(pid)
            for _, piece in ipairs(ORDER) do
                local item, slot = item_of(set, class, piece), SLOTS[piece]
                if item and not without[piece] and level_of(character.equipment[slot]) < set.level then
                    try(api, item, api.characters.equip(pid, slot, item))
                end
            end
            drop_outgrown(api, pid, set.level)
        end
    end
end

-- Takes away every item the player isn't wearing, carried or in storage.
function M.tidy(api, pid)
    local character = api.characters.get(pid)
    local worn = {}
    for _, item in pairs(character.equipment) do
        worn[item] = (worn[item] or 0) + 1
    end
    local taken = 0
    for owner, items in pairs(character.items) do
        for item, count in pairs(items) do
            local extra = count - (owner == "arisen" and worn[item] or 0)
            if extra > 0 then
                try(api, "taking " .. item, api.characters.give_item(pid, item, -extra, owner))
                taken = taken + 1
            end
        end
    end
    api.log.info(pid .. ": took away " .. taken .. " kinds of item")
end

local function apply(api, pid, class, level, own)
    try(api, "old bonus", api.characters.remove_bonus_stats(pid, BONUS))
    try(api, "starting stats", api.characters.add_bonus_stats(pid, BONUS, class.start))
    -- from 1 again, so every level counts as gained in this class
    try(api, "level 1", api.characters.set_level(pid, 1))
    try(api, "level " .. level, api.characters.set_level(pid, level))
    api.ui.show(pid, WINDOW, {
        anchor = "left", input = "none", frame = false,
        { kind = "text", text = "Level " .. level .. (own ~= level and " (synced from " .. own .. ")" or "") },
    })
    api.log.info(pid .. " is a level " .. level .. " " .. class.name)
end

function M.start()
    applied, wait = {}, 0
end

-- Follows what the players wear, also when they change it in the menu.
function M.tick(api, dt)
    wait = wait - dt
    if wait > 0 then
        return
    end
    wait = CHECK_SECONDS
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        if api.characters.ready(pid) then
            local character = api.characters.get(pid)
            local class, level, own = class_of(character.job), M.level(character, cap), M.level(character)
            local wanted = class and class.id .. " " .. level .. " " .. own
            if class and applied[pid] ~= wanted then
                applied[pid] = wanted
                apply(api, pid, class, level, own)
            end
        end
    end
end

function M.leave(pid)
    applied[pid] = nil
end

return M
