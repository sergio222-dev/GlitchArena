-- Makes the objects of a fight on this game, breaks them when the host says so and takes them away:
-- the stones of scripts/mech_pillars.lua and what scripts/mech_props.lua puts around the ring.
-- api.gimmicks doesn't offer these objects, so they are made with DD2gether's own code
-- (coop/sync/gimmicks/shared.lua), the way coop/modes/gimmicks_view.lua does it. That is not part
-- of the api, so an update could break it.
--
-- A `fixed` object can't be broken, nor used by anyone unless it is `usable` too, and lets bodies through while the wolf runs
-- (table "passable") unless it `stays`, as what holds something up. The rest can be picked up, thrown and broken: DD2gether shares that for most
-- kinds, and here every game breaks its own once one of them did, and puts it where the host's lies.

local frame_queue = require("coop/core/frame_queue")
local gimmick_shared = require("coop/sync/gimmicks/shared")
local hooks = require("coop/core/hook_registry")
local solid = require("mech_solid")
local spawner = require("coop/sync/enemies/spawner")

local M = {}

local TABLES = { "pillars", "props" }
local OPTIONS = { props = { snapshot_seconds = 5 } }    -- as in scripts/mech_props.lua
local PLACE_NUMBER = "SceneSetId"     -- key_for in coop/sync/gimmicks/shared.lua
local AT_ONCE = 6               -- objects being made at the same time
local BREAK_DAMAGE = 99999      -- what DD2gether breaks an object with
local CLEAR = 3                 -- metres this player must be away for one to be solid again
local BREAK_SECONDS = 2         -- one that isn't broken after these is taken away
local LADDER = "app.Gm80_076"
local LENGTH_SECONDS = 1        -- for the game to put a ladder together
local LENGTH_OFF = 0.5          -- metres its length may differ from what was asked
local APART = 0.3               -- metres from where the host's lies that move ours there

-- Kept in _G, so F9 (which reads this file again) can still take away what the last version made.
-- scripts/mech_props.lua reads the host's.
--   copies  by serial: { serial, name, key, row, state, handle, go, gimmick, use, since, soft, at }
--           state is "waiting", "pending", "placed", "breaking", "broken", "failed" or "removed"
--           soft: whether bodies go through it now; at: the last place the host told
--   uses    the part of each fixed one that players could use, by its address
local view = _G.__bossstrat_objects or { copies = {}, uses = {}, serial = 0 }
_G.__bossstrat_objects = view

-- Using an object made away from its place can crash the game.
hooks.add("app.InteractiveObject", "canPlayerInteract(System.UInt32)", {
    name = "bossstrat_objects_no_use",
    pre = function(args, ctx)
        local uses = _G.__bossstrat_objects.uses
        ctx.block = next(uses) ~= nil and uses[sdk.to_int64(args[2])] == true
    end,
    post = function(retval, ctx)
        if ctx.block then
            ctx.block = false
            return sdk.to_ptr(0)
        end
        return retval
    end,
})

local function say(copy, text)
    log.info(string.format("[bossstrat] %s %s (%s) %s", copy.name, copy.key, copy.row.object, text))
end

local function label_of(copy)
    return "bossstrat_object:" .. copy.serial
end

local function release(copy)
    local handle = copy.handle
    copy.handle = nil
    if handle then
        handle.ii:release()
        handle.gi:release()
    end
end

local function destroy(copy, go)
    spawner.defer_native_destroy(go, copy.handle.ii, label_of(copy), copy.handle.gi)
    copy.handle, copy.go = nil, nil
end

local function fail(copy, reason)
    say(copy, "can't be made: " .. reason)
    copy.state = "failed"
    release(copy)
end

local function player_body()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    return characters and characters:call("get_ManualPlayer")
end

-- What this player carries things with, when they carry this one.
local function carrying(copy)
    local player = copy.go and player_body()
    local carry = player and player:call("get_ObjectCarry")
    local object = carry and carry:call("get_IsActive") and carry:get_field("Object")
    return object and object:get_address() == copy.go:get_address() and carry or nil
end

local function rotation(yaw)
    local player = player_body()
    local turn = player and player:call("get_Transform"):call("get_Rotation")
    if turn then
        turn.x, turn.y, turn.z, turn.w = 0, math.sin(yaw / 2), 0, math.cos(yaw / 2)
    end
    return turn
end

-- Its size in metres, for the log: PILLARS.cover in boss_wolf_settings.lua should match it.
local function size_of(go, scale)
    local mesh = go:call("getComponent(System.Type)", sdk.typeof("via.render.Mesh"))
    local box = mesh and mesh:call("get_ModelLocalAABB")
    if not box then
        return "of unknown size"
    end
    local low, high = box.minpos, box.maxpos
    return string.format("%.1f wide, %.1f high, %.1f deep", (high.x - low.x) * scale, (high.y - low.y) * scale,
        (high.z - low.z) * scale)
end

-- A ladder of the game (app.Gm80_076) is a foot, a top with a landing and as many pieces between them
-- as its length asks for, in metres. One made here comes 1 m long, and is told its length (`top`) as
-- soon as it is there. The game puts a ladder together a moment after it is made; one that was
-- already is put together again.
local function ladder_of(copy)
    return copy.go:call("getComponent(System.Type)", sdk.typeof(LADDER))
end

local function climb_height(ladder)
    return ladder:get_field("<SurfaceTop>k__BackingField").y - ladder:get_field("<SurfaceBottom>k__BackingField").y
end

local function set_length(copy)
    local ladder = ladder_of(copy)
    if not ladder then
        say(copy, "is not a ladder that can be made longer")
        return
    end
    local ready = ladder:get_field("IsSetup")
    ladder:call("set_Length(System.Int32)", copy.row.top)
    copy.length_since = os.clock()
    say(copy, string.format("is told to be %d m long, it was %s; length %s", copy.row.top,
        ready and "put together already" or "not put together yet", tostring(ladder:call("get_Length"))))
end

-- Each step goes to the log before it is taken, so that a crash points at it.
local function put_together(copy)
    if copy.state ~= "placed" or not copy.go:call("get_Valid") then
        return
    end
    local ladder = ladder_of(copy)
    for _, step in ipairs({ "setupModel", "setInfo" }) do
        say(copy, "calls " .. step)
        ladder:call(step)
    end
    say(copy, string.format("can be climbed for %.2f m after that", climb_height(ladder)))
end

local function check_length(copy)
    if not copy.length_since or os.clock() - copy.length_since < LENGTH_SECONDS then
        return
    end
    copy.length_since = nil
    local height = climb_height(ladder_of(copy))
    say(copy, string.format("can be climbed for %.2f m of %d", height, copy.row.top))
    if math.abs(height - copy.row.top) > LENGTH_OFF then
        frame_queue.post_spawn_pre(label_of(copy) .. ":length", function() put_together(copy) end)
    end
end

local function finish(copy, go)
    local scale = copy.row.scale
    copy.go, copy.state = go, "placed"
    copy.gimmick = go:call("getComponent(System.Type)", sdk.typeof("app.GimmickBase"))
    if copy.gimmick then
        copy.gimmick:call("set_IsUnbreakable", copy.row.fixed == true and not copy.row.natural)
        -- Every crate and jar comes with the same number, by which DD2gether would take one for
        -- another in the other games. Without it, it tells them apart by their place.
        if copy.gimmick:get_field(PLACE_NUMBER) ~= 0 then
            copy.gimmick:set_field(PLACE_NUMBER, 0)
        end
    end
    local use = copy.row.fixed and not (copy.row.usable or copy.row.natural) and go:call("getComponent(System.Type)", sdk.typeof("app.InteractiveObject"))
    if use then
        copy.use = use:get_address()
        view.uses[copy.use] = true
    end
    if scale ~= 1 then
        go:call("get_Transform"):call("set_LocalScale", Vector3f.new(scale, scale, scale))
    end
    if copy.row.top then
        set_length(copy)
    end
    say(copy, "stands, " .. size_of(go, scale) .. (copy.gimmick and "" or ", not a gimmick"))
end

local pump

local function post(copy)
    frame_queue.post_spawn_pre(label_of(copy), function() pump(copy) end)
end

-- Goes on until it is made, also when it is no longer wanted, to take it away then.
pump = function(copy)
    if copy.state ~= "pending" then
        return
    end
    post(copy)
    if not copy.handle then
        if copy.cancelled then
            copy.state = "removed"
            return
        end
        local row = copy.row
        local field = sdk.find_type_definition("app.GimmickID"):get_field(row.object)
        local id = field and field:get_data(nil)
        if not gimmick_shared.spawnable(id) then
            fail(copy, "the game's catalog has no " .. row.object)
            return
        end
        copy.handle = gimmick_shared.spawn_begin(id, row.x, row.y, row.z, rotation(row.yaw))
        if not copy.handle then
            fail(copy, "the making did not start")
        end
        return
    end
    local made = gimmick_shared.spawn_poll(copy.handle)
    if made == "failed" then
        fail(copy, "the game did not make it")
    elseif made ~= "pending" then
        if copy.cancelled then
            destroy(copy, made)
            copy.state = "removed"
        else
            finish(copy, made)
        end
    end
end

local function take_out(copy)
    if copy.use then
        view.uses[copy.use] = nil
    end
    if copy.state == "pending" then
        copy.cancelled = true
        return
    elseif copy.go and copy.go:call("get_Valid") then
        local carry = carrying(copy)
        if carry then
            carry:call("dropObject")    -- the game must not hold something that is taken away
        end
        destroy(copy, copy.go)
    else
        release(copy)
    end
    copy.state = "removed"
end

local function start_breaking(copy)
    copy.state, copy.since = "breaking", os.clock()
    if copy.gimmick and copy.gimmick:call("get_CompHitCtrl") then
        copy.gimmick:call("set_IsUnbreakable", false)
        gimmick_shared.enqueue_direct_damage(copy.gimmick, BREAK_DAMAGE)
    end
end

local function is_broken(copy)
    return not copy.go:call("get_Valid") or copy.gimmick ~= nil and copy.gimmick:call("get_IsBroken") == true
end

local function check_broken(copy)
    if is_broken(copy) then
        copy.state = "broken"       -- what is left of it stays until the fight ends
        say(copy, "broke")
    elseif os.clock() - copy.since > BREAK_SECONDS then
        say(copy, "did not break: it is taken away")
        take_out(copy)
        copy.state = "broken"
    end
end

-- Whether this player is where the object would close on them.
local function is_inside(api, copy)
    local me = api.players.me()
    return me and me.pos and (me.pos.x - copy.row.x) ^ 2 + (me.pos.z - copy.row.z) ^ 2 < CLEAR ^ 2
end

local function set_soft(api, copy, soft)
    if (copy.soft == true) == soft or not soft and is_inside(api, copy) then
        return
    end
    copy.soft = soft
    local parts = solid.set(copy.go, not soft)
    say(copy, string.format("%s (%d parts)", soft and "lets bodies through" or "is solid again", parts))
end

-- One whose row says `natural` is left to the game: its weight, what pushes it and what breaks it.
local function follow_natural(copy)
    if is_broken(copy) then
        copy.state = "broken"
        say(copy, "broke by itself")
    elseif copy.row.broken then
        start_breaking(copy)
    end
end

local function follow_fixed(api, copy, soft)
    if not copy.go:call("get_Valid") then
        say(copy, "went with the area")
        take_out(copy)      -- and it is made again
    elseif copy.row.broken then
        start_breaking(copy)
    else
        check_length(copy)
        set_soft(api, copy, soft and not copy.row.stays)
    end
end

-- Where the host's lies, once it stopped moving.
local function settle(copy)
    local at = copy.row.at
    if not at or copy.at and copy.at.x == at.x and copy.at.y == at.y and copy.at.z == at.z then
        return
    end
    copy.at = at
    local transform = copy.go:call("get_Transform")
    local world, place = transform:call("get_UniversalPosition"), transform:call("get_Position")
    local dx, dy, dz = at.x - world.x, at.y - world.y, at.z - world.z
    if dx * dx + dy * dy + dz * dz > APART * APART then
        place.x, place.y, place.z = place.x + dx, place.y + dy, place.z + dz
        transform:call("set_Position", place)
    end
end

local function follow_loose(api, copy)
    local host = api.authority.pid()
    local me = api.players.me()
    local is_host = me ~= nil and me.pid == host
    if is_broken(copy) then
        copy.state = "broken"
        say(copy, "broke here")
        if not is_host and not copy.row.broken then
            api.mailbox.send(host, "prop_broke", { key = copy.key })
        end
    elseif not carrying(copy) then
        if copy.row.broken then
            start_breaking(copy)
        elseif not is_host then
            settle(copy)
        end
    end
end

local function follow(api, copy, soft)
    if copy.state == "breaking" then
        check_broken(copy)
    elseif copy.state == "placed" and copy.row.natural then
        follow_natural(copy)
    elseif copy.state == "placed" and copy.row.fixed then
        follow_fixed(api, copy, soft)
    elseif copy.state == "placed" then
        follow_loose(api, copy)
    end
end

-- Whether what was made for `old` no longer serves for `row`: another fight's, or one put back.
local function is_other(old, row)
    return row == nil or row.x ~= old.x or row.z ~= old.z or old.broken and not row.broken
end

-- Starts a few at a time, in the order they were asked for.
local function advance()
    local making, waiting = 0, {}
    for _, copy in pairs(view.copies) do
        if copy.state == "pending" then
            making = making + 1
        elseif copy.state == "waiting" then
            waiting[#waiting + 1] = copy
        end
    end
    table.sort(waiting, function(a, b) return a.serial < b.serial end)
    for n = 1, math.min(#waiting, AT_ONCE - making) do
        waiting[n].state = "pending"
        post(waiting[n])
    end
end

function M.tick(api)
    local soft = api.state.table("passable"):get("now") ~= nil
    local rows, have = {}, {}
    for _, name in ipairs(TABLES) do
        for key, row in api.state.table(name, OPTIONS[name]):each() do
            rows[name .. " " .. key] = { name = name, key = key, row = row }
        end
    end
    for serial, copy in pairs(view.copies) do
        local wanted = rows[copy.name .. " " .. copy.key]
        if copy.state == "removed" then
            view.copies[serial] = nil
        elseif copy.cancelled then
            post(copy)
        elseif is_other(copy.row, wanted and wanted.row) then
            take_out(copy)
        else
            have[copy.name .. " " .. copy.key], copy.row = true, wanted.row
            follow(api, copy, soft)
        end
    end
    for id, wanted in pairs(rows) do
        if not have[id] and not wanted.row.broken then
            view.serial = view.serial + 1
            view.copies[view.serial] = {
                serial = view.serial, name = wanted.name, key = wanted.key, row = wanted.row, state = "waiting",
            }
        end
    end
    advance()
end

function M.stop()
    for _, copy in pairs(view.copies) do
        take_out(copy)
    end
end

return M
