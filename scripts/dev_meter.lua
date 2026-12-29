-- For the balance: how fast the players take a boss's HP, in the log, and the TOUGHNESS
-- it would need for a fight of settings.FIGHT_MINUTES. Runs on the host only.

local settings = require("core_settings")
local common = require("core_common")

local M = {}

local NOTE_SECONDS = 60

local fight     -- { boss, seconds, damage, hp, note, skipped }, or nil outside a fight

local function note(api, when)
    if fight.seconds < 1 then
        return
    end
    local rate = fight.damage / fight.seconds
    api.log.info(string.format("meter: %s %s after %.0f s with %d player(s): %.0f damage, %.1f a second; %d minutes need TOUGHNESS %.2f",
        fight.boss.NAME, when, fight.seconds, api.players.count(), fight.damage, rate, settings.FIGHT_MINUTES,
        rate * settings.FIGHT_MINUTES * 60 / common.hp_scale(api.players.count())
            / common.boss_hp(fight.boss) * fight.boss.TOUGHNESS))
end

function M.start(boss)
    fight = { boss = boss, seconds = 0, damage = 0, note = NOTE_SECONDS, skipped = 0 }
end

-- F6 (dev_skip.lua) is about to take this much, which the players didn't.
function M.skip(damage)
    if fight then
        fight.skipped = fight.skipped + damage
    end
end

function M.tick(api, dt)
    if not fight then
        return
    end
    fight.seconds = fight.seconds + dt
    for id in api.enemies.each(common.BOSS_TAG) do
        local _, chara = common.boss_position(id)
        if chara then
            local hit = chara:call("get_Hit")
            local hp = hit:call("get_Hp")
            local lost = (fight.hp or hp) - hp
            if lost > 0 then
                local skipped = math.min(lost, fight.skipped)
                fight.skipped = fight.skipped - skipped
                fight.damage = fight.damage + lost - skipped
            end
            fight.hp = hp
        end
    end
    if fight.seconds >= fight.note then
        fight.note = fight.note + NOTE_SECONDS
        note(api, "going on")
    end
end

function M.stop(api, how)
    if fight then
        note(api, how)
    end
    fight = nil
end

return M
