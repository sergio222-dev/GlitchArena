-- The chest a beaten boss leaves: each player opens it for the pieces of the boss's gear
-- set, the potions and the tomes that the fight's rank gives, for the class they play, and, the
-- first time, a prize to choose (prog_skills.lua). It stays until everyone has. Runs on the host only.

local settings = require("core_settings")
local common = require("core_common")
local classes = require("prog_classes")
local dyes = require("prog_dyes")
local gear = require("prog_gear")
local potions = require("prog_potions")
local rank = require("prog_rank")
local skills = require("prog_skills")

local M = {}

local CHEST = "chest"   -- the id of its circle and window, and the tag of the object

local set               -- the gear set inside, or nil without a chest
local boss_step         -- the STEP of the boss that left it
local waiting = {}      -- the players who haven't opened it, by player id
local near = {}         -- the players who have its window, by player id

local function remove(api)
    set, waiting, near = nil, {}, {}
    common.hide_circle(api, CHEST)
    api.ui.hide("all", CHEST)
    common.despawn_all(api.gimmicks, CHEST)
end

-- Gives a player their part of the set, the potions and the right to choose a prize. Returns
-- the potions they got (potions.reward), whether there is a prize and the name of the boss's colour if it is
-- new to them, or nil when they can't have it yet.
local function give(api, pid)
    local class = api.characters.ready(pid) and classes.of(api.characters.get(pid).job)
    if not class then
        return nil
    end
    waiting[pid] = nil
    local _, reached = rank.result()
    gear.award(api, pid, class, set.id, reached.without)
    local got = potions.reward(api, pid, reached.potions)
    skills.give_tomes(api, pid, reached.tomes)
    local dye = reached.dye and dyes.earn(api, pid, boss_step) or nil
    local prize = skills.earn(api, pid, class, boss_step)
    local counts = {}
    for index, potion in ipairs(got) do
        counts[index] = potion.name:lower() .. " +" .. potion.count
    end
    api.log.info(pid .. " got the " .. set.id .. " set of rank " .. reached.name .. ", " .. table.concat(counts, ", ")
        .. " and " .. (prize and "a prize" or "no prize"))
    return got, prize, dye
end

local function open(api, pid)
    if not (set and waiting[pid] and near[pid]) then
        return
    end
    local got, prize, dye = give(api, pid)
    if not got then
        return
    end
    local _, reached = rank.result()
    local window = {
        input = "none", frame = false,      -- fits between the trainer's two windows
        { kind = "text", text = "Rank " .. reached.name .. ": you got " .. (reached.hint and "part of " or "") .. "the "
            .. set.name .. " set!" },
    }
    for _, potion in ipairs(got) do
        window[#window + 1] = { kind = "text", text = potion.name .. ": +" .. potion.count }
    end
    for _, tome in ipairs(settings.TOMES) do
        if reached.tomes[tome.id] then
            window[#window + 1] = { kind = "text", color = api.ui.GREEN, text = tome.name .. ": +" .. reached.tomes[tome.id]
                .. ". Raises a weapon skill to level " .. tome.to .. " at the trainer." }
        end
    end
    if dye then
        window[#window + 1] = { kind = "text", color = api.ui.GREEN, text = "New colour: " .. dye .. ". Use it at the closet's chest." }
    end
    if reached.hint then
        window[#window + 1] = { kind = "text", text = reached.hint, color = api.ui.YELLOW }
    end
    if prize then
        window[#window + 1] = { kind = "text", text = "Choose a prize now, or later at the trainer.", color = api.ui.GREEN }
    end
    api.ui.show(pid, CHEST, window)
    if prize then
        skills.show(api, pid, CHEST)
    end
end

function M.start(api)
    remove(api)
    api.ui.on(CHEST, function(pid, event)
        if event.element == "open" then
            open(api, pid)
        end
    end)
end

function M.place(api, set_id, step, pos)
    remove(api)
    boss_step = step
    for _, known in ipairs(settings.SETS) do
        set = known.id == set_id and known or set
    end
    for _, player in ipairs(api.players.all()) do
        waiting[player.pid] = true
    end
    local id, reason = api.gimmicks.spawn(settings.CHEST.OBJECT, pos, { tag = CHEST })
    if not id then
        api.log.info("no chest object: " .. tostring(reason))    -- its circle still works
    end
    common.show_circle(api, CHEST, {
        pos = pos, radius = settings.CHEST.RADIUS, color = settings.CHEST.COLOR, label = set.name .. " chest",
    }, false)
end

function M.tick(api)
    if not set then
        return
    end
    local inside = {}
    for _, pid in ipairs(api.markers.inside(CHEST)) do
        inside[pid] = true
        if waiting[pid] and not near[pid] then
            near[pid] = true
            api.ui.show(pid, CHEST, {
                title = set.name .. " chest",
                { kind = "button", id = "open", label = "Open the chest" },
            })
        end
    end
    for pid in pairs(near) do
        if not inside[pid] then
            near[pid] = nil
            api.ui.hide(pid, CHEST)
            skills.hide(api, pid, CHEST)
        end
    end
    if not next(waiting) and not next(near) then
        remove(api)
    end
end

-- Before the next fight: whoever didn't open it gets what is inside anyway, and can choose
-- their prize at the trainer.
function M.clear(api)
    local late = {}
    for pid in pairs(waiting) do
        late[#late + 1] = pid
    end
    for _, pid in ipairs(late) do
        give(api, pid)
    end
    remove(api)
end

function M.leave(pid)
    waiting[pid], near[pid] = nil, nil
end

return M
