-- Enmity: each enemy keeps its own count of the damage each player did to it, and goes
-- for whoever has the most. It fades all the time, also while they hit. An enemy nobody
-- has hit chooses as it always did. Every game counts its own player's damage and turns
-- the enemies it moves (client/scripts/mech_enmity.lua). The totals and the choices are made
-- here, on the host only.
--
-- Enemies go by the number DD2gether gives them, the same in every game.

local settings = require("core_settings")
local common = require("core_common")
local trap = require("mech_trap")
local lookup = require("coop/sync/enemies/lookup")

local M = {}

local fight = 0     -- the number of the fight, so a late report can't count for the next
local active = false
local boss_id       -- the boss, as api.enemies knows it
local boss          -- its key, once it has one
local enmity = {}   -- by enemy key, then by player id
local forced        -- the player id the boss goes for whatever the enmity, or nil
local natural       -- whom it went for before that, by enmity alone
local targets = {}  -- the player id each enemy goes for, by enemy key

local function key_of(chara)
    local number = lookup.get_sid_for_chara(chara)
    return number and string.format("e%d", number) or nil
end

local function shared(api)
    return api.state.table("enmity")
end

local function publish(api)
    local copy = {}
    for key, pid in pairs(targets) do
        copy[key] = pid
    end
    shared(api):set("now", { fight = fight, boss = boss, targets = copy })
end

local function reset()
    boss_id, boss, forced, natural, enmity, targets = nil, nil, nil, nil, {}, {}
end

function M.init(api)
    active = false
    reset()
    shared(api):remove("now")
    api.mailbox.on("enmity", function(data, from)
        if not (active and type(data) == "table" and data.fight == fight and type(data.damage) == "table") then
            return
        end
        for key, amount in pairs(data.damage) do
            amount = tonumber(amount)
            if type(key) == "string" and amount and amount > 0 and amount < math.huge then
                enmity[key] = enmity[key] or {}
                enmity[key][from] = (enmity[key][from] or 0) + amount
            end
        end
    end)
end

function M.start(api, id)
    reset()
    fight, active, boss_id = fight + 1, true, id
    publish(api)
end

function M.stop(api)
    active = false
    reset()
    shared(api):remove("now")
end

-- Makes the boss go for this player until it is called with nil.
function M.force(pid)
    forced = pid
end

-- Less than a point is forgotten, and so is an enemy nobody has any with.
local function fade(dt)
    local left = (1 - settings.ENMITY.FADE) ^ dt
    for key, amounts in pairs(enmity) do
        for pid, amount in pairs(amounts) do
            amounts[pid] = amount * left >= 1 and amount * left or nil
        end
        if not next(amounts) then
            enmity[key] = nil
        end
    end
end

-- The players an enemy may go for. Who goes down starts again from nothing.
local function able_players(api)
    for _, player in ipairs(api.players.all()) do
        if player.downed or not player.alive then
            for _, amounts in pairs(enmity) do
                amounts[player.pid] = nil
            end
        end
    end
    local able = {}
    for _, player in ipairs(common.standing_players(api)) do
        able[player.pid] = player.pid ~= trap.held()
    end
    return able
end

-- Whoever has the most. Another player must pass the present one by a margin, or two
-- with about the same would make the enemy turn back and forth.
local function choose(amounts, present, able)
    local best, most
    for pid, amount in pairs(amounts) do
        if able[pid] then
            local weight = pid == present and amount * settings.ENMITY.MARGIN or amount
            if not most or weight > most then
                best, most = pid, weight
            end
        end
    end
    return best
end

function M.tick(api, dt)
    if not active then
        return
    end
    fade(dt)
    local able, chosen = able_players(api), {}
    for key, amounts in pairs(enmity) do
        -- whoever it was made to go for has no margin over the others
        chosen[key] = choose(amounts, key == boss and natural or targets[key], able)
    end
    if boss then
        natural = chosen[boss]
        chosen[boss] = forced and able[forced] and forced or natural
    end
    local changed = false
    for key, pid in pairs(chosen) do
        if targets[key] ~= pid then
            changed = true
            api.log.info(string.format("enmity: %s after %s (%.0f)", key == boss and "the boss" or key, pid,
                enmity[key] and enmity[key][pid] or 0))
        end
    end
    for key in pairs(targets) do
        changed = changed or not chosen[key]
    end
    targets = chosen
    if not boss then
        local _, chara = common.boss_position(boss_id)
        boss = chara and key_of(chara)
        changed = changed or boss ~= nil
    end
    if changed then
        publish(api)
    end
end

-- The one of these players an enemy goes for and how far they are: the one with the
-- most enmity, or the nearest while nobody has any. Nil without players.
function M.prey(chara, players, at)
    local target = active and targets[key_of(chara) or ""]
    for _, player in ipairs(players) do
        if player.pid == target then
            return common.nearest_player({ player }, at)
        end
    end
    return common.nearest_player(players, at)
end

return M
