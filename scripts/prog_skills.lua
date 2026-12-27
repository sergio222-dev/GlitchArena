-- The skill trainer: a seat in the room where players arrange, between fights, the
-- skills and augments of their class. It opens for whoever sits down, until they choose Exit. Two windows, as in the game: what they learned on the
-- left, what they have equipped on the right. Choosing something on the left moves to the
-- right, to say in which slot it goes.
--
-- A class knows all of its weapon skills (settings.CLASSES, "known"). Core skills and
-- augments are prizes: a class gets one of each kind from each boss, one per win, at the
-- boss's chest or later here: the first win lets it choose the kind, the second gives the other. Core skills stay with the class and are always on; an augment
-- can be worn by all of the player's classes. Runs on the host only.

local common = require("core_common")
local gear = require("prog_gear")
local npc = require("hub_npc")
local room = require("hub_room")
local seats = require("hub_seats")
local settings = require("core_settings")

local M = {}

local seat_waiting = false          -- for the room's floor
local seat_height                   -- of the floor under it, measured once

local TRAINER = "trainer"           -- the id of its left window, and the tag of its object
local RIGHT = "trainer_right"       -- the id of its right window
local SLOTS = 6                     -- of skills, the most DD2gether equips, and of augments, as in the game
local EMPTY = 0
local PRIZES_PER_BOSS = 2           -- a core skill and an augment
local LEVEL = 1                     -- of a skill nobody raised

-- The players who have the windows open, by player id:
-- place: what opened them, TRAINER or "chest"
-- tab: "skills", "augments", "cores", "prize" or "upgrade"
-- held: what they chose on the left and have yet to place, { kind, id }
local open = {}

-- The players at the seat who already had the windows opened, by player id, so that Exit keeps
-- them closed until they sit down again.
local shown = {}

-- ── what is saved ───────────────────────────────────────────────────────────
-- Each is { <class id> = value } by player id:
-- skills, worn_augments: the ids by slot, EMPTY for none
-- cores, augments: the ids chosen as prizes with that class
-- beaten: the STEP of the boss of every prize it got, so each is there twice at most
-- prizes: how many it has yet to choose
-- skill_levels: the level of each weapon skill that was raised, by its id as text
-- And by player id alone, for all of their classes:
-- tomes: how many of each tome they have not used yet, by its id

local function saved(api, name, pid, class)
    return (api.data(name):get(pid) or {})[class.id]
end

local function save(api, name, pid, class, value)
    local classes = api.data(name):get(pid) or {}
    classes[class.id] = value
    api.data(name):set(pid, classes)
end

local function index_of(list, wanted)
    for index, value in ipairs(list) do
        if value == wanted then
            return index
        end
    end
    return nil
end

-- The augments a player has won with any class.
local function won_augments(api, pid)
    local won = {}
    for _, class in ipairs(settings.CLASSES) do
        for _, augment in ipairs(saved(api, "augments", pid, class) or {}) do
            if not index_of(won, augment) then
                won[#won + 1] = augment
            end
        end
    end
    return won
end

-- How many prizes a list of `beaten` has from a step, or from how many steps it has any.
local function times(beaten, step)
    local count, seen = 0, {}
    for _, other in ipairs(beaten) do
        if step and other == step or not step and not seen[other] then
            count = count + 1
        end
        seen[other] = true
    end
    return count
end

-- The core skills and augments a class can choose now: { kind, id } each. It can have as many
-- of each kind as bosses it has beaten.
local function prizes_left(api, pid, class, beaten)
    local left, bosses = {}, times(beaten or saved(api, "beaten", pid, class) or {})
    local function add(kind, ids, has)
        if #(saved(api, kind, pid, class) or {}) < bosses then
            for _, id in ipairs(ids) do
                if not index_of(has, id) then
                    left[#left + 1] = { kind = kind, id = id }
                end
            end
        end
    end
    add("cores", class.cores, saved(api, "cores", pid, class) or {})
    add("augments", class.augments, won_augments(api, pid))
    return left
end

-- ── the levels of the weapon skills ─────────────────────────────────────────

local function level_of(api, pid, class, id)
    return (saved(api, "skill_levels", pid, class) or {})[tostring(id)] or LEVEL
end

local function levels_of(id)
    return settings.SKILL_LEVELS[id] or LEVEL
end

local function tomes_of(api, pid, tome)
    return (api.data("tomes"):get(pid) or {})[tome.id] or 0
end

local function add_tomes(api, pid, tome, count)
    local all = api.data("tomes"):get(pid) or {}
    all[tome.id] = (all[tome.id] or 0) + count
    api.data("tomes"):set(pid, all)
end

-- `counts`: how many of each tome, by its id.
function M.give_tomes(api, pid, counts)
    for _, tome in ipairs(settings.TOMES) do
        if counts[tome.id] then
            add_tomes(api, pid, tome, counts[tome.id])
        end
    end
end

-- The tome that takes a skill to a level.
local function tome_for(level)
    for _, tome in ipairs(settings.TOMES) do
        if tome.to == level then
            return tome
        end
    end
end

-- The skills of a class that the player can raise now, with the tomes they have.
local function raisable(api, pid, class)
    local list = {}
    for _, id in ipairs(class.known or class.skills) do
        local level = level_of(api, pid, class, id)
        if level < levels_of(id) and tomes_of(api, pid, tome_for(level + 1)) > 0 then
            list[#list + 1] = id
        end
    end
    return list
end

local function can_upgrade(api, pid, class)
    return #raisable(api, pid, class) > 0
end

-- ── what is equipped ────────────────────────────────────────────────────────
-- Skills and augments work alike: `kind` is "skills" or "augments".

local SAVED_AS = { skills = "skills", augments = "worn_augments" }

local function learned(api, pid, class, kind)
    return kind == "skills" and (class.known or class.skills) or won_augments(api, pid)
end

-- The ids in the slots of a class: the player's choice, or what the class starts with.
-- What they no longer know leaves its slot empty.
local function equipped(api, pid, class, kind)
    local start = kind == "skills" and class.skills or saved(api, "augments", pid, class) or {}
    local chosen, known = saved(api, SAVED_AS[kind], pid, class) or start, learned(api, pid, class, kind)
    local slots = {}
    for slot = 1, SLOTS do
        slots[slot] = index_of(known, chosen[slot]) and chosen[slot] or EMPTY
    end
    return slots
end

local function equip(api, pid, class, kind, slots)
    local put = kind == "skills" and api.characters.equip_skill or api.characters.equip_augment
    for slot, id in ipairs(slots) do
        local ok, reason = put(pid, class.job, slot - 1, id)
        if not ok then
            api.log.info(class.name .. ": " .. kind .. " " .. id .. " not equipped: " .. tostring(reason))
        end
    end
end

-- Puts something in a slot, or takes it off when `slot` is nil. What was in the slot goes
-- where the other came from.
local function place(api, pid, class, kind, id, slot)
    local slots = equipped(api, pid, class, kind)
    local from = index_of(slots, id)
    if from then
        slots[from] = slot and slots[slot] or EMPTY
    end
    if slot then
        slots[slot] = id
    end
    save(api, SAVED_AS[kind], pid, class, slots)
    equip(api, pid, class, kind, slots)
end

local function class_of(api, pid)
    return api.characters.ready(pid) and gear.class_of(api.characters.get(pid).job) or nil
end

-- For a player who just got a class or a prize: teaches what the class knows, and only its
-- own core skills, and equips their choice.
function M.give(api, pid, class)
    local function check(what, id, ok, reason)
        if not ok then
            api.log.info(class.name .. ": " .. what .. " " .. id .. " not set: " .. tostring(reason))
        end
    end
    for _, skill in ipairs(learned(api, pid, class, "skills")) do
        check("skill", skill, api.characters.learn_skill(pid, skill, level_of(api, pid, class, skill)))
    end
    for _, augment in ipairs(won_augments(api, pid)) do
        check("augment", augment, api.characters.learn_augment(pid, augment, true))
    end
    local mine = saved(api, "cores", pid, class) or {}
    for _, other in ipairs(settings.CLASSES) do
        for _, core in ipairs(other.cores) do       -- some classes share one
            check("core skill", core, api.characters.learn_core(pid, core, index_of(mine, core) ~= nil))
        end
    end
    for kind in pairs(SAVED_AS) do
        equip(api, pid, class, kind, equipped(api, pid, class, kind))
    end
end

-- ── prizes ──────────────────────────────────────────────────────────────────

-- For a player whose class beat the boss of a step. Returns whether that gives a prize:
-- the first two times, while the class has something left to choose.
function M.earn(api, pid, class, step)
    local beaten, pending = { table.unpack(saved(api, "beaten", pid, class) or {}) }, saved(api, "prizes", pid, class) or 0
    if times(beaten, step) >= PRIZES_PER_BOSS then
        return false
    end
    beaten[#beaten + 1] = step
    if #prizes_left(api, pid, class, beaten) <= pending then
        return false
    end
    save(api, "beaten", pid, class, beaten)
    save(api, "prizes", pid, class, pending + 1)
    return true
end

local function has_prize(api, pid, class)
    return (saved(api, "prizes", pid, class) or 0) > 0 and #prizes_left(api, pid, class) > 0
end

local function take_prize(api, pid, class, prize)
    local mine = saved(api, prize.kind, pid, class) or {}
    local free = prize.kind == "augments" and index_of(equipped(api, pid, class, "augments"), EMPTY)
    mine[#mine + 1] = prize.id
    save(api, prize.kind, pid, class, mine)
    save(api, "prizes", pid, class, saved(api, "prizes", pid, class) - 1)
    M.give(api, pid, class)
    if free then
        place(api, pid, class, "augments", prize.id, free)
    end
    api.log.info(pid .. " chose " .. prize.kind .. " " .. prize.id .. " for the " .. class.name)
end

-- Spends a tome on a skill.
local function upgrade(api, pid, class, id)
    if not index_of(raisable(api, pid, class), id) then
        return
    end
    local level = level_of(api, pid, class, id) + 1
    local ok, reason = api.characters.learn_skill(pid, id, level)
    if not ok then
        api.log.info(class.name .. ": skill " .. id .. " not raised: " .. tostring(reason))
        return
    end
    local levels = saved(api, "skill_levels", pid, class) or {}
    levels[tostring(id)] = level
    save(api, "skill_levels", pid, class, levels)
    add_tomes(api, pid, tome_for(level), -1)
    api.log.info(pid .. " raised skill " .. id .. " to level " .. level .. " for the " .. class.name)
end

-- ── the windows ─────────────────────────────────────────────────────────────

local KIND_NAMES = { skills = "Weapon skill", augments = "Augment", cores = "Core skill" }

-- A name or description in each player's language. A weapon skill has its own for each level.
local function text_of(api, kind, id, detail, level)
    if id == EMPTY then
        return detail and "" or "Empty"
    end
    local ref = ({ augments = "augment", cores = "core" })[kind] or type(id) == "string" and "custom_skill" or "skill"
    return api.ui.game_text(detail and ref .. "_detail" or ref, id, kind == "skills" and (level or LEVEL) or nil)
end

-- The names of the weapon skills a class has equipped, for a window.
function M.names(api, pid, class)
    local names = {}
    for _, id in ipairs(equipped(api, pid, class, "skills")) do
        if id ~= EMPTY then
            names[#names + 1] = text_of(api, "skills", id, false, level_of(api, pid, class, id))
        end
    end
    return names
end

-- A row of a list with its detail panel. The description goes last: the panel cuts what
-- does not fit.
local function row(api, row_id, kind, id, detail, state, color, level)
    local name = text_of(api, kind, id, false, level)
    return {
        id = row_id, label = name, detail = detail, color = color,
        info = { { text = name, big = true }, KIND_NAMES[kind] .. (level and id ~= EMPTY and ", level " .. level or ""), { text = state, color = color }, "",
            text_of(api, kind, id, true, level) },
    }
end

local function shown_level(api, pid, class, kind, id)
    return kind == "skills" and level_of(api, pid, class, id) or nil
end

local function learned_rows(api, pid, class, kind)
    local rows, slots = {}, equipped(api, pid, class, kind)
    for _, id in ipairs(learned(api, pid, class, kind)) do
        local slot = index_of(slots, id)
        rows[#rows + 1] = row(api, tostring(id), kind, id, slot and "slot " .. slot or nil,
            slot and "Equipped in slot " .. slot or "Not equipped", slot and api.ui.GREEN or nil,
            shown_level(api, pid, class, kind, id))
    end
    return rows
end

local function core_rows(api, pid, class)
    local rows, mine = {}, saved(api, "cores", pid, class) or {}
    for _, core in ipairs(class.cores) do
        local has = index_of(mine, core) ~= nil
        local item = row(api, tostring(core), "cores", core, has and "always on" or "not learned",
            has and "Always on, takes no slot" or "Not learned: choose it as a prize for beating a boss",
            has and api.ui.GREEN or nil)
        item.muted = not has
        rows[#rows + 1] = item
    end
    return rows
end

local function prize_rows(api, pid, class)
    local rows = {}
    for index, prize in ipairs(prizes_left(api, pid, class)) do
        rows[index] = row(api, tostring(index), prize.kind, prize.id, KIND_NAMES[prize.kind],
            prize.kind == "cores" and "Only for the " .. class.name .. ", always on" or "For all of your classes, takes a slot")
    end
    return rows
end

-- Each with the name and description of its next level.
local function upgrade_rows(api, pid, class)
    local rows = {}
    for index, id in ipairs(raisable(api, pid, class)) do
        local level = level_of(api, pid, class, id)
        local name = text_of(api, "skills", id, false, level + 1)
        rows[index] = {
            id = tostring(id), label = text_of(api, "skills", id, false, level), detail = "level " .. level .. " of " .. levels_of(id),
            info = { { text = name, big = true }, "Level " .. level + 1 .. " of " .. levels_of(id) .. ", takes 1 " .. tome_for(level + 1).name, "",
                text_of(api, "skills", id, true, level + 1) },
        }
    end
    return rows
end

-- One window has the keys at a time: the left one, or the right one while something is held.
-- At the seat they don't reach the character, who would stand up.
local function window(state, title, anchor, active)
    local input = state.place == TRAINER and "hold" or "walk"
    return { title = title, anchor = anchor, input = active and input or "none", size = settings.TRAINER.size,
        closable = active }     -- going back does what Exit and Cancel do
end

local function show_left(api, pid, class, state)
    local tabs = {
        { id = "skills", label = "Skills" },
        { id = "augments", label = "Augments" },
        { id = "cores", label = "Core skills" },
    }
    if has_prize(api, pid, class) then
        table.insert(tabs, 1, { id = "prize", label = "Choose a prize", color = api.ui.GREEN })
    end
    if can_upgrade(api, pid, class) then
        tabs[#tabs + 1] = { id = "upgrade", label = "Upgrade", color = api.ui.GREEN }
    end
    local rows, hint
    if state.tab == "upgrade" then
        local owned = {}
        for index, tome in ipairs(settings.TOMES) do
            owned[index] = tome.name .. "s (to level " .. tome.to .. "): " .. tomes_of(api, pid, tome)
        end
        rows, hint = upgrade_rows(api, pid, class), table.concat(owned, ", ")
    elseif state.tab == "prize" then
        rows, hint = prize_rows(api, pid, class), "Prizes to choose: " .. saved(api, "prizes", pid, class)
    elseif state.tab == "cores" then
        rows, hint = core_rows(api, pid, class), "Core skills are always on. There is nothing to equip."
    else
        rows, hint = learned_rows(api, pid, class, state.tab), "Choose one, then its slot."
    end
    local left = window(state, settings.TRAINER.label, "left", not state.held)
    left[#left + 1] = { kind = "tabs", id = "tab", value = state.tab, tabs = tabs }
    left[#left + 1] = { kind = "text", text = #rows > 0 and hint or "No augments yet. Each boss you beat lets you choose a prize." }
    if #rows > 0 then
        left[#left + 1] = { kind = "list", id = state.tab, rows = "fill", options = rows }
    end
    left[#left + 1] = { kind = "button", id = "exit", label = "Exit" }
    api.ui.show(pid, TRAINER, left)
end

local function show_right(api, pid, class, state)
    local held = state.held
    if state.tab == "cores" or (state.tab == "prize" or state.tab == "upgrade") and not held then
        api.ui.hide(pid, RIGHT)
        return
    end
    if state.tab == "upgrade" then
        local level = level_of(api, pid, class, held.id)
        local right = window(state, "Raise this skill?", "right", true)
        right[1] = { kind = "text", text = text_of(api, "skills", held.id, false, level) }
        right[2] = { kind = "text", text = "Becomes, at level " .. level + 1 .. ":" }
        right[3] = { kind = "text", text = text_of(api, "skills", held.id, false, level + 1), big = true, color = api.ui.GREEN }
        right[4] = { kind = "text", text = "It takes 1 " .. tome_for(level + 1).name .. " and cannot be undone." }
        right[5] = { kind = "row", { kind = "button", id = "take", label = "Raise it" },
            { kind = "button", id = "cancel", label = "Cancel" } }
        api.ui.show(pid, RIGHT, right)
        return
    end
    if state.tab == "prize" then
        local right = window(state, "Take this prize?", "right", true)
        right[1] = { kind = "text", text = text_of(api, held.kind, held.id), big = true, color = api.ui.GREEN }
        right[2] = { kind = "text", text = "It cannot be changed later." }
        right[3] = { kind = "row", { kind = "button", id = "take", label = "Take it" },
            { kind = "button", id = "cancel", label = "Cancel" } }
        api.ui.show(pid, RIGHT, right)
        return
    end
    local right = window(state, held and "Place it in a slot" or "Equipped", "right", held ~= nil)
    right[1] = { kind = "text", text = held and text_of(api, held.kind, held.id, false, shown_level(api, pid, class, held.kind, held.id)) or KIND_NAMES[state.tab] .. "s",
        color = held and api.ui.GREEN or nil }
    local rows, slots = {}, equipped(api, pid, class, state.tab)
    for slot, id in ipairs(slots) do
        rows[slot] = row(api, "slot_" .. slot, state.tab, id, "slot " .. slot, "Slot " .. slot,
            held and held.id == id and api.ui.GREEN or nil, shown_level(api, pid, class, state.tab, id))
    end
    if held then
        if index_of(slots, held.id) then
            rows[#rows + 1] = { id = "off", label = "Take it off" }
        end
        rows[#rows + 1] = { id = "cancel", label = "Cancel" }
    end
    right[2] = { kind = "list", id = "slots", rows = "fill", options = rows }
    api.ui.show(pid, RIGHT, right)
end

local function show(api, pid)
    local class, state = class_of(api, pid), open[pid]
    if state.tab == "prize" and not has_prize(api, pid, class) then
        state.tab = "skills"
    elseif state.tab == "upgrade" and not can_upgrade(api, pid, class) then
        state.tab = "skills"
    end
    show_left(api, pid, class, state)
    show_right(api, pid, class, state)
end

-- Opens the windows for a player, on their prizes when they have one to choose.
function M.show(api, pid, from)
    local class = class_of(api, pid)
    if not class then
        return
    end
    open[pid] = { place = from, tab = has_prize(api, pid, class) and "prize" or "skills" }
    show(api, pid)
end

-- Closes them, if that same place opened them.
function M.hide(api, pid, from)
    if open[pid] and open[pid].place == from then
        open[pid] = nil
        api.ui.hide(pid, TRAINER)
        api.ui.hide(pid, RIGHT)
    end
end

-- ── what players choose ─────────────────────────────────────────────────────

local TABS = { skills = true, augments = true, cores = true, prize = true, upgrade = true }

local function on_left(api, pid, event)
    local class, state = class_of(api, pid), open[pid]
    if not (class and state) or state.held then
        return
    end
    if event.element == "exit" or event.closed then
        M.hide(api, pid, state.place)
        return
    end
    if event.element == "tab" then
        state.tab = TABS[event.value] and event.value or state.tab
    elseif event.element ~= state.tab then
        return
    elseif state.tab == "prize" then
        state.held = has_prize(api, pid, class) and prizes_left(api, pid, class)[tonumber(event.value)] or nil
    elseif state.tab == "upgrade" then
        for _, id in ipairs(raisable(api, pid, class)) do
            if tostring(id) == event.value then
                state.held = { kind = "skills", id = id }
            end
        end
    elseif state.tab ~= "cores" then
        for _, id in ipairs(learned(api, pid, class, state.tab)) do
            if tostring(id) == event.value then
                state.held = { kind = state.tab, id = id }
            end
        end
    end
    show(api, pid)
end

local function on_right(api, pid, event)
    local class, state = class_of(api, pid), open[pid]
    local held = state and state.held
    if not (class and held) then
        return
    end
    if state.tab == "prize" then
        if event.element == "take" and has_prize(api, pid, class) then
            take_prize(api, pid, class, held)
            state.tab = has_prize(api, pid, class) and "prize" or held.kind
        end
    elseif state.tab == "upgrade" then
        if event.element == "take" then
            upgrade(api, pid, class, held.id)
        end
    elseif event.element == "slots" and event.value ~= "cancel" then
        local slot = tonumber(tostring(event.value):match("^slot_([1-" .. SLOTS .. "])$"))
        if slot or event.value == "off" then
            place(api, pid, class, held.kind, held.id, slot)
        end
    end
    state.held = nil
    show(api, pid)
end

function M.start(api)
    M.close(api)
    shown = {}
    api.ui.on(TRAINER, function(pid, event)
        on_left(api, pid, event)
    end)
    api.ui.on(RIGHT, function(pid, event)
        on_right(api, pid, event)
    end)
end

-- The seat goes on the room's floor, once it is there.
local function place_seat(api)
    seat_waiting = false
    local at = settings.TRAINER.pos
    seat_height = seat_height or room.floor_height(api, at)
    local id, reason = api.gimmicks.spawn(settings.TRAINER.OBJECT, { x = at.x, y = seat_height, z = at.z }, { tag = TRAINER })
    if not id then
        api.log.info("no trainer object: " .. tostring(reason))     -- so there is no seat
    end
end

-- Between fights. client/scripts/hub_seat.lua draws its sign from this state.
function M.open(api)
    common.despawn_all(api.gimmicks, TRAINER)
    seat_waiting = true
    local pos, from, to = settings.ROOM.pos, settings.ROOM.FROM, settings.ROOM.TO
    api.state.table("trainer"):set("now", {
        signs = {
            { pos = settings.TRAINER.pos, label = settings.TRAINER.label },
            { pos = settings.PICKER.pos, label = settings.PICKER.label },
        },
        -- where the room's walls are: whoever is inside sees its signs, and the others those of the arena
        room = { from = { x = pos.x + from.x, z = pos.z + from.z }, to = { x = pos.x + to.x, z = pos.z + to.z } },
    })
    npc.open(api)
end

function M.close(api)
    open = {}
    seat_waiting = false
    api.state.table("trainer"):remove("now")
    api.ui.hide("all", TRAINER)
    api.ui.hide("all", RIGHT)
    common.despawn_all(api.gimmicks, TRAINER)
    npc.close(api)
end

-- The windows open once for whoever sits down, and close if they stand up.
function M.tick(api)
    if seat_waiting and room.ready() then
        place_seat(api)
    end
    npc.tick(api)
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        if not seats.at(pid, "trainer") then
            shown[pid] = nil
        elseif not shown[pid] and class_of(api, pid) then
            shown[pid] = true
            M.show(api, pid, TRAINER)
        end
    end
    for pid in pairs(open) do
        if not shown[pid] then
            M.hide(api, pid, TRAINER)
        end
    end
end

function M.leave(pid)
    open[pid], shown[pid] = nil, nil
end

return M
