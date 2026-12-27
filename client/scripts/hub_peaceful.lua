-- The figures of the room (scripts/hub_npc.lua) are enemies to the game. Here each one joins
-- the players' group, or being near it would count as a fight: battle music, and no sitting
-- down. It picks no target, or the game would still count an enemy that has seen the
-- player. Its hit areas are off, so attacks go through it: a hit alone would start a fight
-- too. If one still lands it does nothing, and there is no health bar. Its own sounds are
-- taken from it, as just waiting makes a wolf growl. Every game decides
-- these for its own player, so this runs on all of them.

local hooks = require("coop/core/hook_registry")
local lane = require("coop/core/hook_lane")
local look = require("coop/forge/look")
local sound_files = require("coop/forge/sound_files")

local M = {}

local ENEMIES = { picker_wolf = true }
local GROUP = "Player"
local EVERY = 0.2       -- seconds between two looks at its group
local DAMAGE_INFO = "app.HitController.DamageInfo"
local ORDER = 8         -- after the damage is known, before a guest's game sends it to the host

local function figure_id(body)
    local definition = body and look.definition(body)
    return definition and ENEMIES[definition.id] and definition.id or nil
end

local next_look = 0
local asked             -- whether a change to it is on its way
local targeting = {}    -- the addresses of their target controllers, which are kept from working
local between_fights = false   -- while the trainer is there: no enemy counts
local no_switch         -- its hit areas cannot be turned off: said once in the log

local function group_of(body)
    local context = body:call("get_GroupContext")
    local hash = context and context:call("get_GroupHashProp")
    return hash and hash:call("GetValueOrDefault")
end

local function find_figures()
    local found = {}
    local manager = sdk.get_managed_singleton("app.EnemyManager")
    local list = manager and manager:call("getAllEnemies")
    for index = 0, (list and list:get_Count() or 0) - 1 do
        local controller = list:call("GetValue(System.Int32)", index)
        local body = controller and controller:call("get_Chara")
        if body and body:call("get_Valid") and figure_id(body) then
            found[#found + 1] = body
        end
    end
    return found
end

-- Every enemy reports itself to the game's battle manager, a friend too, and with one near
-- drawing a weapon starts a fight. Between fights the arena has no real enemy.
hooks.add("app.BattleManager", "noticeCommonForEnemyController", {
    name = "bossstrat_peaceful_notice",
    pre = function()
        if between_fights then
            return hooks.SKIP
        end
    end,
})

-- What decides for it, while it is on.
local function mind(body)
    local maker = body:call("get_AIDecisionMaker")
    return maker and maker:call("get_Enabled") and maker or nil
end

local function stop_targeting(body)
    local monster = body.EnemyCtrl and body.EnemyCtrl.Ch2
    local controller = monster and monster:get_field("_TargetController")
    if controller then
        targeting[controller:get_address()] = true
    end
end

hooks.add("app.TargetController", "update", {
    name = "bossstrat_peaceful_target",
    pre = function(args)
        if next(targeting) and targeting[sdk.to_int64(args[2])] then
            return hooks.SKIP
        end
    end,
})

-- The component that holds its hit areas, while they are on.
local function hit_areas(body)
    local areas = body:call("get_GameObject"):call("getComponent(System.Type)",
        sdk.typeof("via.physics.RequestSetCollider"))
    if not areas or no_switch then
        return nil
    end
    local kind = areas:get_type_definition()
    if not (kind:get_method("get_Enabled") and kind:get_method("set_Enabled")) then
        no_switch = true
        log.info("[bossstrat] room figure: its hit areas have no switch")
        return nil
    end
    return areas:call("get_Enabled") and areas or nil
end

-- Its sounds, while it has any of its kind: the lists are of this body only, so a boss that looks
-- the same keeps its own.
local function voice(body)
    local container = body:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("soundlib.SoundContainer"))
    local lists = container and container:call("get_AllTriggerInfoListData")
    for index = 0, (lists and lists:call("get_Count") or 0) - 1 do
        local bank = lists:call("get_Item", index):get_field("_Bank")
        local path = bank and bank:call("get_ResourcePath")
        if path and path:match("^Sound/Wwise/ch%d%d%d%d%d%d_") then
            return container
        end
    end
end

local function befriend(api, body, player)
    asked = lane.post(function()
        asked = false
        if not body:call("get_Valid") then
            return
        end
        local name = figure_id(body) or "figure"
        if group_of(body) ~= group_of(player) then
            body:call("get_GroupContext"):call("setTempGroup(System.String)", GROUP)
            api.log.info(name .. ": in the players' group: " .. tostring(group_of(body) == group_of(player)))
        end
        local maker = mind(body)
        if maker then
            maker:call("set_Enabled", false)
            api.log.info(name .. ": mind off: " .. tostring(not maker:call("get_Enabled")))
        end
        local areas = hit_areas(body)
        if areas then
            areas:call("set_Enabled", false)
            api.log.info(name .. ": hit areas off: " .. tostring(not areas:call("get_Enabled")))
        end
        local container = voice(body)
        if container then
            api.log.info(name .. ": sound lists taken: " .. sound_files.silence_base(container, {}))
        end
    end, "bossstrat:befriend")
end

function M.tick(api)
    between_fights = api.state.table("trainer"):get("now") ~= nil
    if not between_fights then
        targeting = {}
        return
    end
    if asked or os.clock() < next_look then
        return
    end
    next_look = os.clock() + EVERY
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    if not (player and player:call("get_Valid")) then
        return
    end
    targeting = {}
    for _, body in ipairs(find_figures()) do
        stop_targeting(body)
        -- one at a time: the next look takes the other
        if not asked and (group_of(body) ~= group_of(player) or mind(body) or hit_areas(body) or voice(body)) then
            befriend(api, body, player)
        end
    end
end

local function silence(method, field)
    hooks.add("app.HitController", method .. "(" .. DAMAGE_INFO .. ")", {
        name = "bossstrat_peaceful_" .. field,
        order = ORDER,
        pre = function(args, ctx)
            ctx.hit, ctx.info = args[2], args[3]
        end,
        post = function(retval, ctx)
            local hit = ctx.hit and sdk.to_managed_object(ctx.hit)
            local info = ctx.info and sdk.to_managed_object(ctx.info)
            ctx.hit, ctx.info = nil, nil
            if hit and info and figure_id(hit:get_field("<CachedCharacter>k__BackingField")) then
                info[field] = 0.0
            end
            return retval
        end,
    })
end

silence("calcDamageValue", "Damage")
silence("calcDamageReaction", "DamageReaction")

hooks.add("app.ui020601", "disp()", {
    name = "bossstrat_peaceful_bar",
    pre = function(args)
        local bar = sdk.to_managed_object(args[2])
        if figure_id(bar and bar:get_field("CompChara")) then
            return hooks.SKIP
        end
    end,
})

function M.stop()
    between_fights, targeting = false, {}
end

return M
