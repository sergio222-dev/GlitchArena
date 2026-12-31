-- A pillar with a rock on top and a ladder to climb it: a player pushes the rock and it falls on whoever is
-- below. Runs on the host only.
--
-- The game moves the rock, in one game only: that of whoever pushes it, its owner. That game tells the
-- others where the rock is (client/scripts/mech_rock_fall.lua), so all see the same fall. The host says who
-- the owner is, in the table "rock":
--   key    the rock's row in the table "pillars"
--   turn   goes up each time the rock is free to be pushed again; what is told for another turn is old
--   owner  the player who moves it, or nil
--   x, y, z  where its middle rests
--   down   whether it fell
-- When the host is the owner, the game's own blow counts (client/scripts/mech_throws.lua). A blow in a guest's
-- game never gets to the host's boss, so then the host looks at whether the rock came down on its boss, and
-- gives the same blow (mech_rock.lua).

local common = require("core_common")
local place = require("core_place")
local rock = require("mech_rock")

local M = {}

M.CHANNEL = "rock"

local LADDER_GAP = 0.3      -- metres between the pillar and the ladder's middle
local LADDER_TURN = math.pi -- the ladder's front is the back of what we call its yaw
local WAIT_SECONDS = 20     -- for the game to make the objects
local SETTLE_SECONDS = 3    -- that the rock has to stay up by itself
local FELL = 0.5            -- metres from its place at which the rock is on its way
local DOWN = 1.5            -- metres it must have come down to count as fallen
local SIZE_OFF = 0.02       -- metres its real lowest point may differ from the settings
local BIGGEST = 200         -- metres; a size over it is not one yet
local LIE_SECONDS = 3       -- that the fallen rock stays before it breaks
local SILENT_SECONDS = 3    -- without a word from the owner, the rock is free again

local count = 0             -- how many rows were made, so that no key is used twice
local listening = false

-- What stands, or nil:
--   step     "measure", "settle", "ready", "falling", "down" or "failed"
--   age      seconds in this step
--   at, yaw  the pillar's place and the way the rock falls; floor: the floor's height at x, z
--   rules    the ROCK of the boss's settings
--   keys     the row of each part: pillar, rock, ladder
--   pillar   its size, { low, high } from the point it is placed by; low, high: the rock's lowest and highest
--   try      which of the BACKS the rock is at
--   rest     where its middle came to rest; centre: where it is now
--   turn, owner  as in the table "rock"
--   fall     what mech_rock.lua knows of it; told: the time of the owner's last word, in the owner's clock
--   silent   seconds since that word
local tower

local function rows(api)
    return api.state.table("pillars")
end

local function go_on(step)
    tower.step, tower.age = step, 0
end

local function take(api, part)
    if tower.keys[part] then
        rows(api):remove(tower.keys[part])
        tower.keys[part] = nil
    end
end

-- `more`: what else its row says, for client/scripts/mech_objects.lua.
local function put(api, part, object, x, y, z, yaw, more)
    count = count + 1
    tower.keys[part] = "tower_" .. count
    local row = { object = object, scale = 1, x = x, y = y, z = z, yaw = yaw, broken = false, fixed = true, stays = true }
    for key, value in pairs(more or {}) do
        row[key] = value
    end
    rows(api):set(tower.keys[part], row)
end

-- This game's own copy of a part, once it is there.
local function copy_of(part)
    for _, copy in pairs((_G.__bossstrat_objects or { copies = {} }).copies) do
        if copy.name == "pillars" and copy.key == tower.keys[part] then
            return copy.state == "placed" and copy.go:call("get_Valid") and copy or nil
        end
    end
end

-- The mesh may be in a child of the object.
local function mesh_of(go)
    local mesh = go:call("getComponent(System.Type)", sdk.typeof("via.render.Mesh"))
    local child = not mesh and go:call("get_Transform"):call("get_Child")
    while child do
        mesh = mesh_of(child:call("get_GameObject"))
        if mesh then
            return mesh
        end
        child = child:call("get_Next")
    end
    return mesh
end

local function measure(part)
    local copy = copy_of(part)
    local mesh = copy and mesh_of(copy.go)
    local box = mesh and mesh:call("get_ModelLocalAABB")
    local low, high = box and box.minpos, box and box.maxpos
    local tall = box and high.y - low.y
    if tall and tall > 0 and tall < BIGGEST then
        return { low = { y = low.y, z = low.z }, high = { y = high.y, z = high.z } }
    end
end

local function between(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

-- The point `metres` from the pillar's middle, away from the ladder.
local function from_pillar(metres)
    return tower.at.x + math.sin(tower.yaw) * metres, tower.at.z + math.cos(tower.yaw) * metres
end

-- The middle of a rock placed by the point `at` and turned by `turn`.
local function middle_of(at, turn)
    local up = (tower.low + tower.high) / 2
    return {
        x = at.x + 2 * (turn.x * turn.y - turn.w * turn.z) * up,
        y = at.y + (1 - 2 * (turn.x * turn.x + turn.z * turn.z)) * up,
        z = at.z + 2 * (turn.y * turn.z + turn.w * turn.x) * up,
    }
end

local function own_centre()
    local copy = copy_of("rock")
    local transform = copy and copy.go:call("get_Transform")
    return transform and middle_of(transform:call("get_UniversalPosition"), transform:call("get_Rotation"))
end

-- ── where it goes ───────────────────────────────────────────────────────────

-- The SPOT of the settings in the arena in use: the pillar's place, without its height, and its yaw.
function M.spot(rules)
    local spot, middle = rules.SPOT, place.now.middle
    local at, towards = math.rad(spot.angle), math.rad(spot.towards)
    return { x = middle.x + math.cos(at) * spot.distance, z = middle.z + math.sin(at) * spot.distance },
        math.atan(math.cos(towards), math.sin(towards))
end

-- Where no loose stone goes: around the pillar and around the blow (mech_props.lua).
function M.kept_free(rules)
    local at, yaw = M.spot(rules)
    return { { x = at.x, z = at.z, radius = rules.SPOT.clear },
        { x = at.x + math.sin(yaw) * rules.lands, z = at.z + math.cos(yaw) * rules.lands, radius = rules.SPOT.clear } }
end

-- ── who moves the rock ──────────────────────────────────────────────────────

local function share(api)
    api.state.table("rock"):set("now", {
        key = tower.keys.rock, turn = tower.turn, owner = tower.owner,
        x = tower.rest.x, y = tower.rest.y, z = tower.rest.z, down = tower.step == "down",
    })
end

-- It lies where it is, and can be pushed again unless it fell.
local function come_to_rest(api)
    tower.owner, tower.turn, tower.told = nil, tower.turn + 1, nil
    if tower.rest.y - tower.centre.y > DOWN then
        go_on("down")
        api.log.info("tower: the rock is down")
    else
        go_on("ready")
        api.log.info(string.format("tower: the rock stays up, %.2f m from where it was", between(tower.centre, tower.rest)))
    end
    tower.rest = tower.centre
    share(api)
end

-- What the owner says of the rock: { key, turn, t, p = { x, y, z }, q = { x, y, z, w }, done }.
local function on_word(api, word, pid)
    if not tower or type(word) ~= "table" or word.key ~= tower.keys.rock or word.turn ~= tower.turn
        or tower.step ~= "ready" and tower.step ~= "falling" then
        return
    end
    if not tower.owner then
        tower.owner, tower.fall = pid, rock.new()
        share(api)
        api.log.info("tower: the rock is moved by " .. tostring(pid))
    end
    local seconds = word.t - (tower.told or word.t)
    if tower.owner ~= pid or seconds < 0 then
        return
    end
    tower.told, tower.silent = word.t, 0
    tower.centre = middle_of(word.p, word.q)
    if tower.step == "ready" and between(tower.centre, tower.rest) > FELL then
        go_on("falling")
    end
    local size = (tower.high - tower.low) / 2
    if tower.id and rock.follow(api, tower.fall, tower.centre, size, seconds, tower.id, tower.rules) then
        local is_host = pid == api.authority.pid()
        api.log.info("tower: the rock comes down on the boss, " .. (is_host and "by the game's own blow" or "by ours"))
        if not is_host then
            rock.strike(api, tower.id, tower.boss, tower.rules)
        end
    end
    if word.done then
        come_to_rest(api)
    end
end

-- ── building ────────────────────────────────────────────────────────────────

-- `at`: { x, y, z } of the pillar's foot. `floor(x, z)`: the floor's height there, or nil.
function M.raise(api, at, yaw, floor, rules)
    M.stop(api)
    if not listening then
        listening = true
        api.net.on(M.CHANNEL, function(word, meta)
            on_word(api, word, meta.pid)
        end)
    end
    tower = { step = "measure", age = 0, at = at, yaw = yaw, floor = floor, rules = rules, keys = {}, turn = 1,
        try = 1, low = rules.SIZE.low, high = rules.SIZE.high }
    put(api, "pillar", rules.PILLAR, at.x, at.y, at.z, yaw)
end

-- At the SPOT of the settings. `chara`: any body in the arena.
function M.raise_at_spot(api, chara, rules)
    local at, yaw = M.spot(rules)
    local function floor(x, z)
        return chara:call("get_Valid") and common.floor_height(chara, x, z) or nil
    end
    at.y = floor(at.x, at.z)
    if not at.y then
        api.log.info("no tower: no floor at its place")
        return
    end
    M.raise(api, at, yaw, floor, rules)
end

-- Against the back of the pillar, up to its top.
local function put_ladder(api)
    local pillar = tower.pillar
    local x, z = from_pillar(-(math.max(0, -pillar.low.z) + LADDER_GAP))
    local floor = tower.floor(x, z) or tower.at.y
    -- the game takes whole metres
    local top = math.floor(tower.at.y + pillar.high.y - floor + 0.5)
    put(api, "ladder", tower.rules.LADDER, x, floor, z, tower.yaw + LADDER_TURN, { usable = true, top = top })
end

local function put_rock(api)
    take(api, "rock")
    tower.rest = nil
    local back = tower.rules.BACKS[tower.try]
    if not back then
        go_on("failed")
        api.log.info("tower: the rock does not stay up anywhere")
        return
    end
    local x, z = from_pillar(back)
    put(api, "rock", tower.rules.OBJECT, x, tower.at.y + tower.pillar.high.y - tower.low, z, tower.yaw, { natural = true })
    go_on("settle")
end

local function fail_late(api, what)
    if tower.age > WAIT_SECONDS then
        go_on("failed")
        api.log.info("tower: " .. what .. " was not made")
    end
end

local function wait_for_pillar(api)
    tower.pillar = measure("pillar")
    if not tower.pillar then
        fail_late(api, "the pillar")
        return
    end
    put_ladder(api)
    put_rock(api)
end

-- It counts as staying up when the game leaves it still.
local function settle(api)
    local size = measure("rock")
    if not size then
        fail_late(api, "the rock")
        return
    end
    if math.abs(size.low.y - tower.low) > SIZE_OFF then
        tower.low, tower.high = size.low.y, size.high.y
        api.log.info(string.format("tower: the rock goes from %.2f to %.2f; it is put again", tower.low, tower.high))
        put_rock(api)
        return
    end
    tower.centre = own_centre()
    if not tower.rest then
        tower.rest, tower.age = tower.centre, 0
    end
    local moved = between(tower.centre, tower.rest)
    if moved > FELL then
        api.log.info(string.format("tower: %.1f m back the rock falls by itself", tower.rules.BACKS[tower.try]))
        tower.try = tower.try + 1
        put_rock(api)
    elseif tower.age >= SETTLE_SECONDS then
        api.log.info(string.format("tower: ready, the rock stays up %.1f m back", tower.rules.BACKS[tower.try]))
        tower.rest = tower.centre
        go_on("ready")
        share(api)
    end
end

-- What stays of the rock would be in the way.
local function break_rock(api)
    local row = {}
    for key, value in pairs(rows(api):get(tower.keys.rock) or {}) do
        row[key] = value
    end
    row.broken = true
    rows(api):set(tower.keys.rock, row)
end

-- `id`: the boss's, or nil; `boss`: its settings.
function M.tick(api, dt, id, boss)
    if not tower then
        return
    end
    tower.id, tower.boss = id, boss
    tower.age = tower.age + dt
    if tower.step == "measure" then
        wait_for_pillar(api)
    elseif tower.step == "settle" then
        settle(api)
    elseif tower.step == "down" and not tower.broken and tower.age >= LIE_SECONDS then
        tower.broken = true
        break_rock(api)
    elseif tower.owner then
        tower.silent = tower.silent + dt
        if tower.silent > SILENT_SECONDS then
            api.log.info("tower: nothing more from " .. tostring(tower.owner))
            come_to_rest(api)
        end
    end
end

function M.stop(api)
    if not tower then
        return
    end
    for _, part in ipairs({ "pillar", "ladder", "rock" }) do
        take(api, part)
    end
    api.state.table("rock"):remove("now")
    tower = nil
end

-- "measure", "settle", "ready", "falling", "down" or "failed"; nil when there is no tower.
function M.step()
    return tower and tower.step
end

-- Where the rock's middle is, where it rested, and its radius.
function M.rock()
    if tower and tower.rest and tower.centre then
        return tower.centre, tower.rest, (tower.high - tower.low) / 2
    end
end

return M
