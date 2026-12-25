-- Counts the damage this game's own player takes in a fight, for the rank
-- (scripts/prog_rank.lua): in lives, a full health bar each.

local M = {}

local SEND_SECONDS = 1

local fight             -- the number of the fight being counted, or nil
local lives, sent, wait
local hp, full          -- the player's health at the last look
local was_down

local function send(api)
    if lives ~= sent then
        sent, wait = lives, SEND_SECONDS
        api.mailbox.send(api.authority.pid(), "lives", { fight = fight, lives = lives })
    end
end

local function look(api)
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    local hit = player and player:call("get_Valid") and player:call("get_Hit")
    if not hit then
        hp, full = nil, nil
        return
    end
    local now, now_full = hit:call("get_Hp"), hit:call("get_OriginalMaxHp")
    -- a change of gear moves the full health too: that is no damage
    if hp and full == now_full and now < hp and full > 0 then
        lives = lives + (hp - math.max(now, 0)) / full
    end
    hp, full = now, now_full
    local me = api.players.me()
    local down = me ~= nil and (me.downed or not me.alive)
    if down and not was_down then
        lives = lives + 1
    end
    was_down = down
end

function M.tick(api, dt)
    local now = api.state.table("rank"):get("now")
    if fight and not (now and now.fight == fight) then
        send(api)
        fight = nil
    end
    if not now then
        return
    end
    if not fight then
        fight, lives, sent, wait = now.fight, 0, 0, 0
        hp, full, was_down = nil, nil, false
    end
    look(api)
    wait = wait - dt
    if wait <= 0 then
        send(api)
    end
end

function M.stop()
    fight = nil
end

return M
