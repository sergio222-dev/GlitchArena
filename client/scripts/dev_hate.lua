-- For testing: F3 shows how much hate the game itself has the boss hold against each player,
-- and F3 again hides it. It only reads. The game keeps that hate in three parts: "now" (goes
-- away with time), "kept" and "near" (from the distance). The panel also tells whom the boss
-- is really after: the most hated, but for the hunt (scripts/mech_enmity.lua). The log gets a
-- line a second, with the HP the boss lost since the line before. Only the host's game moves
-- the boss, so the numbers of another player's game would mean nothing. Below, the panel has
-- the boss's stagger (dev_stagger.lua).

local enmity = require("mech_enmity")
local stagger = require("dev_stagger")
local lookup = require("coop/sync/enemies/lookup")

local M = {}

local F3 = 0x72
local WINDOW = "hate"
local LOOK_SECONDS = 0.25
local LOG_SECONDS = 1

local on, down = false, false
local next_look, next_log = 0, 0
local last_hp       -- the boss's HP in the last line of the log

local function same(a, b)
    return a ~= nil and b ~= nil and a:get_address() == b:get_address()
end

local function find_boss(api)
    local now = api.state.table("enmity"):get("now")
    local number = now and now.boss and tonumber(now.boss:sub(2))
    local boss = number and lookup.get_chara_for_sid(number)
    return boss and boss:call("get_Valid") and boss or nil
end

-- Nothing that can fail goes between the lock and the unlock: the game would wait for ever.
local function calculators_of(hate)
    local lock, list = hate:get_field("_HateCalculatorsReadWriteLock"), hate:get_field("_HateCalculators")
    if not (lock and list) then
        return {}
    end
    local found = {}
    lock:call("readLock")
    local ok, why = pcall(function()
        for index = 0, list:call("get_Count") - 1 do
            found[#found + 1] = list:call("get_Item", index)
        end
    end)
    lock:call("readUnlock")
    if not ok then
        error(why, 0)
    end
    return found
end

local function name_of(chara, bodies)
    for name, body in pairs(bodies) do
        if same(body, chara) then
            return name
        end
    end
    return chara:call("get_GameObject"):call("get_Name")
end

local function player_bodies(api)
    local bodies = {}
    for _, player in ipairs(api.players.all()) do
        local name = player.me and "YOU" or player.name or player.steam_name or player.pid
        bodies[name] = enmity.body_of(api, player.pid)
    end
    return bodies
end

local function place(chara)
    return chara:call("get_Transform"):call("get_Position")
end

-- Everyone the boss holds hate against, the most hated first, or nil and why not.
local function read_hate(boss, bodies)
    local hate = boss:call("get_HateSystem")
    if not hate then
        return nil, "the boss has no hate system"
    end
    local rows, here = {}, place(boss)
    for _, calculator in ipairs(calculators_of(hate)) do
        local target = calculator:get_field("_Enable") and calculator:get_field("_TargetCharacter")
        if target and target:call("get_Valid") then
            local now = calculator:call("get_TargetHateValue_Temp")
            local kept = calculator:call("get_TargetHateValue_NotForget")
            local near = calculator:call("get_TargetHateValue_Distance")
            rows[#rows + 1] = { name = name_of(target, bodies), now = now, kept = kept, near = near,
                total = now + kept + near, metres = (place(target) - here):length() }
        end
    end
    table.sort(rows, function(a, b) return a.total > b.total end)
    return rows
end

local function after(boss, bodies)
    local enemy = boss:get_field("EnemyCtrl")
    local body = enemy and enemy:get_field("Ch2")
    local control = body and body:get_field("_TargetController")
    local target = control and control:get_field("_AITarget")
    local chara = target and target:call("get_Character")
    return chara and chara:call("get_Valid") and name_of(chara, bodies) or "nobody"
end

local function show(api, lines)
    local content = { anchor = "left", input = "none", frame = false,
        { kind = "text", text = "HATE OF THE BOSS (F3)", color = api.hud.YELLOW } }
    for _, line in ipairs(lines) do
        content[#content + 1] = { kind = "text", text = line }
    end
    api.ui.show(WINDOW, content)
end

local function describe(row)
    return string.format("%s: %.1f = now %.1f + kept %.1f + near %.1f, at %.0f m",
        row.name, row.total, row.now, row.kept, row.near, row.metres)
end

local function look(api)
    if not api.authority.is_me() then
        show(api, { "Only the host can see it" })
        return
    end
    local boss = find_boss(api)
    if not boss then
        last_hp = nil
        show(api, { "No boss yet" })
        return
    end
    local bodies = player_bodies(api)
    local rows, why = read_hate(boss, bodies)
    if not rows then
        show(api, { why })
        return
    end
    local target = after(boss, bodies)
    local lines = {}
    for index, row in ipairs(rows) do
        lines[index] = describe(row)
    end
    if #lines == 0 then
        lines[1] = "It hates nobody"
    end
    if os.clock() >= next_log then
        next_log = os.clock() + LOG_SECONDS
        local hp = boss:call("get_Hp")
        api.log.info(string.format("hate: boss lost %.0f HP, after %s | %s", (last_hp or hp) - hp, target,
            table.concat(lines, " | ")))
        last_hp = hp
    end
    lines[#lines + 1] = "Really after: " .. target
    for _, line in ipairs(stagger.lines()) do
        lines[#lines + 1] = line
    end
    show(api, lines)
end

function M.tick(api)
    local pressed = reframework:is_key_down(F3)
    if pressed and not down then
        on = not on
        next_look, next_log, last_hp = 0, 0, nil
        stagger.reset()
        api.log.info("hate: panel " .. (on and "on" or "off"))
        if not on then
            api.ui.hide(WINDOW)
        end
    end
    down = pressed
    if on then
        stagger.watch(api, api.authority.is_me() and find_boss(api) or nil)
    end
    if not on or os.clock() < next_look then
        return
    end
    next_look = os.clock() + LOOK_SECONDS
    local ok, failure = pcall(look, api)
    if not ok then
        on = false
        stagger.reset()
        api.ui.hide(WINDOW)
        api.log.info("hate: could not read it, panel off: " .. tostring(failure))
    end
end

function M.stop(api)
    on = false
    stagger.reset()
    api.ui.hide(WINDOW)
end

return M
