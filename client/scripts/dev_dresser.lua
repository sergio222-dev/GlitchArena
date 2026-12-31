-- An experiment: one of the game's own chests in the closet, whose use opens a menu of ours. An
-- object made away from its place lacks what the game expects, and using it crashed the game
-- (app.Gm80_055.setState, called from app.InteractiveObject.startInteractForSystem). So the use is
-- stopped there, before the chest hears of it. While that can't be done, nothing near the chest
-- can be used. Each game makes its own chest, and the
-- host says whose turn it is (scripts/hub_seats.lua), as the camera has one spot for whoever dresses.
--
-- It makes the chest with DD2gether's own code (coop/sync/gimmicks/shared.lua), as
-- dev_gimmick_browser.lua does. That is not part of the api, so an update could break it.

local camera = require("dev_dresser_camera")
local dye = require("dev_dye")
local frame_queue = require("coop/core/frame_queue")
local gimmick_shared = require("coop/sync/gimmicks/shared")
local hooks = require("coop/core/hook_registry")
local spawner = require("coop/sync/enemies/spawner")

local M = {}

local OBJECT = "Gm80_097"       -- a chest; Gm80_001, the game's treasure chest, works too
local POS = { x = 725.11, y = 79.91, z = 2055.52 }     -- beside the room's cabinet, against the same wall
local YAW = math.pi / 2
local ROOM_TAG = "room_closet"  -- the chest is made once the room's cabinet is there
local WINDOW = "dresser"
local LABEL = "bossstrat_dresser"
local TRIES = 5                 -- times it is asked for: after a trip the game may not make it
local AGAIN_SECONDS = 5         -- between two of them
local REACH = 4                 -- metres from the chest where any use counts as the chest's
local TYPE = "app.InteractiveObject"
local START = "startInteractForSystem"

-- Kept in _G, so F9 (which reads this file again) can take away the last version's chest.
-- state: nil, "pending", "placed" or "failed"
-- near: whether the player is within REACH of it
-- guarded: whether its use can be stopped
-- used: set by the hook, for M.tick to open the menu
local view = _G.__bossstrat_dresser or {}
_G.__bossstrat_dresser = view

-- ── stopping the use ────────────────────────────────────────────────────────

local function signature_of(method)
    local names = {}
    for _, param in ipairs(method:get_param_types()) do
        names[#names + 1] = param:get_full_name()
    end
    return method:get_name() .. "(" .. table.concat(names, ", ") .. ")"
end

local function player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local me = characters and characters:call("get_ManualPlayer")
    return me and me:call("get_Valid") and me or nil
end

-- args[4]: who uses it. The body of another player must not open the menu here.
local function on_start(args)
    local now = _G.__bossstrat_dresser
    if now.state == "placed" and now.near then
        local user, me = sdk.to_managed_object(args[4]), player()
        now.used = now.used or user ~= nil and me ~= nil and user:get_address() == me:get_address()
        return hooks.SKIP
    end
end

view.guarded = false
for _, method in ipairs(sdk.find_type_definition(TYPE):get_methods()) do
    if method:get_name() == START then
        local signature = signature_of(method)
        local ok = hooks.add(TYPE, signature, {
            name = "bossstrat_dresser_use",
            order = 1,
            pre = on_start,
        })
        log.info("[bossstrat] dresser: " .. signature .. (ok and " is watched" or " can NOT be watched"))
        view.guarded = view.guarded or ok
    end
end

hooks.add(TYPE, "canPlayerInteract(System.UInt32)", {
    name = "bossstrat_dresser_no_use",
    pre = function(_, ctx)
        local now = _G.__bossstrat_dresser
        ctx.block = now.state == "placed" and now.near and not now.guarded
    end,
    post = function(retval, ctx)
        if ctx.block then
            ctx.block = false
            return sdk.to_ptr(0)
        end
        return retval
    end,
})

-- ── the chest ───────────────────────────────────────────────────────────────

local function rotation()
    local me = player()
    local turn = me and me:call("get_Transform"):call("get_Rotation")
    if turn then
        turn.x, turn.y, turn.z, turn.w = 0, math.sin(YAW / 2), 0, math.cos(YAW / 2)
    end
    return turn
end

local function release()
    local handle = view.handle
    view.handle = nil
    if handle then
        handle.ii:release()
        handle.gi:release()
    end
end

local function destroy(go)
    spawner.defer_native_destroy(go, view.handle.ii, LABEL, view.handle.gi)
    view.handle, view.go = nil, nil
end

local function fail(reason)
    log.info("[bossstrat] dresser: no chest: " .. reason)
    view.state, view.failed_at = "failed", os.clock()
    release()
end

-- Goes on until the chest is made, also when it is no longer wanted, to take it away then.
local function pump()
    if view.state ~= "pending" then
        return
    end
    if not view.handle then
        local id = sdk.find_type_definition("app.GimmickID"):get_field(OBJECT):get_data(nil)
        if not gimmick_shared.spawnable(id) then
            fail("the game's catalog has no " .. OBJECT)
            return
        end
        view.handle = gimmick_shared.spawn_begin(id, POS.x, POS.y, POS.z, rotation())
        if not view.handle then
            fail("the making did not start")
            return
        end
    else
        local made = gimmick_shared.spawn_poll(view.handle)
        if made == "failed" then
            fail("the game did not make it")
            return
        elseif made ~= "pending" then
            if view.cancelled then
                destroy(made)
                view.state, view.cancelled = nil, nil
                return
            end
            local gimmick = made:call("getComponent(System.Type)", sdk.typeof("app.GimmickBase"))
            if gimmick then
                gimmick:call("set_IsUnbreakable", true)
            end
            view.go, view.state, view.tries = made, "placed", 0
            log.info("[bossstrat] dresser: the chest is there")
            return
        end
    end
    frame_queue.post_spawn_pre(LABEL, pump)
end

local function clear()
    if view.state == "placed" then
        destroy(view.go)
        view.state = nil
    elseif view.state == "pending" then
        view.cancelled = true
    else
        view.state = nil
    end
    view.near, view.used = false, false
end

local function room_is_there(api)
    local copies = _G.__mode_gimmicks_view and _G.__mode_gimmicks_view.copies or {}
    for id in api.gimmicks.each(ROOM_TAG) do
        for _, copy in pairs(copies) do
            if copy.id == id and copy.state == "placed" then
                return true
            end
        end
    end
    return false
end

-- ── the menu ────────────────────────────────────────────────────────────────

-- id: the camera's view; piece: what it paints, all when there is none
local TABS = {
    { id = "body", label = "All" },
    { id = "head", label = "Head", piece = "helm" },
    { id = "chest", label = "Chest", piece = "tops" },
    { id = "legs", label = "Legs", piece = "pants" },
    { id = "weapon", label = "Weapon", piece = "wp" },
}
local ZONES = { { id = "both", label = "Everything" }, { id = "metal", label = "Metal" }, { id = "cloth", label = "Cloth and leather" } }

local opened = false    -- whether the menu is on screen
local asked             -- when this player asked the host for the chest, until it answers
local ASK_SECONDS = 3   -- how long to wait for that
local ROWS = 14         -- colours seen at once; the list scrolls

local tab = TABS[1]
local zone = "both"

-- The zone to paint, nil for all of it. A weapon has no zones.
local function painted_zone()
    return tab.piece ~= "wp" and zone ~= "both" and zone or nil
end

local function show(api)
    local choice = dye.choice(tab.piece, painted_zone())
    local rows = { { id = "own", label = "Its own colours" } }
    for _, color in ipairs(dye.palette()) do
        rows[#rows + 1] = {
            id = color.id, label = color.name, disabled = color.boss ~= nil,
            detail = color.boss and "rank S, " .. color.boss or nil,
        }
    end
    for _, row in ipairs(rows) do
        if row.id == choice then
            row.detail, row.color = "worn", api.hud.GREEN
        end
    end
    local tabs, zones = { kind = "tabs", id = "tab", value = tab.id, tabs = {} }, { kind = "row" }
    for index, each in ipairs(TABS) do
        tabs.tabs[index] = { id = each.id, label = each.label }
    end
    for index, each in ipairs(ZONES) do
        zones[index] = { kind = "button", id = each.id, label = each.label, color = zone == each.id and api.hud.GREEN or nil }
    end
    local window = { title = "Dresser", anchor = "right", input = "hold", closable = true, tabs }
    if tab.piece ~= "wp" then
        window[#window + 1] = zones
    end
    window[#window + 1] = { kind = "list", id = "color", rows = ROWS, options = rows }
    window[#window + 1] = { kind = "row", { kind = "button", id = "left", label = "Turn left" },
        { kind = "button", id = "right", label = "Turn right" }, { kind = "button", id = "exit", label = "Exit" } }
    window[#window + 1] = { kind = "text", text = "Kept for each class. Everyone sees them." }
    api.ui.show(WINDOW, window)
end

local function pick(list, id)
    for _, each in ipairs(list) do
        if each.id == id then
            return each
        end
    end
end

-- Tells the host whether this player wants the chest.
local function ask(api, wanted)
    asked = wanted and os.clock() or nil
    api.mailbox.send(api.authority.pid(), "closet", { open = wanted })
end

local function close(api)
    opened = false
    camera.close()
    api.ui.hide(WINDOW)
end

local function open(api)
    api.ui.on(WINDOW, function(event)
        if event.element == "color" then
            dye.choose(api, tab.piece, painted_zone(), event.value)
        elseif event.element == "tab" then
            tab = pick(TABS, event.value) or tab
            camera.look(tab.id)
            show(api)
        elseif pick(ZONES, event.element) then
            zone = event.element
            show(api)
        elseif event.element == "left" or event.element == "right" then
            camera.turn(event.element == "left" and -1 or 1)
        elseif event.element == "exit" or event.closed then
            close(api)
            ask(api, false)
        end
    end)
    tab, zone = TABS[1], "both"
    camera.open(player())
    opened = true
    show(api)
end

function M.tick(api)
    local problem = camera.problem()
    if problem then
        api.log.info("dresser: the camera stays with the player: " .. problem)
    end
    if view.cancelled then
        return
    end
    -- the game takes it away while the player is in a far arena
    if view.state == "placed" and not (view.go and view.go:get_Valid()) then
        api.log.info("dresser: the chest is gone, it is made again in the room")
        release()
        view.go, view.state = nil, nil
        view.near, view.used = false, false
    end
    local tries = view.tries or 0
    if view.state == "failed" and tries < TRIES and os.clock() - (view.failed_at or 0) >= AGAIN_SECONDS then
        view.state = nil
    end
    if not view.state and room_is_there(api) and player() then
        view.state, view.tries = "pending", tries + 1
        frame_queue.post_spawn_pre(LABEL, pump)
    end
    local me = api.players.me()
    local at = me and me.pos
    view.near = at ~= nil and (at.x - POS.x) ^ 2 + (at.z - POS.z) ^ 2 <= REACH ^ 2
    if view.used then
        view.used = false
        api.log.info("dresser: the chest was used, its own part was stopped")
        if not opened then
            ask(api, true)
        end
    end
    local place = api.state.table("places"):get("closet")
    local other = place ~= nil and me ~= nil and place.pid ~= me.pid
    if asked and (other or not view.near or os.clock() - asked > ASK_SECONDS) then
        ask(api, false)
    elseif asked and place then
        asked = nil
        open(api)
    elseif opened and (other or not view.near) then
        close(api)      -- the round took the player away with the menu open
        ask(api, false)
    elseif opened then
        show(api)       -- the host may have told new colours
    end
end

function M.stop(api)
    asked = nil
    clear()
    close(api)
end

-- A new version of this file takes away what the last one made.
view.tries = 0
if view.state then
    clear()
end

return M
