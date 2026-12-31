-- The rock on top of a tower (scripts/mech_tower.lua). The game moves it in the game of whoever pushes it,
-- which tells the others where it is; those hold theirs, without its own weight, and show the same fall
-- a moment later. The host says whose turn it is in the table "rock". Runs on every player's game.

local M = {}

local CHANNEL = "rock"          -- as in scripts/mech_tower.lua
local PUSH = "PushAndPull"      -- what a player does while pushing
local PUSHED = 0.05             -- metres it moves under this player before it is theirs
local FELL = 0.5                -- metres it moves by itself, with no one pushing, for the host to take it
local SEND_EVERY = 0.05         -- seconds between two words
local REPEAT_EVERY = 0.25       -- and once it lies still, until the host heard it
local STILL, STILL_SECONDS = 0.02, 1    -- it lies still when it moves less than this for so long
local DELAY = 0.1               -- seconds the others see it later, so that a late word does not stop it
local KEPT = 40                 -- how many words are kept

-- What this game knows of the rock:
--   key, turn  as in the table "rock"
--   rest       where it was before this player began to push
--   mine       whether this game moves it; from: who does otherwise
--   sent, last, still  when the last word went, where it was then, and since when it lies still
--   words      what the owner said, oldest first; ahead: the least that a word took, between both clocks
--   held       the parts of the object that were switched off
local rock = {}
local listening = false

local function copy_now(key)
    for _, copy in pairs((_G.__bossstrat_objects or { copies = {} }).copies) do
        if copy.name == "pillars" and copy.key == key then
            return copy
        end
    end
end

local function pose_of(copy)
    local transform = copy.go:call("get_Transform")
    local at, turn = transform:call("get_UniversalPosition"), transform:call("get_Rotation")
    return { x = at.x, y = at.y, z = at.z }, { x = turn.x, y = turn.y, z = turn.z, w = turn.w }
end

local function between(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
end

local function is_pushing()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    if not (player and player:call("get_Valid")) then
        return false
    end
    local action = player:call("get_ActionManager").CurrentActionList[0]
    return action ~= nil and tostring(action.Name) == PUSH
end

-- ── holding it ──────────────────────────────────────────────────────────────

local function let_go()
    for _, part in ipairs(rock.held or {}) do
        if part:call("get_Valid") then
            part:call("set_Enabled", true)
        end
    end
    rock.held = nil
end

-- Its weight (via.dynamics) is switched off.
local function hold(copy)
    if rock.held then
        return
    end
    rock.held = {}
    for _, part in ipairs(copy.go:call("get_Components"):get_elements()) do
        local class = part:get_type_definition()
        if class:get_full_name():find("^via%.dynamics%.") and class:get_method("set_Enabled") then
            part:call("set_Enabled", false)
            rock.held[#rock.held + 1] = part
        end
    end
    log.info(string.format("[bossstrat] rock: %s moves it, ours is held (%d parts)", tostring(rock.from), #rock.held))
end

local function set_pose(copy, p, q)
    local transform = copy.go:call("get_Transform")
    local world, at, turn = transform:call("get_UniversalPosition"), transform:call("get_Position"), transform:call("get_Rotation")
    at.x, at.y, at.z = at.x + p.x - world.x, at.y + p.y - world.y, at.z + p.z - world.z
    turn.x, turn.y, turn.z, turn.w = q.x, q.y, q.z, q.w
    transform:call("set_Position", at)
    transform:call("set_Rotation", turn)
end

-- Between two words, by the share of the way from one to the other.
local function blend(a, b, share)
    local p, q, dot, length = {}, {}, 0, 0
    for _, axis in ipairs({ "x", "y", "z" }) do
        p[axis] = a.p[axis] + (b.p[axis] - a.p[axis]) * share
    end
    for _, axis in ipairs({ "x", "y", "z", "w" }) do
        dot = dot + a.q[axis] * b.q[axis]
    end
    for _, axis in ipairs({ "x", "y", "z", "w" }) do
        q[axis] = a.q[axis] + ((dot < 0 and -1 or 1) * b.q[axis] - a.q[axis]) * share
        length = length + q[axis] ^ 2
    end
    for _, axis in ipairs({ "x", "y", "z", "w" }) do
        q[axis] = q[axis] / math.sqrt(length)
    end
    return p, q
end

local function show_fall(copy)
    hold(copy)
    local words = rock.words
    local t = os.clock() - rock.ahead - DELAY
    while #words > 2 and words[2].t <= t do
        table.remove(words, 1)
    end
    local a, b = words[1], words[2]
    if not b or t <= a.t then
        set_pose(copy, a.p, a.q)
    else
        set_pose(copy, blend(a, b, math.min(1, (t - a.t) / (b.t - a.t))))
    end
end

-- ── telling it ──────────────────────────────────────────────────────────────

local function tell(api, copy)
    local now = os.clock()
    if copy.state == "placed" and copy.go:call("get_Valid") then
        rock.p, rock.q = pose_of(copy)
        if not rock.last or between(rock.p, rock.last) > STILL then
            rock.last, rock.still = rock.p, now
        end
    end
    local done = copy.state ~= "placed" or now - rock.still > STILL_SECONDS
    if now - (rock.sent or 0) >= (done and REPEAT_EVERY or SEND_EVERY) then
        rock.sent = now
        api.net.send(CHANNEL, { key = rock.key, turn = rock.turn, t = now, p = rock.p, q = rock.q, done = done or nil })
    end
end

local function hear(api, word, pid)
    local me = api.players.me()
    if type(word) ~= "table" or not me or pid == me.pid or word.key ~= rock.key or word.turn ~= rock.turn then
        return
    end
    -- the first to be heard, until the host says who it is
    rock.from = rock.from or pid
    rock.heard = rock.heard or {}
    local words = rock.heard[pid] or {}
    rock.heard[pid] = words
    if #words > 0 and word.t <= words[#words].t then
        return
    end
    words[#words + 1] = { t = word.t, p = word.p, q = word.q }
    words.ahead = math.min(words.ahead or math.huge, os.clock() - word.t)
    if #words > KEPT then
        table.remove(words, 1)
    end
end

-- Whether this game should take the rock now.
local function takes(api, copy, now, is_host)
    local p = pose_of(copy)
    local pushing = is_pushing()
    if not pushing or not rock.rest then
        rock.rest = p
    end
    rock.first = rock.first or p
    return pushing and between(p, rock.rest) > PUSHED or is_host and between(p, rock.first) > FELL
end

function M.tick(api)
    if not listening then
        listening = true
        api.net.on(CHANNEL, function(word, meta)
            hear(api, word, meta.pid)
        end)
    end
    local now, me = api.state.table("rock"):get("now"), api.players.me()
    if not now or not me then
        if rock.key then
            M.stop()
        end
        return
    end
    if now.key ~= rock.key or now.turn ~= rock.turn then
        if not now.down then
            let_go()        -- a rock that fell stays where all saw it, until it breaks
        end
        rock = { key = now.key, turn = now.turn, held = rock.held }
    end
    local copy = copy_now(now.key)
    if not copy or now.down then
        return
    end
    if now.owner then
        rock.mine, rock.from = now.owner == me.pid, now.owner
    end
    if rock.mine then
        let_go()
        tell(api, copy)
    elseif copy.state ~= "placed" or not copy.go:call("get_Valid") then
        return
    elseif rock.from then
        rock.words = rock.heard and rock.heard[rock.from]
        if rock.words and #rock.words > 0 then
            rock.ahead = rock.words.ahead
            show_fall(copy)
        end
    elseif takes(api, copy, now, me.pid == api.authority.pid()) then
        rock.mine = true
        tell(api, copy)
        log.info("[bossstrat] rock: this game moves it")
    end
end

function M.stop()
    let_go()
    rock = {}
end

return M
