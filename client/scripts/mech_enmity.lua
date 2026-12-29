-- This game's half of the enmity (scripts/mech_enmity.lua): when it is the one that moves the
-- boss, it makes the boss go for the player the host chose, and it shows every player who
-- that is.

local access = require("coop/sync/puppet_bodies/access")
local frame_queue = require("coop/core/frame_queue")
local hooks = require("coop/core/hook_registry")
local lookup = require("coop/sync/enemies/lookup")

local M = {}

local WINDOW = "enmity"
local TARGET_ORDER = 20     -- after DD2gether's own, which passes over the downed

local now       -- what the host shares: { boss, target }, or nil
local body      -- the chosen player's body in this game, or nil

local function own_player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    return player and player:call("get_Valid") and player or nil
end

-- An enemy's name in what the games tell each other, or nil.
local function key_of(chara)
    local number = lookup.get_sid_for_chara(chara)
    return number and string.format("e%d", number) or nil
end

local function same(a, b)
    return a ~= nil and b ~= nil and a:get_address() == b:get_address()
end

-- ── the target ──────────────────────────────────────────────────────────────

local function body_of(api, pid)
    local player = pid and api.players.get(pid)
    if not player then
        return nil
    end
    if player.me then
        return own_player()
    end
    for _, other in ipairs(access.party_puppets()) do
        if other.cid == player.cid and other.pi == 0 then
            return other.chara:call("get_Valid") and other.chara or nil
        end
    end
end

M.body_of = body_of      -- dev_dye.lua uses it too

-- Whether this game moves that enemy: a copy of one that another game moves takes
-- its target from there.
local function moved_here(enemy)
    local shared = package.loaded["coop/sync/enemies/shared"]
    return not (shared and shared.chara_addr_to_sid[tostring(enemy:get_address())])
end

local function is_player(object)
    local player = own_player()
    if player and same(player:call("get_GameObject"), object) then
        return true
    end
    for _, other in ipairs(access.party_puppets()) do
        if other.pi == 0 and same(other.chara:call("get_GameObject"), object) then
            return true
        end
    end
    return false
end

-- Makes an enemy that is already after another player take its target again.
local function look_again(control, target)
    local current = control:get_field("_AITarget")
    local chara = current and current:call("get_Character")
    if not chara or same(chara, target) or not is_player(chara:call("get_GameObject")) then
        return
    end
    frame_queue.post_late("bossstrat:enmity:" .. tostring(control:get_address()), function()
        local owner = control:get_field("_Chara")
        local kind = tonumber(control:get_field("_TargetType"))
        if kind and owner and owner:call("get_Valid") then
            control:call("setTarget(app.TargetController.TargetTypeEnum)", kind)
        end
    end)
end

hooks.add("app.TargetController",
    "setTypeTarget(app.TargetController.TargetTypeEnum, via.GameObject, via.vec3)", {
    name = "bossstrat_enmity_target",
    order = TARGET_ORDER,
    pre = function(args)
        if not body then
            return
        end
        local control, object = sdk.to_managed_object(args[2]), sdk.to_managed_object(args[4])
        local owner = control and control:get_field("_Chara")
        if not (object and owner and owner:get_field("EnemyCtrl")) then
            return
        end
        local target = body
        if not (moved_here(owner) and key_of(owner) == now.boss and target:call("get_Valid")
                and is_player(object)) then
            return
        end
        local wanted = target:call("get_GameObject")
        if not same(object, wanted) then
            args[4] = sdk.to_ptr(wanted:get_address())
            local pos, at = sdk.to_valuetype(args[5], "via.vec3"), target:call("get_Transform"):call("get_Position")
            if pos then
                pos.x, pos.y, pos.z = at.x, at.y, at.z
            end
        end
        look_again(control, target)
    end,
})

-- ── every frame ─────────────────────────────────────────────────────────────

local function show(api)
    local pid = now and now.target
    local player = pid and api.players.count() > 1 and api.players.get(pid)
    if not player then
        api.ui.hide(WINDOW)
        return
    end
    api.ui.show(WINDOW, {
        anchor = "top_right", input = "none", frame = false,
        { kind = "text", text = "Boss target: " .. (player.me and "YOU" or player.name or player.steam_name or "?"),
            color = player.me and api.hud.RED or api.hud.WHITE },
    })
end

function M.tick(api)
    now = api.state.table("enmity"):get("now")
    body = now and body_of(api, now.target)
    show(api)
end

function M.stop(api)
    now, body = nil, nil
    api.ui.hide(WINDOW)
end

return M
