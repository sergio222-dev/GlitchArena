-- Whom the boss goes for: the player the game itself has it hate most. That hate comes from
-- damage, nearness and taunts, and DD2gether adds to it what the guests do. The host's game is
-- the one that moves the boss, so its hate is read here, on the host only. Then the game that
-- moves the boss makes it go for that player (client/scripts/mech_enmity.lua), so its plain
-- attacks and its powers agree. Its helpers choose with the same hate, on their own.
--
-- F3 (client/scripts/dev_hate.lua) shows the numbers.

local settings = require("core_settings")
local common = require("core_common")
local trap = require("mech_trap")
local access = require("coop/sync/puppet_bodies/access")
local lookup = require("coop/sync/enemies/lookup")

local M = {}

local LOOK_SECONDS = 0.25   -- between two readings of the boss's hate

local active = false
local boss_id       -- the boss, as api.enemies knows it
local forced        -- the player id the boss goes for whatever the hate, or nil
local natural       -- whom it goes for by hate alone, or nil
local wait = 0      -- seconds until the next reading
local told          -- what the other games were told: { boss, target }, or nil
local failed        -- whether the log already has that the hate could not be read

local function shared(api)
    return api.state.table("enmity")
end

local function reset()
    boss_id, forced, natural, wait, told, failed = nil, nil, nil, 0, nil, false
end

-- ── the game's hate ─────────────────────────────────────────────────────────

local function body_of(player)
    if player.me then
        local characters = sdk.get_managed_singleton("app.CharacterManager")
        return characters and characters:call("get_ManualPlayer")
    end
    for _, other in ipairs(access.party_puppets()) do
        if other.cid == player.cid and other.pi == 0 then
            return other.chara
        end
    end
end

-- Nothing that can fail goes between the lock and the unlock: the game would wait for ever.
local function calculators_of(chara)
    local hate = chara:call("get_HateSystem")
    local lock = hate and hate:get_field("_HateCalculatorsReadWriteLock")
    local list = hate and hate:get_field("_HateCalculators")
    if not (lock and list) then
        return {}
    end
    local found = {}
    lock:call("readLock")
    local ok, why = pcall(function()
        for index = 0, list:call("get_Count") - 1 do
            found[#found + 1] = list:call("get_Item", index)
        end
    end)
    lock:call("readUnlock")
    if not ok then
        error(why, 0)
    end
    return found
end

local function read(chara, players)
    local owners, amounts = {}, {}
    for _, player in ipairs(players) do
        local body = body_of(player)
        if body and body:call("get_Valid") then
            owners[body:get_address()] = player.pid
        end
    end
    for _, calculator in ipairs(calculators_of(chara)) do
        local target = calculator:get_field("_Enable") and calculator:get_field("_TargetCharacter")
        local pid = target and owners[target:get_address()]
        if pid then
            amounts[pid] = calculator:call("get_TargetHateValue_Temp")
                + calculator:call("get_TargetHateValue_NotForget")
                + calculator:call("get_TargetHateValue_Distance")
        end
    end
    return amounts
end

-- How much an enemy hates each of these players, by their id. Empty when it can't be read.
local function hate_of(api, chara, players)
    local ok, amounts = pcall(read, chara, players)
    if ok then
        return amounts
    end
    if not failed then
        failed = true
        api.log.info("enmity: the hate could not be read, enemies go for the nearest: " .. tostring(amounts))
    end
    return {}
end

-- Whoever it hates most. Another player must pass the present one by a margin, or two with
-- about the same would make it turn back and forth. Nil when it hates none of them.
local function most_hated(amounts, present)
    local best, most
    for pid, amount in pairs(amounts) do
        local weight = pid == present and amount + settings.ENMITY.MARGIN or amount
        if amount > 0 and (not most or weight > most) then
            best, most = pid, weight
        end
    end
    return best
end

-- ── the boss's target ───────────────────────────────────────────────────────

function M.init(api)
    active = false
    reset()
    shared(api):remove("now")
end

function M.start(_, id)
    reset()
    active, boss_id = true, id
end

function M.stop(api)
    M.init(api)
end

-- Makes the boss go for this player until it is called with nil.
function M.force(pid)
    forced = pid
end

-- The players the boss may go for.
local function able_players(api)
    local able, known = {}, {}
    for _, player in ipairs(common.standing_players(api)) do
        if player.pid ~= trap.held() then
            able[#able + 1], known[player.pid] = player, true
        end
    end
    return able, known
end

-- The game counts no hate for a player while the boss holds them, so it keeps its target then.
local function choose(api, chara, able, known)
    local present = known[natural or ""] and natural or nil
    local _, doing = common.is_free(chara)
    if present and doing:find("Catch") then
        return
    end
    local amounts = hate_of(api, chara, able)
    local chosen = most_hated(amounts, present)
    if chosen and chosen ~= natural then
        api.log.info(string.format("enmity: the boss hates %s most (%.0f), before %s (%.0f)", chosen,
            amounts[chosen], tostring(natural), amounts[natural or ""] or 0))
    end
    natural = chosen
end

local function tell(api, chara, target)
    local number = lookup.get_sid_for_chara(chara)
    local boss = number and string.format("e%d", number)
    if boss and not (told and told.boss == boss and told.target == target) then
        told = { boss = boss, target = target }
        shared(api):set("now", { boss = boss, target = target })
    end
end

function M.tick(api, dt)
    if not active then
        return
    end
    local _, chara = common.boss_position(boss_id)
    if not chara then
        return
    end
    local able, known = able_players(api)
    wait = wait - dt
    if wait <= 0 or not known[natural or ""] then
        wait = LOOK_SECONDS
        choose(api, chara, able, known)
    end
    tell(api, chara, forced and known[forced] and forced or natural)
end

-- The one of these players an enemy goes for and how far they are: the one it hates most, or
-- the nearest when its hate says nothing. Nil without players.
function M.prey(api, chara, players, at)
    local _, boss = common.boss_position(active and boss_id or "")
    local is_boss = boss and boss:get_address() == chara:get_address()
    local target = natural
    if not is_boss then
        target = most_hated(hate_of(api, chara, players))
    end
    for _, player in ipairs(players) do
        if player.pid == target then
            return common.nearest_player({ player }, at)
        end
    end
    return common.nearest_player(players, at)
end

return M
