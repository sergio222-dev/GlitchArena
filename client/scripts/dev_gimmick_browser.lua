-- For finding objects to build with: F11 lays out, in rows in the arena, the objects of
-- one folder of the game's catalog, each with its name above it (and what it is, once it is
-- in dev_gimmick_names.lua). Every press goes on to the next page (a folder of many
-- objects takes several); Shift+F11 skips to the next folder; Alt+F11 shows the objects of
-- the page one at a time, alone in the middle, for those too big to tell apart. After the
-- last page it takes them all away. The list is the one F10 saves
-- (dev_gimmick_catalog.lua); the host takes the players to the arena with the same key
-- (scripts/dev_to_ring.lua).
--
-- Only this game sees the objects: they are made here, the way DD2gether makes the ones
-- of api.gimmicks (coop/modes/gimmicks_view.lua), through its own code for it
-- (coop/sync/gimmicks/shared.lua). That is not part of the api, so an update could
-- break it.
--
-- The first folder, THROWABLE, is not the game's: it has the explosive barrel and the
-- objects DD2gether treats as ones that move, such as barrels and jars. Only those can break;
-- the rest can be picked up too, but are unbreakable. The log tells which one was picked up,
-- what became of it and what its class has.
--
-- Nothing else can be used while the objects are out and the player is among them: one made
-- away from its place (a camp's fire, a quest's door) lacks what the game expects, and
-- using it crashed the game (app.Gm80_055.setState). This blocks every object's "can be
-- used", the way DD2gether blocks talking to players (coop/sync/puppet_bodies/field_party.lua).
-- Ctrl+F11 lets the objects of the page on show be used and broken all the same, at that risk.
-- To take it out, delete this file and its three lines in init.lua.

local gimmick_shared = require("coop/sync/gimmicks/shared")
local known = require("dev_gimmick_names")
local frame_queue = require("coop/core/frame_queue")
local hooks = require("coop/core/hook_registry")
local raycast = require("coop/core/raycast")
local spawner = require("coop/sync/enemies/spawner")

local M = {}

local F11 = 0x7A
local SHIFT = 0x10
local ALT = 0x12
local CTRL = 0x11
local WINDOW = "gimmick_browser"
local FILE = "bossstrat_gimmicks.json"
local MIDDLE = { x = 688.18, y = 73.92, z = 1997.67 }   -- the home arena's in scripts/core_arenas.lua
local COLUMNS, ROWS = 8, 6
local GAP = 7               -- metres between two objects
local NEAR = 60             -- metres from MIDDLE the player must be before anything is made
local AT_ONCE = 6           -- objects being made at the same time
local EYE = 6               -- height the floor is looked for from
local LABEL_HEIGHT = 2.5
local LABEL_DISTANCE = 45   -- metres; names further away are not drawn
local SHOW_SECONDS = 8
local COLORS = { pending = 0xFF40D0FF, placed = 0xFF60FF60, failed = 0xFF6060FF }  -- ABGR
local SHADOW = 0xFF000000
local MARGIN = 8            -- metres around the rows where nothing can be used

-- The explosive barrel (Gm04_014), and the kinds DD2gether follows while they move (MOVING_TYPES
-- in coop/sync/gimmicks/send.lua).
-- Each has variants: Gm80_009, Gm80_009_01...
local THROWABLE = "THROWABLE"
local THROWABLES = { "Gm04_014", "Gm05_057", "Gm05_061", "Gm05_062", "Gm50_000", "Gm50_040", "Gm50_041", "Gm80_009",
    "Gm80_010", "Gm80_103", "Gm80_152", "Gm80_153", "Gm80_154", "Gm81_071", "Gm81_077", "Gm81_083" }

-- Kept in _G, so F9 (which reads this file again) can still take away what the last
-- version made.
local view = _G.__bossstrat_gimmick_browser or { copies = {}, page = 0, serial = 0 }
_G.__bossstrat_gimmick_browser = view

local down = false
local shown_until

-- view.blocking: whether objects can't be used now; worked out once a frame in M.tick.
hooks.add("app.InteractiveObject", "canPlayerInteract(System.UInt32)", {
    name = "bossstrat_browser_no_use",
    pre = function(_, ctx)
        ctx.block = _G.__bossstrat_gimmick_browser.blocking == true
    end,
    post = function(retval, ctx)
        if ctx.block then
            ctx.block = false
            return sdk.to_ptr(0)
        end
        return retval
    end,
})
local pages             -- { folder, number, of, rows }, read from FILE at the first press

local function label_of(copy)
    return "bossstrat_browser:" .. copy.serial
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

local function player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local me = characters and characters:call("get_ManualPlayer")
    return me and me:call("get_Valid") and me or nil
end

-- What this player carries things with, while they carry one.
local function carrying()
    local me = player()
    local carry = me and me:call("get_ObjectCarry")
    return carry and carry:call("get_IsActive") and carry or nil
end

-- The difference between where the game draws things and where they are in the world,
-- which the floor is looked for in. Nil while there is no player.
local function offset()
    local me = player()
    if not me then
        return nil
    end
    local transform = me:call("get_Transform")
    local here, world = transform:call("get_Position"), transform:call("get_UniversalPosition")
    return { x = here.x - world.x, y = here.y - world.y, z = here.z - world.z }, world
end

local function near_middle()
    local _, world = offset()
    if not world then
        return false
    end
    local dx, dz = world.x - MIDDLE.x, world.z - MIDDLE.z
    return dx * dx + dz * dz <= NEAR * NEAR
end

-- The floor under a point of the world, or the arena's height when none is found.
local function floor_at(pos)
    local shift = offset()
    if not shift then
        return MIDDLE.y
    end
    local above = Vector3f.new(pos.x + shift.x, MIDDLE.y + shift.y + EYE, pos.z + shift.z)
    local hit = raycast.first_hit(above, above - Vector3f.new(0, EYE * 4, 0))
    return hit and hit.y - shift.y or MIDDLE.y
end

local function fail(copy, reason)
    log.info("[bossstrat] browser: cannot make " .. copy.name .. ": " .. reason)
    copy.state = "failed"
    release(copy)
end

local pump

local function post(copy)
    frame_queue.post_spawn_pre(label_of(copy), function() pump(copy) end)
end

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
        if not gimmick_shared.spawnable(copy.id) then
            fail(copy, "the game's catalog has no such object")
            return
        end
        copy.pos.y = floor_at(copy.pos)
        copy.handle = gimmick_shared.spawn_begin(copy.id, copy.pos.x, copy.pos.y, copy.pos.z, nil)
        if not copy.handle then
            fail(copy, "the making did not start")
        end
        return
    end
    local result = gimmick_shared.spawn_poll(copy.handle)
    if result == "pending" then
        return
    end
    if result == "failed" then
        fail(copy, "the game did not make it")
        return
    end
    if copy.cancelled then
        destroy(copy, result)
        copy.state = "removed"
        return
    end
    local gimmick = result:call("getComponent(System.Type)", sdk.typeof("app.GimmickBase"))
    if gimmick then
        gimmick:call("set_IsUnbreakable", not view.usable)
    end
    copy.go, copy.gimmick, copy.state = result, gimmick, "placed"
end

local function take_out(copy)
    if copy.state == "placed" and copy.go:call("get_Valid") then
        destroy(copy, copy.go)
        copy.state = "removed"
    elseif copy.state == "pending" then
        copy.cancelled = true
        if not copy.handle then
            copy.state = "removed"
        end
    else
        release(copy)
        copy.state = "removed"
    end
end

local function clear()
    local carry = next(view.copies) and carrying()
    if carry then
        carry:call("dropObject")    -- the game must not hold something that is taken away
    end
    for _, copy in pairs(view.copies) do
        take_out(copy)
    end
end

-- The folder of an object's file: AppSystem/Gimmick/Prefab/Door/gm80_001.pfb is "Door".
local function folder_of(path)
    return (path or ""):match("([^/]+)/[^/]+$") or "?"
end

local function is_throwable(name)
    for _, kind in ipairs(THROWABLES) do
        if name == kind or name:sub(1, #kind + 1) == kind .. "_" then
            return true
        end
    end
    return false
end

local function read_pages()
    local rows = json.load_file(FILE)
    if type(rows) ~= "table" or #rows == 0 then
        return nil
    end
    local by_folder, folders = { [THROWABLE] = {} }, {}
    for _, row in ipairs(rows) do
        local folder = folder_of(row.prefab)
        if not by_folder[folder] then
            by_folder[folder] = {}
            folders[#folders + 1] = folder
        end
        local list = by_folder[folder]
        list[#list + 1] = row
        if is_throwable(row.name) then
            table.insert(by_folder[THROWABLE], row)
        end
    end
    table.sort(folders)
    table.insert(folders, 1, THROWABLE)
    local result, size = {}, COLUMNS * ROWS
    for _, folder in ipairs(folders) do
        local list = by_folder[folder]
        local count = math.ceil(#list / size)
        for number = 1, count do
            local page = { folder = folder, number = number, of = count, rows = {} }
            for index = (number - 1) * size + 1, math.min(number * size, #list) do
                page.rows[#page.rows + 1] = list[index]
            end
            result[#result + 1] = page
        end
    end
    return result
end

-- Row by row from the north edge, which faces the circle dev_to_ring.lua takes the players to.
local function label_for(row)
    return known[row.name] and (row.name .. " - " .. known[row.name].name) or row.name
end

local function add(row, x, z)
    view.serial = view.serial + 1
    view.copies[view.serial] = {
        serial = view.serial, id = math.tointeger(row.id) or row.id, name = row.name, state = "waiting",
        label = label_for(row), pos = { x = x, y = MIDDLE.y, z = z },
    }
end

local function lay_out(page)
    for index, row in ipairs(page.rows) do
        local column, line = (index - 1) % COLUMNS, (index - 1) // COLUMNS
        add(row, MIDDLE.x + (column - (COLUMNS - 1) / 2) * GAP, MIDDLE.z + ((ROWS - 1) / 2 - line) * GAP)
    end
end

-- At the bottom: the mode's own line of text is at the top. `hint` is a second, smaller line.
local function show(api, text, hint)
    api.log.info(text)
    api.ui.show(WINDOW, {
        anchor = "bottom", input = "none", frame = false,
        { kind = "text", text = text },
        hint and { kind = "text", text = hint } or nil,
    })
    shown_until = os.clock() + SHOW_SECONDS
end

-- `skip`: to the first page of the next folder instead of the next page.
local function next_page(api, skip)
    pages = pages or read_pages()
    if not pages then
        show(api, "Press F10 first: it saves the list of objects F11 lays out")
        return
    end
    clear()
    view.single = nil
    local from = pages[view.page]
    view.page = view.page % (#pages + 1) + 1
    while skip and from and pages[view.page] and pages[view.page].folder == from.folder do
        view.page = view.page + 1
    end
    local page = pages[view.page]
    if not page then
        view.page = 0
        show(api, "The objects were taken away. F11 starts again from the first folder")
        return
    end
    view.usable = page.folder == THROWABLE
    lay_out(page)
    show(api, string.format("%s, page %d of %d (%d of %d in all): %d objects", page.folder, page.number, page.of,
        view.page, #pages, #page.rows), view.usable and "They can be picked up, thrown and broken"
        or "F11 next page, Shift+F11 next folder, Ctrl+F11 use them")
end

-- The next object of the current page, alone in the middle of the arena.
local function next_single(api)
    local page = pages and pages[view.page]
    if not page then
        show(api, "Choose a page with F11 first: Alt+F11 shows its objects one at a time")
        return
    end
    clear()
    view.single = (view.single or 0) % #page.rows + 1
    local row = page.rows[view.single]
    add(row, MIDDLE.x, MIDDLE.z)
    show(api, string.format("%s, page %d of %d: object %d of %d, %s", page.folder, page.number, page.of,
        view.single, #page.rows, label_for(row)), "Alt+F11 next object, F11 back to the whole pages")
end

-- Lets the objects on show be used and broken, or not any more.
local function switch_use(api)
    if next(view.copies) == nil then
        show(api, "Choose a page with F11 first: Ctrl+F11 lets its objects be used")
        return
    end
    view.usable = not view.usable
    for _, copy in pairs(view.copies) do
        if copy.state == "placed" and copy.gimmick and copy.go:call("get_Valid") then
            copy.gimmick:call("set_IsUnbreakable", not view.usable)
        end
    end
    show(api, view.usable and "The objects can be used now. Some may crash the game" or "The objects can't be used")
end

-- What the class of an object can do, once for each class: to find out how it explodes.
local described = {}
local function describe(copy)
    local class = copy.gimmick and copy.gimmick:get_type_definition()
    local name = class and class:get_full_name()
    if not name or described[name] then
        return
    end
    described[name] = true
    local depth = 0
    while class and depth < 4 and class:get_full_name() ~= "app.GimmickBase" do
        local found = {}
        for _, method in ipairs(class:get_methods()) do
            found[#found + 1] = method:get_name()
        end
        for _, field in ipairs(class:get_fields()) do
            found[#found + 1] = "." .. field:get_name()
        end
        log.info("[bossstrat] browser: " .. class:get_full_name() .. " has " .. table.concat(found, " "))
        class, depth = class:get_parent_type(), depth + 1
    end
end

-- The state of an object that was picked up, in words.
local function state_of(copy)
    if not copy.go:call("get_Valid") then
        return "gone"
    end
    local gimmick = copy.gimmick
    return string.format("%s, %s, %s", copy.go:call("get_DrawSelf") and "drawn" or "not drawn",
        gimmick and gimmick:call("get_IsBroken") and "broken" or "whole",
        gimmick and gimmick:call("get_IsUnbreakable") and "unbreakable" or "breakable")
end

-- Tells every change in an object once it was picked up.
local function report(copy)
    local state = state_of(copy)
    if state ~= copy.told then
        copy.told = state
        log.info(string.format("[bossstrat] browser: %s is %s, at %.1f, %.1f, %.1f", copy.label, state,
            copy.pos.x, copy.pos.y, copy.pos.z))
    end
end

-- Follows what happens to the objects: the names go with them, and the log tells which one was
-- picked up or broke.
local function follow()
    local carry = carrying()
    local object = carry and carry:get_field("Object")
    local held = object and object:get_address()
    for _, copy in pairs(view.copies) do
        if copy.state == "placed" then
            local valid = copy.go:call("get_Valid")
            if not valid or copy.gimmick and copy.gimmick:call("get_IsBroken") then
                if not copy.broken then
                    copy.broken = true
                    log.info("[bossstrat] browser: " .. copy.label .. " broke")
                end
            else
                local world = copy.go:call("get_Transform"):call("get_UniversalPosition")
                copy.pos = { x = world.x, y = world.y, z = world.z }
                local mine = held == copy.go:get_address()
                if mine and not copy.held then
                    copy.watched = true
                    log.info("[bossstrat] browser: " .. copy.label .. " picked up")
                    describe(copy)
                elseif copy.held and not mine then
                    log.info("[bossstrat] browser: " .. copy.label .. " let go")
                end
                copy.held = mine
            end
            if copy.watched then
                report(copy)
            end
        end
    end
end

-- Starts a few at a time, once the player is in the arena; drops what is gone.
local function advance()
    local making = 0
    for serial, copy in pairs(view.copies) do
        if copy.state == "removed" then
            view.copies[serial] = nil
        elseif copy.state == "pending" then
            making = making + 1
            if copy.cancelled then
                post(copy)
            end
        end
    end
    if not near_middle() then
        return
    end
    for serial = 1, view.serial do
        local copy = view.copies[serial]
        if making >= AT_ONCE then
            return
        end
        if copy and copy.state == "waiting" then
            copy.state = "pending"
            making = making + 1
            post(copy)
        end
    end
end

-- Whether the player stands among the rows (or near them) while any object is out.
local function among_objects()
    if next(view.copies) == nil then
        return false
    end
    local _, world = offset()
    if not world then
        return true
    end
    local half_x, half_z = (COLUMNS - 1) / 2 * GAP + MARGIN, (ROWS - 1) / 2 * GAP + MARGIN
    return math.abs(world.x - MIDDLE.x) <= half_x and math.abs(world.z - MIDDLE.z) <= half_z
end

function M.tick(api)
    local pressed = reframework:is_key_down(F11)
    if pressed and not down then
        if reframework:is_key_down(CTRL) then
            switch_use(api)
        elseif reframework:is_key_down(ALT) then
            next_single(api)
        else
            next_page(api, reframework:is_key_down(SHIFT))
        end
    end
    down = pressed
    advance()
    follow()
    view.blocking = not view.usable and among_objects()
    if shown_until and os.clock() > shown_until then
        shown_until = nil
        api.ui.hide(WINDOW)
    end
end

function M.stop()
    clear()
    view.page = 0
    view.single = nil
    view.blocking, view.usable = false, false
end

function M.draw()
    if not (draw and draw.world_to_screen) or next(view.copies) == nil then
        return
    end
    local shift, world = offset()
    if not shift then
        return
    end
    for _, copy in pairs(view.copies) do
        local color = not copy.broken and COLORS[copy.state]
        local dx, dz = copy.pos.x - world.x, copy.pos.z - world.z
        if color and dx * dx + dz * dz <= LABEL_DISTANCE * LABEL_DISTANCE then
            local at = draw.world_to_screen(Vector3f.new(copy.pos.x + shift.x, copy.pos.y + shift.y + LABEL_HEIGHT,
                copy.pos.z + shift.z))
            if at then
                local width = imgui.calc_text_size(copy.label).x
                draw.text(copy.label, at.x - width / 2 + 1, at.y + 1, SHADOW)
                draw.text(copy.label, at.x - width / 2, at.y, color)
            end
        end
    end
end

-- A new version of this file takes away what the last one made.
if view.module then
    clear()
    view.page = 0
end
view.module = M

-- Drawn by one callback; F9 only swaps what it runs.
if not view.drawing then
    view.drawing = true
    re.on_frame(function()
        _G.__bossstrat_gimmick_browser.module.draw()
    end)
end

return M
