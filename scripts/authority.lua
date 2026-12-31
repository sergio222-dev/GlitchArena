-- The rounds: choose a boss -> start circle -> countdown -> scene, if it has one -> wait for
-- a player to come close -> fight -> result -> start circle. The rules of each fight are in the boss's own file (boss_wolf.lua,
-- boss_harpy.lua) and the numbers in core_settings.lua and boss_<boss>_settings.lua. Runs on
-- the host only. Each player's game checks its own cover and takes the damage of
-- the big attacks, in client/scripts/.
--
-- A boss's file returns: settings, start(api, id), tick(api, dt), stop(api),
-- kept_free() if some places are to be left without loose stones (mech_props.lua),
-- wait(id, dt) if it needs something while it waits for the fight (mech_approach.lua),
-- and what its moves' signals do: once (by signal, once in a fight) and
-- on_signal.

local place = require("core_place")
local settings = require("core_settings")
local common = require("core_common")
local approach = require("mech_approach")
local arena = require("mech_arena")
local chest = require("prog_chest")
local classes = require("prog_classes")
local dyes = require("prog_dyes")
local enmity = require("mech_enmity")
local gear = require("prog_gear")
local intro = require("scene_intro")
local lantern = require("prog_lantern")
local level_sync = require("prog_level_sync")
local meter = require("dev_meter")
local picker = require("hub_picker")
local potions = require("prog_potions")
local props = require("mech_props")
local rank = require("prog_rank")
local skills = require("prog_skills")
local speech = require("scene_speech")
local trophies = require("prog_trophies")
local skip = require("dev_skip")    -- F6, for testing
local circles_test = require("dev_circles_test")    -- F5, for testing
local tools = require("dev_tools")    -- whether those keys work
local rock_test = require("dev_rock_test")    -- Shift+F5, for the rock that falls from a pillar
local places = require("dev_places")    -- Shift+F8, for finding a place for a fight
local to_ring = require("dev_to_ring")    -- F11, with client/scripts/dev_gimmick_browser.lua
local room = require("hub_room")
local seats = require("hub_seats")

local M = {}

-- Enemies give no XP: a player's level is their gear's.
M.progression = { growth = gear.growth(), caps = gear.CAPS, kill_xp = { vanilla = false } }

local VICTORY = "victory"   -- the id of the window with the rank of a won fight
local RANK_WAIT = 1         -- seconds the players' last counts of the damage they took need to arrive
local PICKER = "picker"     -- the id of the window to choose a boss

local bosses = {}
for _, name in ipairs(settings.BOSSES) do
    bosses[name] = require("boss_" .. name)
end

-- phase: "circle", "countdown", "intro", "approach", "fight" or "result"
-- id: the boss's, before the fight
-- left: seconds left in "countdown" and "result"
-- victory: after a win, { name, since, shown }: the beaten boss, the seconds since it fell silent (less than 0
-- while it still talks) and whether the window with the rank was shown
-- boss: the chosen boss's rules
-- used: the signals in its "once" already used in this fight
-- tidy: whether F9 started this run, which clears the floor, what the host isn't
-- wearing and the gear kept for their other classes
-- prepared: the players whose character was checked, by player id
-- picking: the players who have the window open, by player id; false once they picked
local run = {}

-- A character's record takes a moment to load, and the trip to the arena too, so this runs
-- until they're here.
local function prepare_characters(api)
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        if not run.prepared[pid] and api.characters.ready(pid) and common.has_arrived(player) then
            run.prepared[pid] = true
            if run.tidy and player.me then
                gear.forget(api, pid)
                potions.forget(api, pid)
            end
            classes.arrive(api, pid)
            if run.tidy and player.me then
                gear.tidy(api, pid)     -- the potions too
                local class = classes.of(api.characters.get(pid).job)
                potions.forget(api, pid)
                if class then
                    potions.begin(api, pid, class)
                end
            end
        end
    end
end
-- ── choosing the boss and the class ───────────────────────────────────────────────────────

-- After a win it waits: the window with the rank has the same place.
local function show_invitation(api)
    if run.victory then
        return
    end
    common.status(api, run.boss.settings.NAME .. " is next. Get ready in the room, then everyone into its circle")
end

local function open_picker(api, pid)
    api.ui.show(pid, PICKER, picker.window(api, pid, bosses, run.boss))
end

-- The window opens once for whoever sits at the picker's bench, and closes when they pick a class,
-- choose Exit or stand up.
local function picker_tick(api)
    local sitting = {}
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        sitting[pid] = seats.at(pid, "picker")
        if sitting[pid] and run.picking[pid] == nil and api.characters.ready(pid) then
            run.picking[pid] = true
            open_picker(api, pid)
        end
    end
    for pid, open in pairs(run.picking) do
        if not sitting[pid] then
            run.picking[pid] = nil
            if open then
                api.ui.hide(pid, PICKER)
            end
        end
    end
end

local function close_picker(api)
    api.ui.hide("all", PICKER)
    run.picking = {}
end

local function on_pick(api, pid, event)
    if run.phase ~= "circle" then
        return
    end
    if event.element == "exit" or event.closed then
        run.picking[pid] = false
        api.ui.hide(pid, PICKER)
        return
    end
    local boss = event.element == "boss" and bosses[event.value]
    if boss then
        run.boss = boss
        show_invitation(api)
        api.log.info("next boss: " .. event.value)
        for other, open in pairs(run.picking) do    -- it stays open and shows the new choice, to all who look at it
            if open and api.characters.ready(other) then
                open_picker(api, other)
            end
        end
        return
    elseif not classes.pick(api, pid, event, PICKER) then
        return
    end
    run.picking[pid] = false
    api.ui.hide(pid, PICKER)
end

-- ── the rounds ──────────────────────────────────────────────────────────────

-- `body_stays` leaves the boss where it fell, to finish its death.
local function clear(api, body_stays)
    for _, boss in pairs(bosses) do
        boss.stop(api)
    end
    intro.stop(api)
    approach.stop()
    arena.stop(api)
    if not body_stays then
        common.despawn_all(api.enemies, common.BOSS_TAG)
    end
    common.despawn_all(api.enemies, common.MINION_TAG)
end

-- What is left of a won fight: the boss's body, its last words and the window with the rank.
local function end_victory(api)
    run.victory = nil
    speech.stop(api)
    api.ui.hide("all", VICTORY)
    common.despawn_all(api.enemies, common.BOSS_TAG)
end

-- After a win the boss's body stays, to finish its death.
local function wait_in_circle(api, won)
    run.phase = "circle"
    clear(api, won)
    level_sync.stop(api)
    api.players.revive("all")
    api.players.heal("all")
    common.show_circle(api, "start", settings.ROOM.START, true)
    skills.open(api)
    if not won then
        end_victory(api)
        show_invitation(api)
    end
end

local function stop_counting(api, how)
    meter.stop(api, how)
    rank.stop(api)
    enmity.stop(api)
end

local function show_defeat(api)
    stop_counting(api, "over")
    level_sync.stop(api)
    potions.console(api)
    clear(api)
    run.phase = "result"
    run.left = math.max(settings.RESULT_SECONDS, speech.finish(api, "wins"))
    common.status(api, "Defeated by " .. run.boss.settings.NAME)
end

-- The way to the room opens at once. The boss's last words and the rank go on meanwhile.
local function win(api)
    local step, name = run.boss.settings.STEP, run.boss.settings.NAME
    stop_counting(api, "won")
    trophies.win(api, run.boss.settings)
    run.victory = { name = name, since = -speech.finish(api, "defeated") }
    wait_in_circle(api, true)
    chest.place(api, gear.set_for(step).id, step, arena.chest_spot())
    common.status(api, name .. " is down! Open its chest, then take the circle to the room")
end

-- The window with the fight's rank, at the top; it goes by itself and takes no keys.
local function show_victory(api)
    local percent, reached, lives = rank.result()
    local color = percent >= 80 and api.ui.GREEN or percent > 50 and api.ui.YELLOW or api.ui.RED
    common.hide_status(api)     -- it has the same place
    api.ui.show("all", VICTORY, {
        title = "Congratulations!", anchor = "top", input = "none",
        { kind = "text", text = run.victory.name .. " is down" },
        { kind = "text", text = string.format("Rank %s: %d%%", reached.name, percent), color = color, big = true },
        { kind = "bar", value = percent / 100, color = color },
    })
    api.log.info(string.format("victory over %s: rank %s, %d%%, %.1f lives lost per player", run.victory.name,
        reached.name, percent, lives))
end

local function victory_tick(api, dt)
    local victory = run.victory
    if not victory then
        return
    end
    speech.tick(api, dt)
    victory.since = victory.since + dt
    if not victory.shown and victory.since >= RANK_WAIT then
        victory.shown = true
        show_victory(api)
    elseif victory.since >= RANK_WAIT + settings.CONGRATULATIONS_SECONDS then
        end_victory(api)
        show_invitation(api)
    end
end

local function begin_fight(api, id)
    run.phase = "fight"
    run.used = {}
    if level_sync.active() then
        api.players.heal("all")     -- the change of level leaves the health short
    end
    meter.start(run.boss.settings)
    props.set_damage(api, run.boss.settings)
    rank.start(api)
    enmity.start(api, id)
    common.status(api, run.boss.settings.NAME .. " is here!")
    run.boss.start(api, id)
    speech.start(api, id, run.boss.settings.SPEECH)
end

-- The round waits for everyone to be in the arena. Whoever takes too long is brought during the fight.
local function travel_tick(api, dt)
    run.left = run.left - dt
    local me = api.players.me()
    if room.bring_to_arena(api) or run.left <= 0 and me and place.has_landed(me, place.now) then
        run.phase = "countdown"
        run.left = settings.COUNTDOWN
    elseif run.left <= 0 then
        api.log.info("the host never got to the arena")
        wait_in_circle(api)
    end
end

local function wait_for_players(api)
    run.phase = "approach"
    approach.start(api, run.id, run.boss)
end

-- With an INTRO in its settings, the boss comes in with its scene. Then the fight waits for a
-- player to come close.
local function call_boss(api)
    local script = run.boss.settings.INTRO
    local enemy = run.boss.settings.ENEMY
    local base, reason = api.enemies.stats(enemy)
    local id
    if base then
        local spot, yaw = place.now.boss, nil
        if script then
            spot, yaw = intro.entrance(api, script)
        end
        id, reason = api.enemies.spawn(enemy, spot, {
            tag = common.BOSS_TAG,
            aggro = true,
            yaw = yaw,
            opening = script and script.walk or nil,
            on_authority = true,    -- its body stays on the host, which moves it for the howl
            stats = common.boss_stats(api, base, run.boss.settings),
        })
    end
    if not id then
        -- without this, an empty arena would count as a victory
        api.log.info("the boss did not spawn: " .. tostring(reason))
        show_defeat(api)
        common.status(api, "The boss did not appear (see the log)")
        return
    end
    run.id = id
    if script then
        run.phase = "intro"
        intro.start(api, id, script)
    else
        wait_for_players(api)
    end
end

function M.on_start(api)
    run = { prepared = {}, picking = {}, boss = bosses[settings.BOSSES[1]] }
    -- F9 leaves this mark; an ordinary start keeps everything
    run.tidy = package.loaded["bossstrat/tidy"]
    package.loaded["bossstrat/tidy"] = nil
    if run.tidy then
        api.loot.clear()
    end
    api.ui.on(PICKER, function(pid, event)
        on_pick(api, pid, event)
    end)
    classes.start(api)
    seats.start(api)
    skills.start(api)
    place.enter(api)
    room.start(api, run.tidy)
    meter.stop(api, "stopped")
    gear.start()
    trophies.start(bosses)
    dyes.start(api, bosses)
    chest.start(api)
    rank.init(api)
    enmity.init(api)
    props.start(api)
    places.start(api)
    intro.init(api)
    wait_in_circle(api)
end

function M.on_tick(api, dt)
    prepare_characters(api)
    lantern.tick(api, dt, run.prepared, run.phase == "circle")
    gear.tick(api, dt)
    classes.tick(api, dt)
    chest.tick(api)
    trophies.tick(api)
    if tools.shown() then
        circles_test.tick(api)
        rock_test.tick(api, dt, run.phase == "circle")
        to_ring.tick(api)
        places.tick(api, run.phase == "circle")
    end
    room.tick(api, dt, run.phase == "circle")
    seats.tick(api)
    if run.phase == "circle" then
        victory_tick(api, dt)
        picker_tick(api)
        skills.tick(api)
        local inside = #api.markers.inside("start")
        if inside > 0 and inside == api.players.count() then
            end_victory(api)
            common.hide_circle(api, "start")
            close_picker(api)
            skills.close(api)
            chest.clear(api)
            place.enter(api, run.boss.settings.ARENA)
            room.begin_trip()
            run.phase = "travel"
            run.left = settings.TRAVEL_SECONDS
            common.status(api, "On the way to " .. run.boss.settings.NAME .. "...")
            level_sync.start(api, run.boss.settings.STEP)   -- now, so the stats are there when the boss comes
        end
    elseif run.phase == "travel" then
        travel_tick(api, dt)
    elseif run.phase == "countdown" then
        run.left = run.left - dt
        if run.left <= 0 then
            call_boss(api)
        else
            common.status(api, run.boss.settings.NAME .. " arrives in " .. math.ceil(run.left))
        end
    elseif run.phase == "intro" then
        intro.tick(api, dt)
        if not intro.talking() then
            wait_for_players(api)
        end
    elseif run.phase == "approach" then
        if approach.tick(api, dt) then
            begin_fight(api, run.id)
        end
    elseif run.phase == "fight" then
        speech.tick(api, dt)
        if api.enemies.count(common.BOSS_TAG, "alive") == 0 then
            win(api)
        else
            if tools.shown() then
                skip.tick(api, run.boss.settings.PHASES)
            end
            enmity.tick(api, dt)
            run.boss.tick(api, dt)
            arena.tick(api, dt, run.boss.kept_free and run.boss.kept_free())
            meter.tick(api, dt)
        end
    elseif run.phase == "result" then
        run.left = run.left - dt
        speech.tick(api, dt)
        if run.left <= 0 then
            wait_in_circle(api)
        end
    end
end

-- The moves "summon" a signal at set frames. Nothing is summoned: it only tells
-- these rules what the body is doing.
function M.on_summon(api, summon)
    local signal, id = summon.name, summon.summoner.id
    local known = false
    for _, boss in pairs(bosses) do
        known = known or boss.once[signal] ~= nil or boss.on_signal[signal] ~= nil
    end
    if not known then
        return
    end
    summon.number = 0
    if run.phase ~= "fight" then
        return
    end
    local boss = run.boss
    if boss.on_signal[signal] then
        boss.on_signal[signal](api, id)
    elseif boss.once[signal] and not run.used[signal] then
        run.used[signal] = true
        boss.once[signal](api, id)
    end
end

function M.on_wipe(api)
    if run.phase == "fight" then
        show_defeat(api)
    elseif run.phase ~= "result" then
        api.players.revive("all")
    end
end

function M.on_player_join(api)
    common.resend_status(api)
end

function M.on_player_leave(api, player)
    run.prepared[player.pid] = nil
    run.picking[player.pid] = nil
    classes.leave(player.pid)
    lantern.leave(player.pid)
    skills.leave(player.pid)
    seats.leave(player.pid)
    room.leave(player.pid)
    gear.leave(api, player.pid)
    chest.leave(player.pid)
    trophies.leave(api, player.pid)
    dyes.leave(api, player.pid)
end

return M
