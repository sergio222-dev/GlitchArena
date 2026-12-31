-- Whom the rock pushed off a pillar comes down on (mech_tower.lua), and the blow it gives the boss when a
-- guest's game moved it, as that game's own blow never gets to the host: the share of settings.PROPS.HITS
-- and a knockdown the game's own way. It fills the count of dev_stagger.lua up to its limit, and only if the
-- game says that it passes does the boss fall, and the game chooses how. The steps are DD2gether's for the
-- blows of its guests (coop/sync/enemies/shared.lua). Runs on the host only.

local common = require("core_common")
local frame_queue = require("coop/core/frame_queue")
local settings = require("core_settings")

local M = {}

-- How high and how wide to each side those it falls on are, in metres.
local MAN = { tall = 1.8, wide = 0.4 }
local BOSS = { tall = 2.2, wide = 1.5 }
local SLOWS = 0.3               -- seconds

local HIT_INFO = "app.HitController.DamageInfo"
local BODY = 0                  -- the number of the body as a whole, among its parts
local KNOCKDOWN = 6             -- app.AttackUserData.DamageTypeEnum, as DD2gether's
local FALL = "LargeBlownDown"   -- for when the game chooses none

local last_info                 -- the game goes on reading the last one, so it is kept until the next

-- The limit of the knockdown count of the body as a whole at the level it is at now.
local function limit_of(hit)
    local list = hit:get_field("RegionData")
    for index = 0, list:get_Count() - 1 do
        local part = list[index]
        if part:get_field("<RegionNo>k__BackingField") == BODY then
            local levels = part:get_field("DamageReactionThreshold"):get_field("PerChar"):get_field("Blown")
            local level = levels[part:get_field("<ReactionBlownLevel>k__BackingField")]
            local value = level and level.m_value
            return value and value > 0 and value or error("it has no knockdown limit", 0)
        end
    end
    error("it has no part " .. BODY, 0)
end

local function blow_info(hit, force)
    local info = sdk.create_instance(HIT_INFO):add_ref()
    if last_info then
        last_info:release()
    end
    last_info = info
    for name, value in pairs({
        DamageReaction = force, DamageRate = 1.0, DamageRateReaction = 1.0, LeanReactionRate = 1.0,
        BlownReactionRate = 1.0, IsBlowAttack = true, RegionNo = BODY, DamageType = KNOCKDOWN,
        DamageActType = KNOCKDOWN, OverThresholdType = 0, DmgReactionLv = 1, OverwriteBlownType = -1,
        ["<DamageHitController>k__BackingField"] = hit, ["<AttackOwnerHitController>k__BackingField"] = hit,
    }) do
        info:set_field(name, value)
    end
    return info
end

-- Returns what happened, in words.
local function knock_down(chara, hit)
    local reaction = chara:get_field("DmgReaction") or error("it has no reactions", 0)
    local limit = limit_of(hit) * 1.0
    local before = hit:call("getDmgReactionBlownPoint", BODY)
    local info = blow_info(hit, limit)
    hit:call("setDmgReactionBlownPoint", limit, BODY)
    if hit:call("checkReactionThresholdPass(app.HitController.DamageInfo, System.Boolean)", info, true) ~= true then
        hit:call("setDmgReactionBlownPoint", before * 1.0, BODY)
        return string.format("no fall: with its count at %.0f the game says it does not pass", limit)
    end
    -- as after any fall of the game: left full, the next blow would knock it down again
    hit:call("setDmgReactionBlownPoint", 0.0, BODY)
    hit:call("setDmgReactionLeanPoint", 0.0, BODY)
    reaction:call("set_DamageInfo", info)
    reaction:call("selectDamageActionBlown")
    local chosen = reaction:call("get_SelectedActionName")
    local name = chosen and tostring(chosen) or ""
    if name == "" then
        name = FALL
    end
    reaction:call("requestDamagePriorityAction(System.String, System.Int32, System.Nullable`1<via.vec3>)",
        sdk.create_managed_string(name), 0, Vector3f.new(0, 0, 0))
    return "knocked down, it does " .. name
end

local function hurt(hit, damage)
    local info = sdk.create_instance(HIT_INFO)
    info.Damage = damage
    info.IsDirectDamage = true
    info["<DamageHitController>k__BackingField"] = hit
    hit:call("updateDamageHp(app.HitController.DamageInfo, System.Single, System.Boolean)", info, damage, false)
end

-- Late in the frame, when the game's characters are done updating. It never kills by itself, as a boss that
-- dies of this may not finish its death: it leaves 1 HP, and the game's own damage for the fall does the rest.
function M.strike(api, id, boss, rules)
    local damage = settings.PROPS.HITS[string.lower(rules.OBJECT)].damage * common.boss_hp(boss)
    frame_queue.post_late("bossstrat:rock", function()
        local _, chara = common.boss_position(id)
        if not chara or chara:call("get_IsDead") then
            return
        end
        local hit = chara:call("get_Hit")
        local before = hit:call("get_Hp")
        hurt(hit, math.max(0, math.min(damage, before - 1)) * 1.0)
        local ok, fall = pcall(knock_down, chara, hit)
        api.log.info(string.format("rock: the boss goes from %.0f to %.0f HP; %s", before, hit:call("get_Hp"),
            ok and fall or "it could not be knocked down: " .. tostring(fall)))
    end)
end

-- For M.follow: a rock that was not looked at yet.
function M.new()
    return { struck = {}, seconds = 0 }
end

-- Whether the rock comes down on something `tall` metres high whose middle is at `pos`, `wide` metres to each
-- side. Whoever stands beside it, as the one who pushed it, is not under it.
local function is_under(centre, size, pos, tall, wide)
    local away = math.sqrt((pos.x - centre.x) ^ 2 + (pos.z - centre.z) ^ 2)
    return away <= size + wide and centre.y - size <= pos.y + tall and centre.y >= pos.y + tall / 2
end

-- Every frame. `rock`: from M.new. `centre`: { x, y, z } of its middle, `size` its radius. `id`: the boss's, and
-- `rules` the ROCK of its settings. Each one is told once. Returns whether it touches the boss for the first time now.
function M.follow(api, rock, centre, size, dt, id, rules)
    local last = rock.last
    rock.last = { x = centre.x, y = centre.y, z = centre.z }
    rock.seconds = rock.seconds + dt
    if not last or dt <= 0 then
        return false
    end
    if (last.y - centre.y) / dt >= rules.speed then
        rock.fast_until = rock.seconds + SLOWS      -- what it lands on slows it before we see it there
    end
    if rock.seconds > (rock.fast_until or 0) then
        return false
    end
    for _, player in ipairs(common.standing_players(api)) do
        if not rock.struck[player.pid] and is_under(centre, size, player.pos, MAN.tall, MAN.wide) then
            rock.struck[player.pid] = true
            api.log.info("rock: it comes down on " .. player.pid)
        end
    end
    local pos, chara = nil, nil
    if id and not rock.struck.boss then
        pos, chara = common.boss_position(id)
    end
    if not pos then
        return false
    end
    pos.y = chara:call("get_Transform"):call("get_UniversalPosition").y
    if not is_under(centre, size, pos, BOSS.tall, BOSS.wide) then
        return false
    end
    rock.struck.boss = true
    return true
end

return M
