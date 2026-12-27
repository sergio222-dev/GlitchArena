-- People of the game (ids "ch3...") standing in the mode, between fights. DD2gether has no way to
-- make them and keeps the game's limit of them at zero (coop/sandbox/empty_world.lua). This asks
-- for one the way DD2gether does for a guest in the story (coop/sync/npcs/guest.lua), and answers
-- a limit of as many as are wanted, only for those. None of it is part of the api, so an update
-- could break it.
--
-- They stay where they are put and say nothing: their mind and everyday tasks are off, and attacks
-- go through them. What they wear can be changed by parts, for any clothes of the game, as the Forge Studio does with human
-- enemies (dress_styles in coop/modes/unit_bodies.lua); every game does it for the body it has.
-- hub_people.lua and dev_people_menu.lua use it; init.lua ticks it once a frame.

local copy_moves = require("coop/sync/copy_moves")
local frame_queue = require("coop/core/frame_queue")
local hooks = require("coop/core/hook_registry")
local human_fit = require("coop/forge/human_fit")
local landing_jump = require("skill_landing_jump")
local safe_state = require("coop/core/safe_state")

local M = {}

local PEOPLE = "^ch3"       -- the ids of the game's people; pawns and players have others
local APPEAR_SECONDS = 12   -- how long the game may take to make one
local GRACE_SECONDS = 1     -- how long the game may take to remove it by itself
local GONE_SECONDS = 10     -- after this it is told that it does not leave
local STRAY = 0.7           -- metres from its place that send it back there
local BACK_SECONDS = 1      -- between two times it is sent back
local DRESS_SECONDS = 1     -- before its parts are changed for the first time
local CHANGE_SECONDS = 0.4  -- between two changes
local POSE_SECONDS = 1      -- between two times it is asked for its pose
local POSE_TRIES = 5        -- times in a row, before it is left alone
local BACK_TO_STANDING = "DefaultCancelAction"
-- What the game calls standing there: a pose that ended leaves it in one of these.
local STANDING = { [""] = true, NormalLocomotion = true, Strafe = true, Wait = true }
local DRESS_TRIES = 5       -- times the game may undo a change before it is left alone
local PRIORITY = 99999999   -- the one DD2gether gives to those that must be there
local REFUSED = 3           -- what tryExecuteGenerate answers for "not now", as in oxcart/physical.lua
local DESTROY = "requestDestroy(app.GenerateInfo.GenerateInfoContainer, System.Boolean, "
    .. "System.Boolean, System.Boolean, System.Boolean, System.Boolean)"

-- Kept in _G, so F9 (which reads this file again) can still take away what the last version made.
-- people, by id: { id, cid, wanted, theirs, place, news, phase, since, spot, ... }
--   theirs: DD2gether makes it here, as the host has it; only the room for it is ours
--   place: tells its spot { x, y, z, yaw in degrees }, or nil while it can't be told
--   news: called with "there", "failed" or "stuck", and a text
--   phase: nil until it is asked for, "asked", "there" or "leaving"
-- outfits: what each one wears instead of its own, by id: { [part] = { style, variant } }; a style is
--   a name of coop/forge/human_fit.lua, "None" for nothing, and no style is its own
local view = _G.__bossstrat_people or { people = {} }
view.outfits = view.outfits or {}
view.poses = view.poses or {}       -- the action each one is kept in, by id; none for just standing
_G.__bossstrat_people = view

-- What can be changed: names of coop/forge/human_fit.lua.
M.PARTS = { "helm", "facewear", "tops", "pants", "mantle", "backpack", "hair", "beard" }

local function unsigned(value)
    return math.tointeger(value) & 0xFFFFFFFF
end

function M.is_person(id)
    return id:find(PEOPLE) ~= nil
end

-- The names of app.CharacterID by value, and the values by name.
local names, values
function M.ids()
    if not names then
        names, values = {}, {}
        for _, field in ipairs(sdk.find_type_definition("app.CharacterID"):get_fields()) do
            local value = field:is_static() and field:get_data(nil)
            if math.type(value) == "integer" then
                names[unsigned(value)], values[field:get_name()] = field:get_name(), value
            end
        end
    end
    return names, values
end

local function tell(person, what, text)
    log.info("[bossstrat] people: " .. person.id .. ": " .. text)
    if person.news then
        person.news(what, text)
    end
end

-- ── room for them ───────────────────────────────────────────────────────────

local npc_category

local function is_npc_category(value)
    npc_category = npc_category or sdk.find_type_definition("app.GeneratorCategory"):get_field("Npc"):get_data(nil)
    return value == npc_category
end

local function wanted_count()
    local count = 0
    for _, person in pairs(_G.__bossstrat_people.people) do
        count = count + (person.wanted and 1 or 0)
    end
    return count
end

hooks.add("app.GenerateManager", "getGenerateLimit", {
    name = "bossstrat_people_limit",
    order = 21,
    pre = function(args, ctx)
        ctx.room = is_npc_category(sdk.to_int64(args[3]) & 0xFFFFFFFF) and wanted_count() or 0
    end,
    post = function(retval, ctx)
        if ctx.room > 0 then
            return sdk.to_ptr(ctx.room)
        end
        return retval
    end,
})

-- That room is for those wanted: the people who live nearby would take it.
M.works = hooks.add("app.GenerateExecuteDistributor", "tryExecuteGenerate", {
    name = "bossstrat_people_only",
    order = 21,
    pre = function(args, ctx)
        ctx.refuse = false
        if wanted_count() == 0 then
            return
        end
        local control = sdk.to_managed_object(args[3])
        local container = control and control:get_field("Container")
        local common = container and container:get_field("_CommonInfo")
        if not common or not is_npc_category(common:get_field("_Category")) then
            return
        end
        local object = common:get_field("_ObjectID")
        local id = object and M.ids()[unsigned(object:get_field("_SelectedCharacterID"))]
        local person = id and _G.__bossstrat_people.people[id]
        ctx.refuse = id ~= nil and M.is_person(id) and not (person and person.wanted)
        if ctx.refuse then
            return hooks.SKIP
        end
    end,
    post = function(retval, ctx)
        if ctx.refuse then
            return sdk.to_ptr(REFUSED)
        end
        return retval
    end,
})

-- The game asks this before a person says anything. All the people in a mode are ours.
if not hooks.add("app.NpcTalkWorker", "isNpcTalkRequestAble", {
    name = "bossstrat_people_quiet",
    post = function(retval)
        if next(_G.__bossstrat_people.people) then
            return sdk.to_ptr(0)
        end
        return retval
    end,
}) then
    log.info("[bossstrat] people: they can't be kept from talking")
end

-- ── the game's side of one ──────────────────────────────────────────────────

local function holder_of(person)
    local manager = sdk.get_managed_singleton("app.NPCManager")
    return manager and manager:call("getNPCHolder", person.cid)
end

local function container_of(holder)
    return holder and holder:get_field("<GenerateRequestContainer>k__BackingField")
end

local function body_of(person)
    local holder = holder_of(person)
    local body = holder and holder:get_field("_chara")
    return body and body:call("get_Valid") == true and body or nil
end

local function set_position(common, field, setter, pos)
    local value = common:get_field(field)
    local was = { x = value.x, y = value.y, z = value.z }
    value.x, value.y, value.z = pos.x, pos.y, pos.z
    common:call(setter, value)
    return was
end

local function fail(person, text)
    person.wanted = false
    tell(person, "failed", text)
end

local function ask_for(person)
    local spot = person.place()
    if not spot then
        return      -- the next frame tries again
    end
    if body_of(person) then
        fail(person, "is already somewhere in the world, left alone")
        return
    end
    local generate = sdk.get_managed_singleton("app.GenerateManager")
    local holder = holder_of(person)
    local container = container_of(holder)
    local common = container and container:get_field("_CommonInfo")
    if not (generate and common) then
        fail(person, "cannot be made: the game has nothing prepared for it here")
        return
    end
    person.spot, person.phase, person.since = spot, "asked", os.clock()
    person.priority = common:get_field("_TotalPriority")
    generate:call("registerDisableDestroyRequestID", person.cid)
    holder:call("setIgnoreSchedule")
    holder:call("setFlagDenySchedule")
    common:set_field("_TotalPriority", PRIORITY)
    person.initial = set_position(common, "_InitialPosition", "setInitialPosition", spot)
    person.context = set_position(common, "_ContextPosition", "setContextPosition", spot)
    generate:call("forceRequestCreateInstance", container, nil, nil)
end

local function go_through(body)
    local areas = body:call("get_GameObject"):call("getComponent(System.Type)",
        sdk.typeof("via.physics.RequestSetCollider"))
    local kind = areas and areas:get_type_definition()
    if kind and kind:get_method("get_Enabled") and kind:get_method("set_Enabled") and areas:call("get_Enabled") then
        areas:call("set_Enabled", false)
    end
end

-- Its everyday tasks would walk it away, and a hit would start a fight.
local function quiet(person, body)
    go_through(body)
    local maker = body:call("get_AIDecisionMaker")
    if maker and maker:call("get_Enabled") then
        maker:call("set_Enabled", false)
    end
    local holder = holder_of(person)
    local agent = holder and holder:call("get_agentNPC")
    if agent and not person.agent_off then
        person.agent_off = true
        person.was_ready = agent:call("get_IsReady")
        person.was_field_ready = agent:call("get_canExecuteFieldTask")
        agent:call("set_IsReady", false)
        agent:call("set_canExecuteFieldTask", false)
    end
end

local function put(person, body)
    local option = sdk.find_type_definition("app.CharacterWarpOption"):get_field("NoChangePosRotContext"):get_data(nil)
    local pos = body:call("get_Transform"):call("get_UniversalPosition")
    pos.x, pos.y, pos.z = person.spot.x, person.spot.y, person.spot.z
    copy_moves.warp(body, pos, option)
    landing_jump.face(body, person.spot.yaw)
    person.put_at = os.clock()
end

-- ── what it wears ───────────────────────────────────────────────────────────

local styles = {}       -- the names of each enum's values, and their values by name

local function style_names(enum)
    if not styles[enum] then
        local by_value, by_name = {}, {}
        for _, field in ipairs(sdk.find_type_definition(enum):get_fields()) do
            local value = field:is_static() and field:get_data(nil)
            if math.type(value) == "integer" then
                by_value[value], by_name[field:get_name()] = field:get_name(), value
            end
        end
        styles[enum] = { by_value = by_value, by_name = by_name }
    end
    return styles[enum]
end

local function wardrobe(body)
    local swapper = body:call("get_GameObject"):call("getComponent(System.Type)", sdk.typeof("app.PartSwapper"))
    return swapper and swapper:get_field("_Meta"), swapper
end

-- The fields of a part and the values that a choice gives them: its style, and its colour where it
-- has one. Without a choice, or for a style the game does not know, only the fields.
local function fields_of(part, choice)
    local slot = human_fit.slot(part)
    local style = choice and style_names(slot.enum).by_name[choice.style]
    local fields = { { name = slot.field, value = style } }
    if slot.variant then
        local name = choice and choice.variant and string.format(human_fit.VARIANT, choice.variant) or human_fit.NONE
        fields[2] = { name = slot.variant, value = style and style_names(slot.variant_enum).by_name[name] }
    end
    return fields
end

local function differs(meta, fields)
    for _, field in ipairs(fields) do
        if field.value and meta:get_field(field.name) ~= field.value then
            return true
        end
    end
    return false
end

-- Puts on what was chosen for it, or its own back. person.own: what it came with; person.tried:
-- how many times each choice was put on, as the game may undo it.
local function dress(person, body)
    person.dress_at = person.dress_at or os.clock() + DRESS_SECONDS
    if os.clock() < person.dress_at then
        return
    end
    local meta, swapper = wardrobe(body)
    if not meta then
        return
    end
    person.own, person.tried = person.own or {}, person.tried or {}
    local outfit, changed = view.outfits[person.id] or {}, false
    for _, part in ipairs(M.PARTS) do
        local choice, own = outfit[part], person.own[part]
        choice = choice and choice.style and choice or nil
        local fields = fields_of(part, choice)
        local tried = person.tried[part]
        local key = choice and choice.style .. " " .. tostring(choice.variant)
        if choice and (not tried or tried.key ~= key) then
            tried = { key = key, times = 0 }
            person.tried[part] = tried
        end
        if choice and tried.times < DRESS_TRIES and differs(meta, fields) then
            tried.times = tried.times + 1
            own = own or {}
            for n, field in ipairs(fields) do
                own[n] = own[n] or meta:get_field(field.name)
                meta:set_field(field.name, field.value or own[n])
            end
            person.own[part], changed = own, true
        elseif own and not choice then
            for n, field in ipairs(fields) do
                meta:set_field(field.name, own[n])
            end
            person.own[part], person.tried[part], changed = nil, nil, true
        end
    end
    if changed then
        person.dress_at = os.clock() + CHANGE_SECONDS
        swapper:call("requestSwap")
        log.info("[bossstrat] people: " .. person.id .. " changes what it wears")
    end
end

-- The game may keep these for the next body of the same person.
local function give_back(person, body)
    local meta = person.own and next(person.own) and wardrobe(body)
    for part, own in pairs(meta and person.own or {}) do
        for n, field in ipairs(fields_of(part)) do
            meta:set_field(field.name, own[n])
        end
    end
    person.own = nil
end

-- ── how it stands ───────────────────────────────────────────────────────────
-- DD2gether tells the other games the action of each person, so only the host's game does this.

local function action_of(body)
    local action = safe_state.item_at(body:call("get_ActionManager"):get_field("CurrentActionList"), 0)
    return action and action:get_field("Name") or ""
end

local function pose(person, body)
    local wanted = view.poses[person.id]
    local new = person.posed ~= wanted
    if not new and not (wanted and os.clock() >= person.pose_at) then
        return
    end
    if new then
        person.posed, person.pose_tries = wanted, 0
    elseif not STANDING[action_of(body)] then
        person.pose_tries = 0
        return
    elseif person.pose_tries >= POSE_TRIES then
        return
    end
    person.pose_tries, person.pose_at = person.pose_tries + 1, os.clock() + POSE_SECONDS
    body:call("get_ActionManager"):requestActionCore(0, wanted or BACK_TO_STANDING, 0)
    if person.pose_tries == POSE_TRIES then
        log.info("[bossstrat] people: " .. person.id .. " does not stay in " .. wanted)
    end
end

local function settle(person)
    local body = body_of(person)
    if not body then
        if os.clock() - person.since > APPEAR_SECONDS then
            fail(person, "the game did not make it")
        end
        return
    end
    quiet(person, body)
    if safe_state.action_ready(body) then
        put(person, body)
        person.phase = "there"
        tell(person, "there", "is there")
    end
end

local function stay(person)
    local body = body_of(person)
    if not body then
        fail(person, "the game took it away")
        return
    end
    quiet(person, body)
    dress(person, body)
    if safe_state.action_ready(body) then
        pose(person, body)
    end
    local at, spot = body:call("get_Transform"):call("get_UniversalPosition"), person.spot
    local away = (at.x - spot.x) ^ 2 + (at.y - spot.y) ^ 2 + (at.z - spot.z) ^ 2 > STRAY ^ 2
    if away and os.clock() - person.put_at > BACK_SECONDS then
        log.info(string.format("[bossstrat] people: %s was at %+.1f, %+.1f, %+.1f of its place, put back", person.id,
            at.x - spot.x, at.y - spot.y, at.z - spot.z))
        put(person, body)
    end
end

-- Gives the game back what was changed, so that it removes the body by itself.
local function let_go(person)
    person.phase, person.since = "leaving", os.clock()
    local generate = sdk.get_managed_singleton("app.GenerateManager")
    local holder = holder_of(person)
    local body = body_of(person)
    if body then
        give_back(person, body)
    end
    if generate then
        generate:call("unregisterDisableDestroyRequestID", person.cid)
    end
    if holder then
        holder:call("clrFlagDenySchedule")
        holder:call("clrIgnoreSchedule")
        local container = container_of(holder)
        local common = container and container:get_field("_CommonInfo")
        if common then
            common:set_field("_TotalPriority", person.priority)
            set_position(common, "_InitialPosition", "setInitialPosition", person.initial)
            set_position(common, "_ContextPosition", "setContextPosition", person.context)
        end
    end
end

local function finish(person)
    local holder = person.agent_off and holder_of(person)
    local agent = holder and holder:call("get_agentNPC")
    if agent then
        agent:call("set_IsReady", person.was_ready == true)
        agent:call("set_canExecuteFieldTask", person.was_field_ready == true)
    end
    log.info("[bossstrat] people: " .. person.id .. " is gone")
    view.people[person.id] = nil
end

local function see_off(person)
    local waited = os.clock() - person.since
    local body = body_of(person)
    if not body then
        if waited > GRACE_SECONDS then
            finish(person)
        end
        return
    end
    quiet(person, body)
    if waited > GRACE_SECONDS and not person.destroying then
        person.destroying = true
        local info = body:get_field("<GenerateInfo>k__BackingField")
        local container = info and info:get_field("_Container")
        local generate = sdk.get_managed_singleton("app.GenerateManager")
        local taken = container and not info:call("get_IsExecutedDestroy")
            and generate:call(DESTROY, container, false, false, false, false, false)
        log.info("[bossstrat] people: asked to remove " .. person.id .. ": " .. tostring(taken))
    elseif waited > GONE_SECONDS and not person.stuck then
        person.stuck = true
        tell(person, "stuck", "does not leave")
    end
end

local function step(person)
    if person.theirs then
        local body = body_of(person)
        if not person.wanted then
            if body then
                give_back(person, body)
            end
            view.people[person.id] = nil
        elseif body then
            go_through(body)
            dress(person, body)
        end
    elseif not person.phase then
        view.people[person.id] = nil    -- let go before it was asked for
    elseif person.phase ~= "leaving" and not person.wanted then
        let_go(person)
    elseif person.phase == "asked" then
        settle(person)
    elseif person.phase == "there" then
        stay(person)
    else
        see_off(person)
    end
end

local function each(run, asking)
    if not safe_state.safe_to_write() then
        return
    end
    for _, person in pairs(view.people) do
        if (person.wanted and not person.phase and not person.theirs) == asking then
            local ok, reason = pcall(run, person)
            if not ok and person.problem ~= tostring(reason) then
                person.problem = tostring(reason)
                fail(person, "error: " .. person.problem)
            end
        end
    end
end

-- ── for the other scripts ───────────────────────────────────────────────────

-- Has a person stand where `place` tells. False while the last one with that id is still here.
function M.want(id, place, news, theirs)
    local _, by_name = M.ids()
    if view.people[id] or not by_name[id] then
        return false
    end
    view.people[id] = { id = id, cid = by_name[id], wanted = true, theirs = theirs, place = place, news = news }
    return true
end

function M.release(id)
    local person = view.people[id]
    if person then
        person.wanted = false
    end
end

-- Whether it is known here, even if it is on its way in or out.
function M.has(id)
    return view.people[id] ~= nil
end

-- Its body, once it is in its place, or as soon as DD2gether has made it.
function M.body(id)
    local person = view.people[id]
    return person and (person.phase == "there" or person.theirs) and body_of(person) or nil
end

-- Where it is told to stand: { x, y, z, yaw }, or nil before it was asked for.
function M.spot(id)
    local person = view.people[id]
    return person and person.spot
end

-- Only where it was made: the other games follow that one.
function M.move(id, spot)
    local person = view.people[id]
    if not person or not person.spot or person.phase == "leaving" then
        return
    end
    person.spot = spot
    if person.phase == "there" then
        frame_queue.post_late("bossstrat:people_move " .. id, function()
            local body = person.spot == spot and M.body(id)
            if body then
                put(person, body)
            end
        end)
    end
end

-- The name of a style as the game has it for its armour, or its code.
function M.style_name(part, style)
    local row = style ~= human_fit.NONE and human_fit.style(part, style)
    return row and row.name ~= "" and row.name or style
end

-- The style a part came with, or nil while it is not there.
function M.own_style(id, part)
    local person, body = view.people[id], M.body(id)
    local meta = body and wardrobe(body)
    if not meta then
        return nil
    end
    local slot, own = human_fit.slot(part), person.own and person.own[part]
    return style_names(slot.enum).by_value[own and own[1] or meta:get_field(slot.field)] or human_fit.NONE
end

-- An action of the game's people (tree humannpc in coop/forge/action_catalog.lua), or nil.
function M.set_pose(id, action)
    view.poses[id] = action
end

function M.set_outfit(id, outfit)
    view.outfits[id] = outfit
end

function M.tick()
    if next(view.people) then
        frame_queue.post_spawn_pre("bossstrat:people", function() each(ask_for, true) end)
        frame_queue.post_late("bossstrat:people", function() each(step, false) end)
    end
end

function M.stop()
    for id in pairs(view.people) do
        M.release(id)
    end
    M.tick()
end

-- A new version of this file takes away what the last one made.
for id, person in pairs(view.people) do
    M.release(id)
    person.news = nil
end

return M