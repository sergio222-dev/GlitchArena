-- Runs on every player's game. During the howl it shows this player whether a
-- stone covers them. The verdict is taken here, once, when the howl ends, and
-- whoever is exposed is hurt: this game knows its own player's position best.

local cone = require("cone")
local cover = require("cover")
local debuff = require("debuff")
local enmity = require("enmity")
local hurt = require("hurt")
local immune = require("immune")    -- F7, for testing
local lava_floor = require("lava_floor")
local level_sync = require("level_sync")
local lives = require("lives")
local monolith = require("monolith")
local peaceful = require("peaceful")
local quiet_monolith = require("quiet_monolith")
local ring = require("ring")
local room = require("room")
local scene = require("scene")
local seat = require("seat")
local shield = require("shield")
local shield_side = require("shield_side")
local slow = require("slow")
local speech = require("speech")
local spots = require("spots")    -- F8, for finding a place for the fight
local stone_size = require("stone_size")
local trapped = require("trapped")
require("quiet_levels")
require("reload")    -- F9, for testing

local M = {}

local WINDOW = "cover"
local verdict   -- "COVERED" or "EXPOSED" once the howl ended

-- A coloured howl is only held back by a shield of its colour.
local function is_covered(api, howl)
    if howl.shield then
        return shield.protects(howl.shield)
    end
    local me = api.players.me()
    if not (me and me.pos) then
        return false
    end
    local stones = {}
    for _, stone in api.gimmicks.each("howl_stone") do
        stones[#stones + 1] = stone.pos
    end
    return cover.behind(howl, me.pos, stones, howl.radius)
end

-- The speed a player at `pos` flies off with: away from the howl, and up.
local function away_from(howl, pos)
    local dx, dz = pos.x - howl.x, pos.z - howl.z
    local length = math.max(math.sqrt(dx * dx + dz * dz), 0.01)
    return { x = dx / length * howl.launch, y = howl.lift, z = dz / length * howl.launch }
end

local function show(api, text, covered)
    api.ui.show(WINDOW, {
        anchor = "bottom", input = "none", frame = false,
        { kind = "text", text = text, color = covered and api.hud.GREEN or api.hud.RED },
    })
end

function M.on_tick(api, dt)
    spots.tick(api)
    immune.tick(api)
    scene.tick(api, dt)
    speech.tick(api)
    level_sync.tick(api, dt)
    lives.tick(api, dt)
    enmity.tick(api, dt)
    ring.tick(api, dt)
    room.tick(api)
    shield.tick(api)
    monolith.tick(api)
    quiet_monolith.tick(api)
    shield_side.tick(api)
    slow.tick(api, dt)
    trapped.tick(api, dt)
    seat.tick(api, dt)
    peaceful.tick(api)
    lava_floor.tick(api, dt)
    debuff.tick(api, dt)
    cone.tick(api)
    local stones = api.state.table("stones"):get("now")
    if stones then
        stone_size.apply(api, "howl_stone", stones.scale)
    end
    local howl = api.state.table("howl"):get("now")
    if not howl then
        verdict = nil
        api.ui.hide(WINDOW)
        return
    end
    if howl.step == "dash" then
        return
    end
    if howl.step == "charge" then
        verdict = nil
        local covered = is_covered(api, howl)
        show(api, covered and "Covered" or "Exposed", covered)
        return
    end
    if not verdict then
        verdict = is_covered(api, howl) and "COVERED" or "EXPOSED"
        api.log.info("howl verdict: " .. verdict)
        local me = api.players.me()
        if verdict == "EXPOSED" and me and me.alive and not me.downed then
            hurt.share(api, howl.damage, away_from(howl, me.pos))
        end
    end
    show(api, verdict == "COVERED" and "COVERED: you are safe" or "EXPOSED: the howl hit you",
        verdict == "COVERED")
end

function M.on_stop(api)
    verdict = nil
    scene.stop(api)
    speech.stop()
    level_sync.stop(api)
    lives.stop()
    enmity.stop(api)
    shield.stop()
    debuff.stop(api)
    slow.stop(api)
    monolith.stop()
    trapped.stop(api)
    seat.stop(api)
    peaceful.stop()
    room.stop()
    api.ui.hide(WINDOW)
end

return M
