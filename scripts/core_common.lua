-- What every boss's rules share: the line of text on top, where bodies and the
-- floor are, and moving a body. Runs on the host only.

local place = require("core_place")
local settings = require("core_settings")
local bodies = require("coop/modes/unit_bodies")
local move_runner = require("coop/forge/move_runner")
local raycast = require("coop/core/raycast")
local safe_state = require("coop/core/safe_state")
local turning = require("coop/forge/turning")

local M = {}

M.BOSS_TAG = "boss"
M.MINION_TAG = "pack"       -- helpers that stay until they are killed
M.CORPSE_SECONDS = 3        -- how long the body of a helper stays
M.STONE_TAG = "howl_stone"  -- the stones that cover from a howl; client/scripts/init.lua reads it

local shown

-- One line of text at the top of every player's screen, sent only on a change.
function M.status(api, text, resend)
    if text == shown and not resend then
        return
    end
    shown = text
    api.ui.show("all", "status", {
        anchor = "top", input = "none", frame = false,
        { kind = "text", text = text },
    })
end

-- Shows the current line again, for a player who just joined.
function M.hide_status(api)
    shown = nil
    api.ui.hide("all", "status")
end

function M.resend_status(api)
    if shown then
        M.status(api, shown, true)
    end
end

function M.despawn_all(service, tag)
    local ids = {}
    for id in service.each(tag) do
        ids[#ids + 1] = id
    end
    for _, id in ipairs(ids) do
        service.despawn(id)
    end
end

-- How many times its HP for one player an enemy has, by the number of players.
function M.hp_scale(players)
    return players * settings.BOSS_HP_GROWTH ^ (players - 1)
end

-- The HP of a boss for one player, from its settings.
function M.boss_hp(boss)
    return settings.BOSS_HP * settings.STEP_RATE ^ (boss.STEP - 1) * boss.TOUGHNESS
end

-- What multiplies the stagger and knockdown of every blow a boss takes: the same for every boss, so a
-- weapon always staggers by the same amount. The game's limits are made for the HP of its own wolf;
-- this makes up for ours having less. For a group the limits should grow as the HP does. They are
-- left alone, as other bodies may share them: every blow counts for that much less instead.
function M.flinch(players)
    return settings.GAME_HP / settings.BOSS_HP / M.hp_scale(players)
end

-- What a boss has in a fight with those who play now. `base`: api.enemies.stats of its enemy file.
function M.boss_stats(api, base, boss)
    local players = api.players.count()
    -- the body parts keep their share of the boss's HP
    local scale = M.hp_scale(players) * M.boss_hp(boss) / base.hp
    local parts = {}
    for key, part in pairs(base.body_parts or {}) do
        parts[key] = { hp = math.floor(part.hp * scale + 0.5) }
    end
    local flinch = M.flinch(players)
    return { hp = math.floor(base.hp * scale + 0.5), body_parts = parts, flinch = flinch, weak_flinch = flinch }
end

-- The HP of a helper that has `hp` in its enemy file.
function M.helper_hp(api, hp)
    return math.floor(hp * settings.HELPER_HP * M.hp_scale(api.players.count()) + 0.5)
end

-- Where the boss stands now (the api only knows its spawn point), and its body.
function M.boss_position(id)
    local chara = bodies.chara(id)
    if not chara or not chara:call("get_Valid") then
        return nil
    end
    local pos = chara:call("get_Transform"):call("get_UniversalPosition")
    return { x = pos.x, z = pos.z }, chara
end

-- The game's collision uses its own shifted coordinates; the boss's body gives
-- the shift.
local function collision_point(chara, x, y, z)
    local transform = chara:call("get_Transform")
    local here, universal = transform:call("get_Position"), transform:call("get_UniversalPosition")
    return Vector3f.new(x + here.x - universal.x, y + here.y - universal.y, z + here.z - universal.z)
end

-- The floor's height at x, z, or nil over a gap.
function M.floor_height(chara, x, z)
    local rise = place.now.rise
    local above = rise + 1
    local top = place.now.middle.y + above
    local depth = raycast.ground_distance(collision_point(chara, x, top, z))
    if math.abs(depth - above) > rise then
        return nil
    end
    return top - depth
end

local STEP, MAX_RISE = 3, 1.5   -- as F8 measures: a floor that changes more than this in a step ends there
local LEDGE_GAP = 2             -- metres kept free before that end
local walks, walked_at = {}, nil    -- how far the floor goes on at each angle, for one visit to an arena

-- On uneven ground, how far one can walk from the middle at `angle`.
local function walk_distance(chara, angle)
    if walked_at ~= place.visit then
        walks, walked_at = {}, place.visit
    end
    if not walks[angle] then
        local middle, at = place.now.middle, math.rad(angle)
        local last, reach, ends = M.floor_height(chara, middle.x, middle.z) or middle.y, 0, false
        for distance = STEP, place.now.radius + STEP, STEP do
            local y = M.floor_height(chara, middle.x + math.cos(at) * distance, middle.z + math.sin(at) * distance)
            ends = not y or math.abs(y - last) > MAX_RISE
            if ends then
                break
            end
            last, reach = y, distance
        end
        walks[angle] = ends and math.max(0, reach - LEDGE_GAP) or math.huge
    end
    return walks[angle]
end

-- How far from the middle one can go at `angle` before a wall, up to `wanted`.
function M.open_distance(chara, angle, wanted)
    local middle, at = place.now.middle, math.rad(angle)
    local reach = wanted + settings.WALL_GAP
    local from = collision_point(chara, middle.x, middle.y + 3, middle.z)
    local to = collision_point(chara, middle.x + math.cos(at) * reach, middle.y + 3, middle.z + math.sin(at) * reach)
    if place.now.uneven then
        wanted = math.min(wanted, walk_distance(chara, angle))
    end
    local wall = raycast.first_hit(from, to)
    if not wall then
        return wanted
    end
    local dx, dz = wall.x - from.x, wall.z - from.z
    return math.max(0, math.min(wanted, math.sqrt(dx * dx + dz * dz) - settings.WALL_GAP))
end

-- Tries the wanted place first, then a little to the sides, then nearer.
function M.floor_spot(chara, angle, wanted)
    for nearer = 0, 15, 1.5 do
        for _, turn in ipairs({ 0, 10, -10, 20, -20 }) do
            local at = math.rad(angle + turn)
            local distance = M.open_distance(chara, angle + turn, wanted) - nearer
            local x = place.now.middle.x + math.cos(at) * distance
            local z = place.now.middle.z + math.sin(at) * distance
            local y = M.floor_height(chara, x, z)
            if y then
                return { x = x, y = y, z = z }
            end
        end
    end
    return nil
end
-- Moves a body its share of the way to the middle for this frame, with `left`
-- seconds to go. A guest's copy follows on its own.
function M.push_to_middle(id, dt, left, lift)
    local at, chara = M.boss_position(id)
    if not at then
        return
    end
    local share = math.min(1, dt / left)
    move_runner.push_root(chara, (place.now.middle.x - at.x) * share, (place.now.middle.z - at.z) * share,
        lift)
end

-- Turns a body towards `pos`, by `degrees` at most.
function M.turn_to(chara, at, pos, degrees)
    local here = chara:call("get_Transform"):call("get_Position")
    turning.turn_toward(chara, Vector3f.new(here.x + pos.x - at.x, here.y, here.z + pos.z - at.z), degrees, 1)
end

-- The way a body looks, seen from above (length 1).
function M.front(chara)
    local front = chara:call("get_Transform"):call("get_AxisZ")
    local length = math.max(math.sqrt(front.x * front.x + front.z * front.z), 0.01)
    return front.x / length, front.z / length
end

-- Whether it is in the game's reaction to a hit.
function M.is_reeling(chara)
    local action = chara:call("get_ActionManager").CurrentActionList[0]
    return action ~= nil and tostring(action.Name):find("^Dmg") ~= nil
end

-- What a monster does between its attacks, by how the game's names for it begin.
local FREE = { "NormalLocomotion", "Strafe", "Ch260_Strafe", "Wait", "TiredWait", "Walk", "Run", "Dash", "Side",
    "Approach", "TurnTarget" }

-- Whether it is only standing or moving about, and the name of what it does.
function M.is_free(chara)
    local action = chara:call("get_ActionManager").CurrentActionList[0]
    local name = action and tostring(action.Name) or "nothing"
    if move_runner.in_move(chara) then
        return false, "a move"
    end
    if not name:find("Fall") then
        for _, start in ipairs(FREE) do
            if name:sub(1, #start) == start then
                return true, name
            end
        end
    end
    return false, name
end

-- How far it is from `at` to the arena's edge along dx, dz (length 1).
function M.to_edge(at, dx, dz)
    local x, z = at.x - place.now.middle.x, at.z - place.now.middle.z
    local along = x * dx + z * dz
    local inside = place.now.radius ^ 2 - (x * x + z * z) + along * along
    return math.max(0, math.sqrt(math.max(0, inside)) - along)
end

function M.standing_players(api)
    local standing = {}
    for _, player in ipairs(api.players.all()) do
        if player.alive and not player.downed and player.pos then
            standing[#standing + 1] = player
        end
    end
    return standing
end

-- The id of the nearest of these players and how far they are, or nil.
function M.nearest_player(players, at)
    local nearest, least
    for _, player in ipairs(players) do
        local dx, dz = player.pos.x - at.x, player.pos.z - at.z
        local distance = dx * dx + dz * dz
        if not least or distance < least then
            nearest, least = player.pid, distance
        end
    end
    return nearest, least and math.sqrt(least)
end

-- The game never draws a floor circle larger than about this radius in metres,
-- whatever it is asked for. A larger area is drawn as several of them.
local DRAWN_RADIUS = 4
local SPACING = 5           -- metres between two circles of an area

local areas = {}            -- how many circles each area on show has, by its id

function M.hide_area(api, id)
    for n = 1, areas[id] or 0 do
        api.markers.hide(id .. "_" .. n)
    end
    areas[id] = nil
end

-- Fills the floor `radius` metres around `pos` with colour. `chara` (any body near
-- there) lets each circle find its own floor; without it they all lie at pos.y.
-- Showing the same id again changes the area.
function M.show_area(api, id, pos, radius, color, label, chara)
    local spots = { { x = pos.x, y = pos.y, z = pos.z } }
    local out = radius - DRAWN_RADIUS
    while out > 0 do
        local count = math.max(3, math.ceil(2 * math.pi * out / SPACING))
        for n = 1, count do
            local angle = 2 * math.pi / count * n
            local x, z = pos.x + math.cos(angle) * out, pos.z + math.sin(angle) * out
            local y = pos.y
            if chara then
                y = M.floor_height(chara, x, z)
            end
            if y then
                spots[#spots + 1] = { x = x, y = y, z = z }
            end
        end
        out = out - SPACING
        if out <= 2 then
            break       -- the one in the middle reaches this far
        end
    end
    for n = #spots + 1, areas[id] or 0 do
        api.markers.hide(id .. "_" .. n)
    end
    areas[id] = #spots
    for n, spot in ipairs(spots) do
        api.markers.show(id .. "_" .. n, {
            pos = spot, radius = math.min(radius, DRAWN_RADIUS), color = color, label = n == 1 and label or nil,
        })
    end
end

-- A circle for between fights. Its sign is not the marker's own, which is seen from anywhere:
-- client/scripts/hub_seat.lua draws it for whoever is on its side, the room's or the arena's.
-- def: as for api.markers.show.
function M.show_circle(api, id, def, in_room)
    api.markers.show(id, { pos = def.pos, radius = def.radius, color = def.color })
    api.state.table("signs"):set(id, { pos = def.pos, label = def.label, color = def.color, in_room = in_room })
end

function M.hide_circle(api, id)
    api.markers.hide(id)
    api.state.table("signs"):remove(id)
end

local NEAR = 200     -- metres from the home arena; the room is 60 away

-- Whether a player is in the mode's place. A save loads where it was saved, and a message of
-- the game can hold DD2gether's trip to the arena back until it is answered: a window of ours
-- would take the keys that answer it. Of the messages, only the host's own can be seen here.
function M.has_arrived(player)
    local pos, arena = player.pos, place.home.landing
    return pos ~= nil and (pos.x - arena.x) ^ 2 + (pos.z - arena.z) ^ 2 <= NEAR ^ 2
        and (not player.me or safe_state.safe_to_write() == true)
end

return M
