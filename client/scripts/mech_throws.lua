-- What the objects of the ring take from the boss: for each kind, a share of its HP and of what
-- staggers it (settings.PROPS.HITS), which scripts/mech_props.lua shares in the table "throws".
-- For any other object the game's damage, made for bosses with far more HP than ours, is brought
-- down to ours, and its stagger has a limit. Every game works out its own player's hits, so this
-- runs on all of them.

local hooks = require("coop/core/hook_registry")
local look = require("coop/forge/look")

local M = {}

local HIT = "app.HitController"
local ORDER = 8         -- after DD2gether's own changes (5), before a guest's game sends it to the host (10)
local BIG = 0.05        -- share of the boss's HP; a hit over it that no object did goes to the log

local now               -- { enemy, factor, hp, stagger, hits, group } while a fight lasts, or nil
local limits = {}       -- the count that staggers each enemy, by its id; false when it can't be read

local function has_gimmick(object)
    return object ~= nil and object:call("get_Valid")
        and object:call("getComponent(System.Type)", sdk.typeof("app.GimmickBase")) ~= nil
end

-- The object of the game that did this hit, or nil. A barrel's blast may come from the barrel or
-- from what it leaves, whose hits still belong to it.
local function object_of(info)
    local direct = info["<AttackGameObject>k__BackingField"]
    if has_gimmick(direct) then
        return direct
    end
    local owner = info["<AttackOwnerObject>k__BackingField"]
    return has_gimmick(owner) and owner or nil
end

local function name_of(object)
    return object and object:call("get_Valid") and object:call("get_Name") or "nothing"
end

-- The shares of this kind of object, or nil when it has none of its own.
local function shares_of(object)
    return now.hits[string.lower(name_of(object))]
end

local function change(info)
    local object, damage = object_of(info), info.Damage
    if object and damage > 0 then
        local shares = shares_of(object)
        info.Damage = shares and shares.damage * now.hp or damage * now.factor
        log.info(string.format("[bossstrat] throws: %s takes %.0f, was %.0f", name_of(object), info.Damage, damage))
    elseif damage > now.hp * BIG then
        log.info(string.format("[bossstrat] throws: a hit of %.0f by %s, of %s", damage,
            name_of(info["<AttackGameObject>k__BackingField"]), name_of(info["<AttackOwnerObject>k__BackingField"])))
    end
end

-- The least that staggers the body as a whole, its part 0 (dev_stagger.lua reads them all).
local function read_limit(hit)
    local list, least = hit:get_field("RegionData"), nil
    for index = 0, list:get_Count() - 1 do
        local part = list[index]
        if part:get_field("<RegionNo>k__BackingField") == 0 then
            local levels = part:get_field("DamageReactionThreshold"):get_field("PerChar"):get_field("Lean")
            for level = 0, levels:get_Count() - 1 do
                local value = levels[level] and levels[level].m_value
                if value and value > 0 and (not least or value < least) then
                    least = value
                end
            end
        end
    end
    return least or error("part 0 has none", 0)
end

local function limit_of(hit)
    local limit = limits[now.enemy]
    if limit == nil then
        local ok, found = pcall(read_limit, hit)
        limit = ok and found or false
        limits[now.enemy] = limit
        if not ok then
            log.info("[bossstrat] throws: no stagger limit for " .. now.enemy .. ": " .. tostring(found))
        end
    end
    return limit
end

local function change_stagger(info, hit)
    local force = info.DamageReaction
    local object = force > 0 and object_of(info)
    local limit = object and limit_of(hit)
    if limit then
        local shares = shares_of(object)
        -- a group's boss holds out that much longer (common.flinch), against these too
        local alone = limit / now.group
        info.DamageReaction = shares and shares.stagger * alone or math.min(force, alone * now.stagger)
        log.info(string.format("[bossstrat] throws: %s staggers %.0f of %.0f, was %.0f", name_of(object),
            info.DamageReaction, limit, force))
    end
end

-- Runs `act` with each hit on the boss once the game has worked out that part of it.
local function on_boss_hit(method, name, act)
    hooks.add(HIT, method .. "(app.HitController.DamageInfo)", {
        name = name,
        order = ORDER,
        pre = function(args, ctx)
            ctx.info, ctx.hit = nil, nil
            local hit = now and sdk.to_managed_object(args[2])
            local body = hit and hit:get_field("<CachedCharacter>k__BackingField")
            local definition = body and look.definition(body)
            if definition and definition.id == now.enemy then
                ctx.info, ctx.hit = sdk.to_managed_object(args[3]), hit
            end
        end,
        post = function(retval, ctx)
            local info, hit = ctx.info, ctx.hit
            ctx.info, ctx.hit = nil, nil
            if info and now then
                act(info, hit)
            end
            return retval
        end,
    })
end

on_boss_hit("calcDamageValue", "bossstrat_throws", change)
on_boss_hit("calcDamageReaction", "bossstrat_throws_stagger", change_stagger)

function M.tick(api)
    now = api.state.table("throws"):get("now")
end

function M.stop()
    now = nil
end

return M
