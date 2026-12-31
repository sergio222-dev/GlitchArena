-- What the objects of the ring take from the boss: for each kind, a share of its HP and of what
-- staggers it, or a sure knockdown (settings.PROPS.HITS), which scripts/mech_props.lua shares in the table "throws".
-- For any other object the game's damage, made for bosses with far more HP than ours, is brought
-- down to ours, and its stagger has a limit. Every game works out its own player's hits, so this
-- runs on all of them.

local hooks = require("coop/core/hook_registry")
local look = require("coop/forge/look")

local M = {}

local HIT = "app.HitController"
local ORDER = 8         -- after DD2gether's own changes (5), before a guest's game sends it to the host (10)
local OVER = 1.01       -- times the limit, to be past it
local BIG = 0.05        -- share of the boss's HP; a hit over it that no object did goes to the log

local now               -- { enemy, factor, hp, stagger, hits, group } while a fight lasts, or nil
local rock_counts = false  -- whether this game's own blow of a tower's rock is the one that counts
local spent = {}        -- the addresses of the objects of one blow that gave it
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
        if shares and shares.knockdown and (spent[object:get_address()] or not rock_counts) then
            info.Damage = 0.0
            return
        end
        info.Damage = shares and shares.damage * now.hp or damage * now.factor
        log.info(string.format("[bossstrat] throws: %s takes %.0f, was %.0f", name_of(object), info.Damage, damage))
    elseif damage > now.hp * BIG then
        log.info(string.format("[bossstrat] throws: a hit of %.0f by %s, of %s", damage,
            name_of(info["<AttackGameObject>k__BackingField"]), name_of(info["<AttackOwnerObject>k__BackingField"])))
    end
end

-- The limits of the body as a whole, its part 0, for "Lean" (stagger) or "Blown" (knockdown), by level
-- (dev_stagger.lua reads them all).
local function read_levels(hit, kind)
    local list, found = hit:get_field("RegionData"), {}
    for index = 0, list:get_Count() - 1 do
        local part = list[index]
        if part:get_field("<RegionNo>k__BackingField") == 0 then
            local levels = part:get_field("DamageReactionThreshold"):get_field("PerChar"):get_field(kind)
            for level = 0, levels:get_Count() - 1 do
                local value = levels[level] and levels[level].m_value
                if value and value > 0 then
                    found[#found + 1] = value
                end
            end
        end
    end
    return #found > 0 and found or error("part 0 has none", 0)
end

local function read_limit(hit)
    return math.min(table.unpack(read_levels(hit, "Lean")))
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

-- Enough to pass the knockdown limit in one blow, whatever the group's size. The game does the rest.
local function knock_down(info, hit, object)
    if spent[object:get_address()] or not rock_counts then
        info.DamageReaction = 0.0
        return
    end
    spent[object:get_address()] = true
    local ok, levels = pcall(read_levels, hit, "Blown")
    if not ok then
        log.info("[bossstrat] throws: no knockdown limit for " .. now.enemy .. ": " .. tostring(levels))
        return
    end
    local force = info.DamageReaction
    info.DamageReaction = math.max(table.unpack(levels)) * OVER
    log.info(string.format("[bossstrat] throws: %s knocks down with %.0f, was %.0f", name_of(object),
        info.DamageReaction, force))
end

local function change_stagger(info, hit)
    local force = info.DamageReaction
    local object = force > 0 and object_of(info)
    local own = object and shares_of(object)
    if own and own.knockdown then
        knock_down(info, hit, object)
        return
    end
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
    if not now then
        spent = {}
    end
    -- only where the boss's real body is and the rock's own fall too (scripts/mech_tower.lua)
    local rock, me = api.state.table("rock"):get("now"), api.players.me()
    rock_counts = rock ~= nil and me ~= nil and rock.owner == me.pid and me.pid == api.authority.pid()
end

function M.stop()
    now, spent = nil, {}
end

return M
