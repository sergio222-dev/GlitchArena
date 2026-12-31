-- For testing alone, between fights: the rock that a player pushes off a pillar onto the wolf, with the
-- numbers of ROCK in boss_wolf_settings.lua. The game hits with it, and
-- settings.PROPS.HITS says what that takes from the wolf. Each press of Shift+F5 goes one step on:
--   1  in the wolf's arena, the ring of the fight is put up around the player, with its edge, tents, stones
--      and the places of the monoliths. The pillar, its ladder and the rock are made at the SPOT of the
--      settings, and a wolf that does nothing stands where the rock comes down
--      The rock is left to the game: it is tried further and further back until it stays up by itself.
--      The player climbs up and pushes it. Once it falls the screen tells what it did to the wolf
--   2  all but the ring is taken away, and the next press builds it again
-- Ctrl+Shift+F5 is for choosing another place, there or anywhere: circles ahead of the player show where
-- the pillar and the rock would go, red where it is outside or too close to something, and the next
-- Shift+F5 builds it there.
-- Leaving the arena takes the ring away. The log also gets the place, from the middle of the arena it is in. Shift+F8 goes to the wolf's ring.
--
-- The tower is the one of the fight (mech_tower.lua). Runs on the host only.

local approach = require("mech_approach")
local arena = require("mech_arena")
local arenas = require("core_arenas")
local body_of = require("boss_golem_body")
local common = require("core_common")
local hooks = require("coop/core/hook_registry")
local move_runner = require("coop/forge/move_runner")
local pillars = require("mech_pillars")
local place = require("core_place")
local props = require("mech_props")
local raycast = require("coop/core/raycast")
local settings = require("core_settings")
local tower = require("mech_tower")
local wolf = require("boss_wolf_settings")

local M = {}

local RULES = wolf.ROCK
local F5, SHIFT, CTRL = 0x74, 0x10, 0x11
local AHEAD = 8             -- metres from the player to the pillar
local FAR = 60              -- metres from the pillar at which it is all taken away
local WATCH_SECONDS = 20    -- how long the wolf is looked at after the blow, at most
local ACT_SECONDS = 1.5     -- how long it is left alone once it got up
local TOLD_SECONDS = 1.5    -- after the blow, when the screen tells what it did
local NEAR_ARENA = 15       -- metres past an arena's edge that count as being in it
local LEFT = 40             -- and past which the player has left it
local CLEAR = 4.5           -- metres kept between the pillar or the blow and what stands in the ring
local PULL = 10             -- metres per second it is taken back to its place at, at most
local OFF = 0.1             -- metres from its place that are left alone
local SHOWN_EVERY = 0.15    -- seconds between two looks at where the player looks
local MOVED = 0.2           -- metres
local FELL = 0.5            -- metres from its place at which the rock is on its way
local NUDGED = 0.03         -- metres it moves that are told to the log
local LOOK_SECONDS = 0.5    -- between two looks at the falling rock
local AI_AFTER = 0.5        -- seconds after the blow; sooner it may cut the game's reaction
local WINDOW, TAG = "rock_test", "rock_test"
local PILLAR_MARK, LAND_MARK, MONOLITH_MARK = "rock_test_pillar", "rock_test_land", "rock_test_monolith_"
local PILLAR_RADIUS = 2.3

local down = false

-- What is going on, or nil:
--   step     "choose", "build", "ready", "falling", "watch", "over" or "failed"
--   age      seconds in this step
--   at, yaw  the pillar's place and the way the player looked
--   land     about where the rock comes down, where the wolf stands
--   looked   when the log last told where the rock is
--   id       the wolf's; hp: what it had before the blow; wolf: its address, from then on
--   up       the second it was up and doing something else again
--   counts   the wolf's stagger and knockdown, in words
--   list     what the wolf did since the blow: { name, since, seconds }
local test

-- The ring that is up, or nil: { name, monoliths }, the places where those would stand.
local ring

local function show(api, text)
    api.log.info("rock test: " .. text)
    api.ui.show("all", WINDOW, { anchor = "bottom", input = "none", frame = false, { kind = "text", text = text } })
end

local function go_on(step)
    test.step, test.age = step, 0
end

local function clear(api)
    if not test then
        return
    end
    tower.stop(api)
    common.despawn_all(api.enemies, TAG)
    api.state.table("throws"):remove("now")
    api.markers.hide(PILLAR_MARK)
    api.markers.hide(LAND_MARK)
    api.ui.hide("all", WINDOW)
    test = nil
end

local function player_body()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    return player and player:call("get_Valid") and player or nil
end

local function body()
    local player = player_body()
    return player and player:call("get_Transform")
end

-- The floor's height, or the player's when none is found. The game's collision has its own
-- shifted coordinates; the player's body gives the shift.
local function floor_at(transform, x, z)
    local here, world = transform:call("get_Position"), transform:call("get_UniversalPosition")
    local dx, dy, dz = here.x - world.x, here.y - world.y, here.z - world.z
    local hit = raycast.first_hit(Vector3f.new(x + dx, here.y + 4, z + dz), Vector3f.new(x + dx, here.y - 6, z + dz))
    return hit and hit.y - dy or world.y
end

-- The point `metres` from the pillar's middle, away from the ladder.
local function from_pillar(metres)
    return test.at.x + math.sin(test.yaw) * metres, test.at.z + math.cos(test.yaw) * metres
end

-- ── the ring ────────────────────────────────────────────────────────────────

local function apart(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function arena_at(at)
    for name, one in pairs(arenas) do
        if apart(at, one.middle) < one.radius + NEAR_ARENA then
            return name
        end
    end
end

-- As the wolf's fight has it. The arena in use changes too, as after a fight won there: its way back to
-- the room is where the players landed.
local function raise_ring(api)
    local player = player_body()
    local name = player and arena_at(player:call("get_Transform"):call("get_UniversalPosition"))
    if ring or not name then
        return
    end
    ring = { name = name, monoliths = {} }
    if place.now ~= arenas[name] then
        place.enter(api, name)
    end
    local is_wolfs = name == (wolf.ARENA or "home")
    arena.raise(api, player, is_wolfs and tower.kept_free(RULES) or nil)
    if not is_wolfs then
        return
    end
    pillars.raise(api, player, wolf.PILLARS)
    for n, angle in ipairs(wolf.MONOLITHS.ANGLES) do
        local spot = common.floor_spot(player, angle, wolf.MONOLITHS.distance)
        if spot then
            ring.monoliths[#ring.monoliths + 1] = spot
            api.markers.show(MONOLITH_MARK .. n, { pos = spot, radius = wolf.MONOLITHS.circle,
                color = wolf.MONOLITHS.color, label = "Monolith" })
        end
    end
end

local function take_ring(api)
    if ring then
        arena.stop(api)
        pillars.stop(api)
        for n in ipairs(wolf.MONOLITHS.ANGLES) do
            api.markers.hide(MONOLITH_MARK .. n)
        end
        ring = nil
    end
end

-- Without going back to the arena by the room: a round that starts has chosen its own.
function M.stop(api)
    clear(api)
    take_ring(api)
end

local function leave(api)
    M.stop(api)
    if not place.is_home() then
        place.enter(api)
    end
end

-- Why nothing could stand or fall at `at`, or nil.
local function trouble(at)
    if not ring then
        return nil
    elseif apart(at, place.now.middle) > place.now.radius then
        return "Outside the ring"
    elseif pillars.is_near(at, CLEAR) then
        return "Too close to a cover stone"
    elseif props.is_near(at, CLEAR) then
        return "Too close to a tent"
    end
    for _, spot in ipairs(ring.monoliths) do
        if apart(at, spot) < CLEAR then
            return "Too close to a monolith"
        end
    end
end

-- In an arena it goes by the arena's own height, as the player may be far from there and higher or lower.
local function height_at(transform, x, z)
    return ring and common.floor_height(player_body(), x, z) or floor_at(transform, x, z)
end

-- ── choosing the place ──────────────────────────────────────────────────────

local function mark(api, id, at, radius, color, label)
    local why = trouble(at)
    api.markers.show(id, { pos = at, radius = radius, color = why and settings.HARM_COLOR or color, label = why or label })
end

-- `height`: the floor's at x, z.
local function set_place(x, z, yaw, height)
    test.yaw = yaw
    test.at = { x = x, y = height(x, z), z = z }
    local lx, lz = from_pillar(RULES.lands)
    return { x = lx, y = height(lx, lz), z = lz }
end

local function aim(api, transform)
    local turn, world = transform:call("get_Rotation"), transform:call("get_UniversalPosition")
    local fx, fz = 2 * (turn.x * turn.z + turn.w * turn.y), 1 - 2 * (turn.x ^ 2 + turn.y ^ 2)
    local yaw = math.atan(fx, fz)
    local last = test.land
    local land = set_place(world.x + math.sin(yaw) * AHEAD, world.z + math.cos(yaw) * AHEAD, yaw, function(x, z)
        return height_at(transform, x, z)
    end)
    local lx, lz = land.x, land.z
    if last and (last.x - lx) ^ 2 + (last.z - lz) ^ 2 < MOVED ^ 2 then
        return
    end
    test.land = land
    mark(api, PILLAR_MARK, test.at, PILLAR_RADIUS, settings.SAFE_COLOR, "Pillar")
    mark(api, LAND_MARK, land, RULES.radius, settings.WARNING_COLOR, "The rock")
end

-- In the words of core_arenas.lua, so that the place can go in the settings.
local function tell_place(api)
    local name = arena_at(test.at)
    if name then
        local middle = arenas[name].middle
        api.log.info(string.format("rock test: the pillar is in %s, angle %.0f, distance %.1f; the rock falls towards %.0f degrees; pillar: %s, rock: %s",
            name, math.deg(math.atan(test.at.z - middle.z, test.at.x - middle.x)) % 360, apart(test.at, middle),
            math.deg(math.atan(math.cos(test.yaw), math.sin(test.yaw))) % 360, trouble(test.at) or "fits",
            trouble(test.land) or "fits"))
    end
end

-- ── building ────────────────────────────────────────────────────────────────

local function start_building(api)
    go_on("build")
    tell_place(api)
    tower.raise(api, test.at, test.yaw, function(x, z)
        local transform = body()
        return transform and height_at(transform, x, z) or nil
    end, RULES)
    show(api, "building, and trying where the rock stays up...")
end

-- As in a fight, but without a mind of its own. Its right side is to the tower: the shield on its left
-- (client/scripts/mech_shield_side.lua) stops all that comes from there, the rock too.
local function call_wolf(api)
    local base, reason = api.enemies.stats(wolf.ENEMY)
    if base then
        test.id, reason = api.enemies.spawn(wolf.ENEMY, test.land, {
            tag = TAG, aggro = false, on_authority = true, yaw = test.yaw - math.pi / 2, opening = wolf.WAIT_MOVE,
            corpse_lifetime = common.CORPSE_SECONDS, stats = common.boss_stats(api, base, wolf),
        })
    end
    props.set_damage(api, wolf)
    if not test.id then
        api.log.info("rock test: no wolf: " .. tostring(reason))
    end
end

local function between(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function wait_for_tower(api)
    local step = tower.step()
    if step == "ready" then
        test.told_moved = 0
        call_wolf(api)
        go_on("ready")
        show(api, "climb up and push the rock. Shift+F5: clear it")
    elseif step == "failed" then
        go_on("failed")
        show(api, "could not be built, see the log. Shift+F5: clear it")
    end
end

-- ── the blow ────────────────────────────────────────────────────────────────

-- What the rock's blow is worth when the game works it out, and what is left of it after every rule of the
-- enemy's file, of its moves and ours: a wolf in its pose takes nothing, and that looks like a rock that
-- does nothing.
local function tell_blow(method, field, order, when)
    hooks.add("app.HitController", method .. "(app.HitController.DamageInfo)", {
        name = "bossstrat_rock_test_" .. field .. order,
        order = order,
        pre = function(args, ctx)
            ctx.info = nil
            if test and test.wolf then
                local hit = sdk.to_managed_object(args[2])
                local victim = hit and hit:get_field("<CachedCharacter>k__BackingField")
                if victim and victim:get_address() == test.wolf then
                    ctx.info = sdk.to_managed_object(args[3])
                end
            end
        end,
        post = function(result, ctx)
            local info = ctx.info
            ctx.info = nil
            if info and test then
                local by = info["<AttackGameObject>k__BackingField"]
                local _, chara = common.boss_position(test.id)
                log.info(string.format("[bossstrat] rock test: %s %s %.0f by %s, the wolf is %s", field, when, info[field],
                    by and by:call("get_Valid") and by:call("get_Name") or "nothing",
                    chara and move_runner.in_move(chara) and "in its pose" or "free"))
            end
            return result
        end,
    })
end
tell_blow("calcDamageValue", "Damage", 1, "in the game")
tell_blow("calcDamageValue", "Damage", 50, "in the end")
tell_blow("calcDamageReaction", "DamageReaction", 1, "in the game")
tell_blow("calcDamageReaction", "DamageReaction", 50, "in the end")

-- Every loss of HP of the wolf goes to the log with what did it, the rock itself or its fall included.
hooks.add("app.HitController", "updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)", {
    name = "bossstrat_rock_test_hp",
    pre = function(args, ctx)
        ctx.hit, ctx.info = nil, nil
        if test and test.wolf then
            local hit = sdk.to_managed_object(args[2])
            local victim = hit and hit:get_field("<CachedCharacter>k__BackingField")
            if victim and victim:get_address() == test.wolf then
                ctx.hit, ctx.info, ctx.before = hit, sdk.to_managed_object(args[3]), hit:call("get_Hp")
            end
        end
    end,
    post = function(result, ctx)
        local hit, info = ctx.hit, ctx.info
        ctx.hit, ctx.info = nil, nil
        if hit and test then
            local by = info and info["<AttackGameObject>k__BackingField"]
            log.info(string.format("[bossstrat] rock test: %.2f s, HP %.0f to %.0f, damage %.0f, type %s, by %s", test.age,
                ctx.before, hit:call("get_Hp"), info and info.Damage or 0, info and tostring(info.DamageType) or "?",
                by and by:call("get_Valid") and by:call("get_Name") or "nothing"))
        end
        return result
    end,
})

local function action_of(chara)
    local action = chara:call("get_ActionManager").CurrentActionList[0]
    return action and tostring(action.Name) or "nothing"
end

local function is_fall(name)
    return name:find("Blown") ~= nil or name:find("Down") ~= nil
end

-- Whether it still is in what the blow did to it, getting up included.
local function is_hurt(name)
    return is_fall(name) or name:find("^Dmg") ~= nil or name:find("Fall") ~= nil
end

-- What the blow did so far.
local function result(chara)
    if not test.reached or not test.hp then
        return "the rock did not touch the wolf"
    end
    local hp, full, fall = chara:call("get_Hp"), chara:call("get_OriginalMaxHp"), nil
    local lying = 0
    for _, did in ipairs(test.list) do
        if is_fall(did.name) then
            fall, lying = fall or did.name, lying + did.seconds
        end
    end
    return string.format("the wolf lost %.0f HP (%.1f%%), %.0f to %.0f, and %s", test.hp - hp, (test.hp - hp) / full * 100,
        test.hp, hp, fall and string.format("was knocked down (%s): %.1f s on the floor, %s", fall, lying,
            test.up and string.format("acting again after %.1f s", test.up) or "not up yet") or "did not fall")
end

-- The game's counts of stagger and knockdown of the wolf's body as a whole, each time they change.
local function tell_counts(api, chara)
    if not chara then
        return
    end
    local hit = chara:call("get_Hit")
    local now = string.format("stagger %.0f, knockdown %.0f", hit:call("getDmgReactionLeanPoint", 0),
        hit:call("getDmgReactionBlownPoint", 0))
    if now ~= test.counts then
        test.counts = now
        api.log.info("rock test: the wolf has " .. now)
    end
end

-- What the rock does from the moment it can be pushed.
local function follow_rock(api)
    local centre, rest, size = tower.rock()
    local _, chara = common.boss_position(test.id)
    test.wolf = chara and chara:get_address()
    local hp = chara and chara:call("get_Hp")
    if test.step == "ready" then
        test.hp = hp
    end
    tell_counts(api, chara)
    local moved = between(centre, rest)
    if test.step == "ready" then
        if math.abs(moved - test.told_moved) > NUDGED then
            test.told_moved = moved
            local player = player_body()
            api.log.info(string.format("rock test: the rock is %.2f m from where it was, you do %s", moved,
                player and action_of(player) or "nothing"))
        end
        if moved > FELL then
            go_on("falling")
            test.looked = 0
            show(api, "the rock goes...")
        end
    end
    local hurt = hp and test.hp and hp < test.hp
    if test.step ~= "watch" and test.step ~= "over" and hurt then
        api.log.info(string.format("rock test: the rock hurts the wolf, %.1f m from its middle", apart(centre, test.land)))
        api.markers.hide(LAND_MARK)
        test.reached, test.list = true, {}
        go_on("watch")
    elseif test.step == "falling" and test.age - test.looked >= LOOK_SECONDS then
        test.looked = test.age
        api.log.info(string.format("rock test: %.1f s, the rock is %.1f m from the pillar's middle and %.1f m over the floor",
            test.age, apart(centre, test.at), centre.y - size - test.land.y))
        if tower.step() == "down" then
            go_on("over")
            show(api, string.format("the rock came to rest %.1f m from the pillar without falling on the wolf. Shift+F5: clear it",
                apart(centre, test.at)))
        end
    end
end

local function watch_wolf(api)
    local _, chara = common.boss_position(test.id)
    if not chara then
        go_on("over")
        show(api, "the wolf is gone. Shift+F5: clear it")
        return
    end
    local name = action_of(chara)
    local last = test.list[#test.list]
    if last then
        last.seconds = test.age - last.since
    end
    if not last or last.name ~= name then
        test.list[#test.list + 1] = { name = name, since = test.age, seconds = 0 }
        api.log.info(string.format("rock test: %.2f s, the wolf does %s", test.age, name))
    end
    if not test.up and test.age > TOLD_SECONDS and not is_hurt(name) then
        test.up = test.age
    end
    if test.age >= WATCH_SECONDS or test.up and test.age >= test.up + ACT_SECONDS then
        go_on("over")
        show(api, result(chara) .. ". Shift+F5: clear it")
    elseif not test.told and test.age >= TOLD_SECONDS then
        test.told = true
        show(api, result(chara) .. "...")
    end
end

-- Turning its mind off is not enough: it goes on with what it was doing, 37 m once. So it is held in the
-- pose it waits for a fight in, and taken back to its place. Nothing hurts it in that pose, so it is let
-- out as soon as the rock is pushed, still held in its place. Its mind is back just after the rock touches it,
-- to see how long it takes to act again, and then it is held again.
local function keep_still(dt)
    local at, chara = common.boss_position(test.id)
    if not chara or not body_of.is_awake(chara) then
        return
    end
    local watched = test.step == "watch"
    local freed = watched or test.step == "falling" or test.step == "ready" and test.told_moved > 0
        or test.step == "over" and is_hurt(action_of(chara))
    approach.set_ai(test.id, watched and test.age >= AI_AFTER)
    local posing = move_runner.in_move(chara)
    if freed and posing then
        move_runner.editor(chara, { kind = "stop" })
    elseif not freed and not posing then
        move_runner.editor(chara, { kind = "play", move = wolf.WAIT_MOVE })
    end
    local dx, dz = test.land.x - at.x, test.land.z - at.z
    local distance = math.sqrt(dx * dx + dz * dz)
    if not watched and test.step ~= "over" and distance > OFF then
        local share = math.min(1, PULL * dt / distance)
        move_runner.push_root(chara, dx * share, dz * share, 0)
    end
end

-- ── the steps ───────────────────────────────────────────────────────────────

-- The ring stays between one try and the next, until the player goes.
local function follow_ring(api, dt)
    local transform = body()
    if transform and apart(transform:call("get_UniversalPosition"), place.now.middle) > place.now.radius + LEFT then
        leave(api)
    else
        props.tick(api, dt)
    end
end

local function follow(api, dt)
    test.age = test.age + dt
    local transform = body()
    local world = transform and transform:call("get_UniversalPosition")
    if test.step == "choose" then
        test.next_look = (test.next_look or 0) - dt
        if transform and test.next_look <= 0 then
            test.next_look = SHOWN_EVERY
            aim(api, transform)
        end
        return
    elseif world and (world.x - test.at.x) ^ 2 + (world.z - test.at.z) ^ 2 > FAR ^ 2 then
        M.stop(api)
        return
    end
    if test.id then
        keep_still(dt)
    end
    tower.tick(api, dt, test.id, wolf)
    if test.step == "build" then
        wait_for_tower(api)
    elseif test.step ~= "failed" then
        follow_rock(api)
        if test.step == "watch" then
            watch_wolf(api)
        end
    end
end

local function choose(api)
    raise_ring(api)
    test = { step = "choose", age = 0 }
    show(api, "look where you want it. Shift+F5: build it there")
end

-- The place of the settings, seen from anywhere in the arena. Returns whether it could be used.
local function build_fixed(api)
    raise_ring(api)
    local transform = body()
    if not (ring and transform and ring.name == (wolf.ARENA or "home")) then
        return false
    end
    test = { step = "choose", age = 0 }
    local at, yaw = tower.spot(RULES)
    test.land = set_place(at.x, at.z, yaw, function(x, z)
        return height_at(transform, x, z)
    end)
    mark(api, LAND_MARK, test.land, RULES.radius, settings.WARNING_COLOR, "The rock")
    start_building(api)
    return true
end

local function press(api, choosing)
    if choosing then
        clear(api)
        choose(api)
    elseif not test then
        if not build_fixed(api) then
            choose(api)
        end
    elseif test.step == "choose" then
        local transform = body()
        if transform and test.land then
            start_building(api)
        end
    elseif test.step ~= "build" then
        clear(api)
    end
end

-- `free`: whether no round is on.
function M.tick(api, dt, free)
    local pressed = reframework:is_key_down(F5) and reframework:is_key_down(SHIFT)
    free = free and api.players.count() == 1
    if not free then
        M.stop(api)
    elseif pressed and not down then
        press(api, reframework:is_key_down(CTRL))
    end
    down = pressed
    if ring then
        follow_ring(api, dt)
    end
    if test then
        follow(api, dt)
    end
end

return M
