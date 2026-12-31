-- The Alpha Wolf's shield (the piece on its left flank in enemies/alpha_wolf.json):
-- hits from whoever stands on that side do nothing. The game has no shield setting for
-- an enemy, so this makes the hit land on iron, without damage, stagger or ailments,
-- and a weapon bounces off with the game's own animation. Arrows and spells are
-- stopped too, by where their caster stands, but whoever sent them doesn't bounce.
-- What the monoliths' dogs stop (mech_monolith.lua) goes the same way.
-- Every game works out its own player's hits, so this runs on all of them.
--
-- To take the shield out, delete its line in is_blocked.

local frame_queue = require("coop/core/frame_queue")
local hooks = require("coop/core/hook_registry")
local look = require("coop/forge/look")
local monolith = require("mech_monolith")
local safe_state = require("coop/core/safe_state")

local M = {}

local ENEMY = "alpha_wolf"
local SIDE = 1              -- 1 is its left, -1 its right: change it when the shield moves
local ROCK = "gm80_019_01"  -- the one thing that no shield stops
local HALF_ANGLE = 60       -- degrees it covers to each side of straight out from the flank

local BOUNCE = "RepelledM"  -- also RepelledS and RepelledL: a shorter and a longer one
local PRIORITY = 10
local BOUNCE_SECONDS = 1    -- at most one this often, for attacks that hit many times

local DAMAGE_INFO = "app.HitController.DamageInfo"
local ORDER = 8             -- after the damage is known, before a guest's game sends it to the host
local WINDOW = "blocked"
local SHOW_SECONDS = 0.8

local shown_until
local blocked           -- the last hit stopped since the last tick: { weapon, what }
local next_bounce = 0
local iron, bare        -- the game's numbers for these materials

-- Whether something at `at` is on the shield's side of a body at `body`. `side` is
-- the direction to the body's left.
function M.covers(body, side, at)
    local dx, dz = at.x - body.x, at.z - body.z
    local lengths = math.sqrt(dx * dx + dz * dz) * math.sqrt(side.x * side.x + side.z * side.z)
    if lengths < 0.01 then
        return false
    end
    return SIDE * (dx * side.x + dz * side.z) / lengths >= math.cos(math.rad(HALF_ANGLE))
end

local function own_player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    return player and player:call("get_Valid") and player or nil
end

-- The rock that falls off a pillar comes from above.
local function is_rock(info)
    local object = info["<AttackGameObject>k__BackingField"]
    return object ~= nil and object:call("get_Valid") and string.lower(object:call("get_Name")) == ROCK
end

local function is_blocked(hit, info)
    if is_rock(info) then
        return false
    end
    local body = hit:get_field("<CachedCharacter>k__BackingField")
    local definition = body and look.definition(body)
    if not definition then
        return false
    end
    local attacker = info["<AttackOwnerObject>k__BackingField"]
    if not (attacker and attacker:call("get_Valid")) then
        return false
    end
    local transform = body:call("get_Transform")
    local at, from = transform:call("get_Position"), attacker:call("get_Transform"):call("get_Position")
    return definition.id == ENEMY and M.covers(at, transform:call("get_AxisX"), from)
        or monolith.stops(definition.id, from, at)
end

local function material(kind, name)
    return sdk.find_type_definition("app.IntermediateRegionParam." .. kind .. "SurfaceMaterialEnum")
        :get_field(name):get_data(nil)
end

-- What it hits gives the sparks and the sound.
local function land_on_iron(info)
    iron, bare = iron or material("Main", "Iron"), bare or material("Sub", "None")
    info.MainSurfaceMaterial, info.SubSurfaceMaterial = iron, bare
end

local function drop_ailments(info)
    local status = info.StatusConditionAtk
    local list = status and status.AccumulationList
    if list then
        list:call("Clear")
    end
end

-- Keeps what to do about a hit of this game's own player.
local function note(info)
    local player, attacker = own_player(), info["<AttackOwnerObject>k__BackingField"]
    if not player or player:call("get_GameObject"):get_address() ~= attacker:get_address() then
        return
    end
    local hit = info["<AttackHitController>k__BackingField"]
    local shell = hit and hit["<CachedShell>k__BackingField"]
    blocked = {
        weapon = shell == nil,
        what = shell and "an arrow or spell, " .. tostring(shell["<ShellParamId>k__BackingField"]) or "a weapon",
    }
end

hooks.add("app.HitController", "calcDamageValue(" .. DAMAGE_INFO .. ")", {
    name = "bossstrat_shield_side_damage",
    order = ORDER,
    pre = function(args, ctx)
        ctx.info = nil
        local hit, info = sdk.to_managed_object(args[2]), sdk.to_managed_object(args[3])
        if hit and info and is_blocked(hit, info) then
            ctx.info = info
            land_on_iron(info)
            drop_ailments(info)
        end
    end,
    post = function(retval, ctx)
        local info = ctx.info
        ctx.info = nil
        if info then
            info.Damage = 0.0
            note(info)
        end
        return retval
    end,
})

hooks.add("app.HitController", "calcDamageReaction(" .. DAMAGE_INFO .. ")", {
    name = "bossstrat_shield_side_reaction",
    order = ORDER,
    pre = function(args, ctx)
        ctx.hit, ctx.info = args[2], args[3]
    end,
    post = function(retval, ctx)
        local hit = ctx.hit and sdk.to_managed_object(ctx.hit)
        local info = ctx.info and sdk.to_managed_object(ctx.info)
        ctx.hit, ctx.info = nil, nil
        if hit and info and is_blocked(hit, info) then
            info.DamageReaction = 0.0
        end
        return retval
    end,
})

local function bounce()
    -- late in the frame, when the game's characters are done updating
    frame_queue.post_late("bossstrat:bounce", function()
        local player = own_player()
        if player and safe_state.safe_to_write() and not player:call("get_IsDead") then
            player:call("get_ActionManager"):call("requestActionCore", PRIORITY, BOUNCE, 0)
        end
    end)
end

function M.tick(api)
    local now = os.clock()
    if blocked then
        local me = api.players.me()
        -- in the air or while climbing the wolf it would throw the player off
        if blocked.weapon and me and me.grounded and now >= next_bounce then
            next_bounce = now + BOUNCE_SECONDS
            bounce()
        end
        if not shown_until then
            api.log.info("blocked: " .. blocked.what)
            api.ui.show(WINDOW, {
                anchor = "bottom", input = "none", frame = false,
                { kind = "text", text = "Blocked", color = api.hud.RED },
            })
        end
        blocked, shown_until = nil, now + SHOW_SECONDS
    elseif shown_until and now >= shown_until then
        shown_until = nil
        api.ui.hide(WINDOW)
    end
end

return M
