-- Runs on every player's game. During the howl it shows this player whether a
-- stone covers them. The verdict is taken here, once, when the howl ends, and
-- whoever is exposed is hurt: this game knows its own player's position best.

local arrival = require("mech_arrival")
local cone = require("mech_cone")
local cover = require("mech_cover")
local debuff = require("mech_debuff")
local dresser = require("dev_dresser")    -- an experiment: a chest that opens a menu
local dye = require("dev_dye")
local enmity = require("mech_enmity")
local gimmick_browser = require("dev_gimmick_browser")    -- F11, lays out the objects F10 found
local gimmick_catalog = require("dev_gimmick_catalog")    -- F10, for finding objects to build with
local hate = require("dev_hate")    -- F3, for testing
local hurt = require("core_hurt")
local immune = require("dev_immune")    -- F7, for testing
local lava_floor = require("mech_lava_floor")
local level_sync = require("prog_level_sync")
local lives = require("prog_lives")
local monolith = require("mech_monolith")
local objects = require("mech_objects")
local party = require("prog_party")
local people = require("core_people")
local people_menu = require("dev_people_menu")    -- F2, for the people of the room
local residents = require("hub_people")
local peaceful = require("hub_peaceful")
local quiet_circles = require("hub_quiet_circles")
local record_body = require("dev_record_body")    -- F4, for testing
local ring = require("mech_ring")
local rock_fall = require("mech_rock_fall")
local room = require("hub_room")
local scene = require("scene_intro")
local seat = require("hub_seat")
local shield = require("mech_shield")
local shield_side = require("mech_shield_side")
local slow = require("mech_slow")
local speech = require("scene_speech")
local spots = require("dev_spots")    -- F8, for finding a place for the fight
local stone_size = require("mech_stone_size")
local tools = require("dev_tools")    -- whether the F keys of the dev_ files work
local throws = require("mech_throws")
local trapped = require("mech_trapped")
local trophies = require("hub_trophies")
require("prog_quiet_levels")
if tools.shown() then
    require("dev_reload")    -- F9, for testing
end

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
    local stones = howl.covers      -- the ones that stood when it began, as it breaks some
    if not stones then
        stones = {}
        for _, stone in api.gimmicks.each("howl_stone") do
            stones[#stones + 1] = stone.pos
        end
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
    if tools.shown() then
        spots.tick(api)
        gimmick_catalog.tick(api)
        gimmick_browser.tick(api)
        people_menu.tick(api)
        immune.tick(api)
        record_body.tick(api)
        hate.tick(api)
    end
    residents.tick(api)
    people.tick()
    dye.tick(api)
    dresser.tick(api)
    scene.tick(api, dt)
    speech.tick(api)
    level_sync.tick(api, dt)
    lives.tick(api, dt)
    enmity.tick(api)
    ring.tick(api, dt)
    arrival.tick(api)
    room.tick(api)
    party.tick(api)
    trophies.tick(api)
    shield.tick(api)
    monolith.tick(api)
    objects.tick(api)
    rock_fall.tick(api)
    throws.tick(api)
    shield_side.tick(api)
    slow.tick(api, dt)
    trapped.tick(api, dt)
    quiet_circles.tick(api)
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
            local push = away_from(howl, me.pos)
            if howl.share then
                hurt.share(api, howl.share, push)
            else
                hurt.amount(api, howl.damage, push)
            end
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
    party.stop(api)
    enmity.stop(api)
    shield.stop()
    debuff.stop(api)
    slow.stop(api)
    monolith.stop()
    rock_fall.stop()
    objects.stop()
    throws.stop()
    trapped.stop(api)
    quiet_circles.stop()
    seat.stop(api)
    peaceful.stop()
    dresser.stop(api)
    dye.stop(api)
    room.stop()
    trophies.stop()
    gimmick_browser.stop()
    people_menu.stop(api)
    residents.stop()
    people.stop()
    record_body.stop(api)
    hate.stop(api)
    api.ui.hide(WINDOW)
end

return M
