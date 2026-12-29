-- What lies around the ring in every fight (settings.PROPS): stones all over it, and camps with a
-- tent, crates, jars and explosive barrels. What gets broken or lost comes back after a while. Each
-- game makes its own (client/scripts/mech_objects.lua); this says where they are and which are
-- broken, by looking at the host's. Runs on the host only.

local settings = require("core_settings")
local common = require("core_common")

local M = {}

local PROPS = settings.PROPS
local OPTIONS = { snapshot_seconds = 5 }    -- many rows that seldom change
local CHECK_SECONDS = 0.5
local MOVED = 0.3           -- metres from where the others think it lies that are told to them
local STILL = 0.05          -- metres between two checks for one that stopped moving
local FALLEN = 6            -- metres under its place that count as lost
local OUTSIDE = 6           -- metres past the arena's edge, too

local rows = {}             -- what each one's row in the table holds, by its number
local back = {}             -- seconds until a broken one is there again, by its number
local last = {}             -- where each one was at the last check, by its number
local since = 0             -- seconds since the last check

local function shared(api)
    return api.state.table("props", OPTIONS)
end

local function round(value)
    return math.floor(value * 100 + 0.5) / 100
end

local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function change(api, n, values)
    local row = {}
    for key, value in pairs(rows[n]) do
        row[key] = value
    end
    for key, value in pairs(values) do
        row[key] = value
    end
    rows[n] = row
    shared(api):set(tostring(n), row)
end

local function add(api, chara, object, x, z, fixed)
    local y = common.floor_height(chara, x, z)
    local spot = { x = x, z = z }
    if not y or distance(spot, settings.CIRCLE.pos) < PROPS.KEEP or distance(spot, settings.BOSS_SPOT) < PROPS.KEEP then
        return false
    end
    local n, middle = #rows + 1, settings.HOWL_SPOT
    rows[n] = {}
    change(api, n, {
        object = object, scale = 1, gen = 1, broken = false, fixed = fixed or false,
        x = round(x), y = round(y), z = round(z),
        yaw = round(fixed and math.atan(middle.x - x, middle.z - z) or math.random() * 2 * math.pi),
    })
    return true
end

local function add_stones(api, chara)
    local stones, camps, placed = PROPS.STONES, {}, 0
    for _, angle in ipairs(PROPS.CAMPS.ANGLES) do
        camps[angle] = true
    end
    for _, angle in ipairs(stones.ANGLES) do
        for _, far in ipairs(stones.DISTANCES) do
            local free = not camps[angle] or far < PROPS.CAMPS.FROM
            if free and common.open_distance(chara, angle, far) >= far then
                local at, way, off = math.rad(angle), math.random() * 2 * math.pi, math.random() * stones.STRAY
                local x = settings.HOWL_SPOT.x + math.cos(at) * far + math.cos(way) * off
                local z = settings.HOWL_SPOT.z + math.sin(at) * far + math.sin(way) * off
                placed = placed + (add(api, chara, stones.OBJECT, x, z) and 1 or 0)
            end
        end
    end
    return placed
end

local function add_camps(api, chara)
    local camps, placed = PROPS.CAMPS, 0
    for _, angle in ipairs(camps.ANGLES) do
        local far = common.open_distance(chara, angle, camps.DISTANCE)
        local out_x, out_z = math.cos(math.rad(angle)), math.sin(math.rad(angle))
        local x, z = settings.HOWL_SPOT.x + out_x * far, settings.HOWL_SPOT.z + out_z * far
        if far >= camps.FROM and add(api, chara, camps.TENT, x, z, true) then
            placed = placed + 1
            for _, thing in ipairs(camps.THINGS) do
                local object, side, forward = thing[1], thing[2], thing[3]
                add(api, chara, object, x - out_x * forward - out_z * side, z - out_z * forward + out_x * side)
            end
        else
            api.log.info(string.format("no camp at %.1f degrees", angle))
        end
    end
    return placed
end

local function clear(api)
    for n in ipairs(rows) do
        shared(api):remove(tostring(n))
    end
    rows, back, last = {}, {}, {}
end

-- What the objects take from this boss (client/scripts/mech_throws.lua). It goes by the HP it has
-- for one player, so it doesn't grow with the group, who throw more.
function M.set_damage(api, boss)
    local hp = common.boss_hp(boss)
    api.state.table("throws"):set("now", {
        enemy = boss.ENEMY, factor = hp / settings.GAME_HP, hp = hp, stagger = PROPS.MOST_STAGGER,
        hits = PROPS.HITS, group = common.hp_scale(api.players.count()),
    })
end

-- `chara`: any body in the arena.
function M.raise(api, chara)
    clear(api)
    local stones, camps = add_stones(api, chara), add_camps(api, chara)
    api.log.info(string.format("props: %d stones and %d camps, %d objects", stones, camps, #rows))
end

-- Whether a tent is this near to `at`.
function M.is_near(at, metres)
    for _, row in ipairs(rows) do
        if row.fixed and distance(row, at) < metres then
            return true
        end
    end
    return false
end

local function lose(api, n, how)
    api.log.info(string.format("prop %d (%s) %s", n, rows[n].object, how))
    change(api, n, { broken = true })
    back[n], last[n] = PROPS.BACK_SECONDS, nil
end

local function is_free(api, row)
    for _, player in ipairs(api.players.all()) do
        if player.pos and distance(player.pos, row) < PROPS.BACK_CLEAR then
            return false
        end
    end
    return true
end

-- What became of the host's own: it broke, fell out of the ring or lies somewhere else.
local function look_at(api, n, copy)
    if copy.state == "broken" then
        lose(api, n, "broke")
        return
    elseif copy.state ~= "placed" or not copy.go:call("get_Valid") then
        return
    end
    local row, pos = rows[n], copy.go:call("get_Transform"):call("get_UniversalPosition")
    local here, before = { x = pos.x, y = pos.y, z = pos.z }, last[n]
    last[n] = here
    if here.y < row.y - FALLEN or distance(here, settings.HOWL_SPOT) > settings.ARENA_RADIUS + OUTSIDE then
        lose(api, n, "is out of the ring")
        return
    end
    local known = row.at or row
    local still = before and distance(before, here) < STILL and math.abs(before.y - here.y) < STILL
    if still and (distance(known, here) > MOVED or math.abs(known.y - here.y) > MOVED) then
        change(api, n, { at = { x = round(here.x), y = round(here.y), z = round(here.z) } })
    end
end

function M.tick(api, dt)
    since = since + dt
    if since < CHECK_SECONDS then
        return
    end
    local passed = since
    since = 0
    local mine = {}
    for _, copy in pairs((_G.__bossstrat_objects or { copies = {} }).copies) do
        if copy.name == "props" then
            mine[copy.key] = copy
        end
    end
    for n, row in ipairs(rows) do
        local copy = mine[tostring(n)]
        if row.broken then
            back[n] = back[n] - passed
            if back[n] <= 0 and is_free(api, row) then
                rows[n].at = nil
                change(api, n, { broken = false, gen = row.gen + 1 })
            end
        elseif not row.fixed and copy and copy.row.gen == row.gen then
            look_at(api, n, copy)
        end
    end
end

-- Another player's game tells that one broke there.
function M.start(api)
    api.mailbox.on("prop_broke", function(data)
        local n = math.tointeger(tonumber(data.key))
        local row = n and rows[n]
        if row and not row.fixed and not row.broken and row.gen == data.gen then
            lose(api, n, "broke for another player")
        end
    end)
end

function M.stop(api)
    clear(api)
    api.state.table("throws"):remove("now")
end

return M
