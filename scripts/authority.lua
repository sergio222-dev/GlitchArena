-- The rounds: choose a boss -> start circle -> countdown -> fight -> result ->
-- start circle. The rules of each fight are in the boss's own file (wolf.lua,
-- harpy.lua) and the numbers in settings.lua and <boss>_settings.lua. Runs on
-- the host only. Each player's game checks its own cover and takes the damage of
-- the big attacks, in client/scripts/.
--
-- A boss's file returns: settings, start(api, id), tick(api, dt), stop(api),
-- and what its moves' signals do: once (by signal, once in a fight) and
-- on_signal.

local settings = require("settings")
local common = require("common")
local arena = require("arena")
local chest = require("chest")
local classes = require("classes")
local enmity = require("enmity")
local gear = require("gear")
local intro = require("intro")
local level_sync = require("level_sync")
local meter = require("meter")
local potions = require("potions")
local rank = require("rank")
local skills = require("skills")
local speech = require("speech")
local skip = require("skip")    -- F6, for testing
local circles_test = require("circles_test")    -- F5, for testing
local room = require("room")
local seats = require("seats")

local M = {}

-- Enemies give no XP: a player's level is their gear's.
M.progression = { growth = gear.growth(), caps = gear.CAPS, kill_xp = { vanilla = false } }

local VICTORY = "victory"   -- the id of the window with the rank of a won fight
local RANK_WAIT = 1         -- seconds the players' last counts of the damage they took need to arrive
local PICKER = "picker"     -- the id of the window to choose a boss

local bosses = {}
for _, name in ipairs(settings.BOSSES) do
    bosses[name] = require(name)
end

-- phase: "circle", "countdown", "intro", "fight" or "result"
-- id: the boss's, during its intro
-- left: seconds left in "countdown" and "result"
-- since: seconds since the boss was silent after a win, less than 0 while it still talks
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
                gear.tidy(api, pid)
            end
        end
    end
end
-- ── choosing the boss and the class ───────────────────────────────────────────────────────

local function show_invitation(api)
    common.status(api, run.boss.settings.NAME .. " is next. Get ready in the room, then everyone into its circle")
end

local function open_picker(api, pid)
    local options = {}
    for _, name in ipairs(settings.BOSSES) do
        local boss = bosses[name]
        options[#options + 1] = {
            id = name, label = boss.settings.NAME, detail = boss == run.boss and "chosen" or nil,
        }
    end
    api.ui.show(pid, PICKER, {
        title = settings.PICKER.label,
        input = "hold",
        { kind = "tabs", id = "choice", value = "boss", tabs = {
            { id = "boss", label = "Boss", content = { { kind = "list", id = "boss", options = options } } },
            { id = "class", label = "Class", content = { classes.list(api, pid) } },
        } },
        { kind = "button", id = "exit", label = "Exit" },
    })
end

-- The window opens once for whoever sits at the picker's bench, and closes when they pick,
-- choose Exit or stand up.
local function picker_tick(api)
    local sitting = {}
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        sitting[pid] = seats.at(api, pid, settings.PICKER.pos)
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
    arena.stop(api)
    if not body_stays then
        common.despawn_all(api.enemies, common.BOSS_TAG)
    end
    common.despawn_all(api.enemies, common.MINION_TAG)
end

local function wait_in_circle(api)
    run.phase = "circle"
    clear(api)
    speech.stop(api)
    level_sync.stop(api)
    api.players.revive("all")
    api.players.heal("all")
    api.markers.show("start", settings.ROOM.START)
    skills.open(api)
    show_invitation(api)
end

local function show_result(api, text, won)
    meter.stop(api, won and "won" or "over")
    rank.stop(api)
    enmity.stop(api)
    level_sync.stop(api)
    run.won, run.congratulated = won, nil
    clear(api, won)
    run.phase = "result"
    local talk = speech.finish(api, won and "defeated" or "wins")
    run.since = -talk
    run.left = won and settings.VICTORY_SECONDS + talk or math.max(settings.RESULT_SECONDS, talk)
    common.status(api, text)
end

-- The window with the fight's rank, at the top; it goes by itself and takes no keys.
local function show_victory(api)
    local percent, reached, lives = rank.result()
    local color = percent >= 80 and api.ui.GREEN or percent > 50 and api.ui.YELLOW or api.ui.RED
    common.hide_status(api)     -- it has the same place
    api.ui.show("all", VICTORY, {
        title = "Congratulations!", anchor = "top", input = "none",
        { kind = "text", text = run.boss.settings.NAME .. " is down" },
        { kind = "text", text = string.format("Rank %s: %d%%", reached.name, percent), color = color, big = true },
        { kind = "bar", value = percent / 100, color = color },
    })
    api.log.info(string.format("victory over %s: rank %s, %d%%, %.1f lives lost per player", run.boss.settings.NAME,
        reached.name, percent, lives))
end

local function hide_victory(api)
    api.ui.hide("all", VICTORY)
    common.status(api, "Open the chest of " .. run.boss.settings.NAME)
end

local function begin_fight(api, id)
    run.phase = "fight"
    run.used = {}
    if level_sync.active() then
        api.players.heal("all")     -- the change of level leaves the health short
    end
    meter.start(run.boss.settings)
    rank.start(api)
    enmity.start(api, id)
    potions.top_up(api)
    common.status(api, run.boss.settings.NAME .. " is here!")
    run.boss.start(api, id)
    speech.start(api, id, run.boss.settings.SPEECH)
end

-- With an INTRO in its settings, the boss comes in with its scene and the fight waits for it.
local function call_boss(api)
    local script = run.boss.settings.INTRO
    local enemy = run.boss.settings.ENEMY
    local base, reason = api.enemies.stats(enemy)
    local id
    if base then
        -- the body parts keep their share of the boss's HP
        local scale = common.hp_scale(api.players.count()) * common.boss_hp(run.boss.settings) / base.hp
        local parts = {}
        for key, part in pairs(base.body_parts or {}) do
            parts[key] = { hp = math.floor(part.hp * scale + 0.5) }
        end
        local spot, yaw = settings.BOSS_SPOT, nil
        if script then
            spot, yaw = intro.entrance(api, script)
        end
        id, reason = api.enemies.spawn(enemy, spot, {
            tag = common.BOSS_TAG,
            aggro = true,
            yaw = yaw,
            opening = script and script.walk or nil,
            on_authority = true,    -- its body stays on the host, which moves it for the howl
            stats = { hp = math.floor(base.hp * scale + 0.5), body_parts = parts },
        })
    end
    if not id then
        -- without this, an empty arena would count as a victory
        api.log.info("the boss did not spawn: " .. tostring(reason))
        show_result(api, "The boss did not appear (see the log)")
        return
    end
    if script then
        run.phase, run.id = "intro", id
        intro.start(api, id, script)
    else
        begin_fight(api, id)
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
    room.start(api)
    meter.stop(api, "stopped")
    gear.start()
    chest.start(api)
    rank.init(api)
    enmity.init(api)
    intro.init(api)
    wait_in_circle(api)
end

function M.on_tick(api, dt)
    prepare_characters(api)
    gear.tick(api, dt)
    classes.tick(api, dt)
    chest.tick(api)
    circles_test.tick(api)
    room.tick(api, dt, run.phase == "circle")
    if run.phase == "circle" then
        picker_tick(api)
        skills.tick(api)
        local inside = #api.markers.inside("start")
        if inside > 0 and inside == api.players.count() then
            api.markers.hide("start")
            close_picker(api)
            skills.close(api)
            chest.clear(api)
            room.everyone_to_arena(api)
            run.phase = "countdown"
            run.left = settings.COUNTDOWN
            level_sync.start(api, run.boss.settings.STEP)   -- now, so the stats are there when the boss comes
        end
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
            begin_fight(api, run.id)
        end
    elseif run.phase == "fight" then
        speech.tick(api, dt)
        if api.enemies.count(common.BOSS_TAG, "alive") == 0 then
            show_result(api, run.boss.settings.NAME .. " is down!", true)
            local step = run.boss.settings.STEP
            chest.place(api, gear.set_for(step).id, step, arena.chest_spot())
        else
            skip.tick(api, run.boss.settings.PHASES)
            enmity.tick(api, dt)
            run.boss.tick(api, dt)
            arena.tick(api, dt)
            meter.tick(api, dt)
        end
    elseif run.phase == "result" then
        run.left, run.since = run.left - dt, run.since + dt
        speech.tick(api, dt)
        if run.won then
            if not run.congratulated and run.since >= RANK_WAIT then
                run.congratulated = "shown"
                show_victory(api)
            elseif run.congratulated == "shown" and run.since >= RANK_WAIT + settings.CONGRATULATIONS_SECONDS then
                run.congratulated = "gone"
                hide_victory(api)
            end
        end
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
        show_result(api, "Defeated by " .. run.boss.settings.NAME)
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
    skills.leave(player.pid)
    seats.leave(player.pid)
    room.leave(player.pid)
    gear.leave(player.pid)
    chest.leave(player.pid)
end

return M
