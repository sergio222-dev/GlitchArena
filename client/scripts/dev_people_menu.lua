-- F2, where the mode is made, alone and between fights: the people of the room (hub_people.lua), to add others of the game,
-- change what they wear, its colours and where they stand. The design is the board "People and their
-- clothes" of the canvas in odd/tasks/roadmap.md. To take it out, delete this file,
-- dev_people_camera.lua and its lines in init.lua.
--
-- Stopping on a row shows it on the person; choosing it keeps it in the draft; OK saves the draft.

local camera = require("dev_people_camera")
local dye = require("dev_dye")
local hub = require("hub_people")
local human_fit = require("coop/forge/human_fit")
local lane = require("coop/core/hook_lane")
local people = require("core_people")
local raycast = require("coop/core/raycast")
local safe_state = require("coop/core/safe_state")
local scene = require("scene_intro")
local ui = require("coop/modes/ui")

local M = {}

local F2 = 0x71
local WINDOW = "people_menu"
local LIST_SIZE, EDIT_SIZE = { w = 0.3, h = 0.6 }, { w = 0.4, h = 0.85 }   -- shares of the screen
local BATCH = 100               -- names read in one go
local AHEAD, ASIDE = 2.5, 1.2   -- metres from the player for someone new, away from the camera and the menu
local NEAR = 1.2                -- metres from the player for someone brought
local TURN = 30                 -- degrees
local STOP_SECONDS = 0.15       -- on a row of clothes before they are tried on
local MEET_SECONDS = 0.5        -- on a name before that person is made
local SETTLE_SECONDS = 0.3      -- after someone is moved, before the camera goes round them
local OWN, NOTHING = "own", human_fit.NONE
local LETTERS = { "A-C", "D-F", "G-J", "K-M", "N-R", "S-Z" }   -- the last one takes what is no letter too
-- view: of dev_people_camera.lua; dyed: whether dev_dye.lua can paint it
local TABS = {
    { id = "helm", label = "Head", view = "head", dyed = true },
    { id = "facewear", label = "Face", view = "head" },
    { id = "tops", label = "Chest", view = "chest", dyed = true },
    { id = "pants", label = "Legs", view = "legs", dyed = true },
    { id = "mantle", label = "Cloak", view = "body", dyed = true },
    { id = "backpack", label = "Bag", view = "body" },
    { id = "hair", label = "Hair", view = "head" },
    { id = "beard", label = "Beard", view = "head" },
    { id = "place", label = "Pose", view = "body" },
}
-- Actions the game's own people do for as long as they are left to; the names are ours.
local POSES = {
    { id = "IdleBiasRight01", label = "Weight on one leg" },
    { id = "IdleCrossArms01", label = "Arms crossed" },
    { id = "IdleThinking01", label = "Thinking" },
    { id = "IdleThinking02", label = "Thinking, another way" },
    { id = "LivIdleCounter04Loop", label = "At a counter" },
    { id = "Guard01", label = "On guard" },
    { id = "RolGuard", label = "On guard, second" },
    { id = "RolGuard02Idle", label = "On guard, third" },
    { id = "LivTiredIdle", label = "Tired" },
    { id = "ScaredStanding", label = "Scared" },
    { id = "RolSpeech", label = "Giving a speech" },
    { id = "RolRitualing", label = "In a ritual" },
    { id = "LivSitOnTheGround", label = "Sitting on the ground" },
    { id = "SitOnChairLoop", label = "Sitting on a chair (not included)" },
    { id = "RolBrothelPipe", label = "With a pipe" },
    { id = "RolBrothelFan", label = "With a fan" },
    { id = "RolBrush01", label = "Brushing" },
    { id = "RolBrush02", label = "Brushing, another way" },
    { id = "RolPlant", label = "With the plants" },
    { id = "RolDancing0175Bpm", label = "Dancing, slow" },
    { id = "RolDancing0275Bpm", label = "Dancing, slow, second" },
    { id = "RolDancing0365Bpm", label = "Dancing, slow, third" },
    { id = "RolDancing0465Bpm", label = "Dancing, slow, fourth" },
    { id = "RolDancing05110Bpm", label = "Dancing, fast" },
}
local ZONES = { { id = "both", label = "Everything" }, { id = "metal", label = "Metal" }, { id = "cloth", label = "Cloth and leather" } }

local names                     -- { { id, name } }, sorted; nil until they are read
local reading = false
local screen                    -- nil while closed, "list", "add" or "edit"
local changed = false           -- whether the window must be drawn again
local focus                     -- the row to stop on at the next drawing, or nil to leave it
local down = false
local status
local hover = {}                -- { value, since, done }: the row the player is stopped on
local listed                    -- how many of the list were there at the last look
local letter = 1
local met                       -- the row of `names` that is out to be seen, while adding
local edit                      -- { person, new, spot, draft, pose, tab, front, colours, zone, all, sure, ... }: spot is
                                -- where they were, front the way they faced

local function say(text)
    log.info("[bossstrat] people menu: " .. text)
    status, changed = text, true
end

local function pick(list, id)
    for index, each in ipairs(list) do
        if each.id == id then
            return each, index
        end
    end
end

-- ── the names of the game's people ──────────────────────────────────────────

local function unsigned(value)
    return math.tointeger(value) & 0xFFFFFFFF
end

local function collect()
    local manager = sdk.get_managed_singleton("app.NPCManager")
    local holders = manager and manager:call("get_NPCHolder_FullList")
    if not holders then
        error("the game has no list of people here")
    end
    local ids, found = people.ids(), {}
    for index = 0, holders:call("get_Count") - 1 do
        local holder = safe_state.item_at(holders, index)
        local cid = holder and holder:get_field("CharaID")
        local id = cid and ids[unsigned(cid)]
        if id and people.is_person(id) and not found[id] then
            found[id] = true
            found[#found + 1] = { id = id, cid = cid }
        end
    end
    return found
end

-- The game keeps discarded people as "#Rejected#", and pawns among them.
local function is_name(name)
    return type(name) == "string" and name:find("%S") and not name:find("[#<]") and not name:find("Pawn%d*$")
end

-- Reads them a few at a time, on the game's own turn.
local function read_names()
    if names or reading then
        return
    end
    reading = true
    local found, reader, at
    local kept = {}
    local function step()
        local ok, reason = pcall(function()
            if not found then
                found, at = collect(), 0
                reader = sdk.find_type_definition("app.GUIBase"):get_method("getName(app.CharacterID)")
            end
            for index = at + 1, math.min(at + BATCH, #found) do
                local name = reader:call(nil, found[index].cid)
                if is_name(name) then
                    kept[#kept + 1] = { id = found[index].id, name = name }
                end
            end
            at = at + BATCH
        end)
        if not ok then
            reading = false
            say("the names cannot be read: " .. tostring(reason))
        elseif at < #found then
            lane.post(step, "bossstrat:people names")
        else
            table.sort(kept, function(a, b)
                if a.name ~= b.name then
                    return a.name < b.name
                end
                return a.id < b.id
            end)
            reading, names, changed = false, kept, true
            log.info(string.format("[bossstrat] people menu: %d names of %d people", #names, #found))
        end
    end
    if not lane.post(step, "bossstrat:people names") then
        reading = false
        say("the names cannot be read now")
    end
end

local function letter_of(name)
    local first = name:sub(1, 1):upper()
    for index, range in ipairs(LETTERS) do
        if first >= range:sub(1, 1) and first <= range:sub(3, 3) then
            return index
        end
    end
    return #LETTERS
end

-- ── places ──────────────────────────────────────────────────────────────────

local function player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local me = characters and characters:call("get_ManualPlayer")
    return me and me:call("get_Valid") and me or nil
end

-- On the floor at x, z metres from the player, facing `yaw`.
local function spot_at(me, x, z, yaw)
    local transform = me:call("get_Transform")
    local here, world = transform:call("get_Position"), transform:call("get_UniversalPosition")
    local above = Vector3f.new(here.x + x, here.y + 1.5, here.z + z)
    local floor = raycast.first_hit(above, above - Vector3f.new(0, 6, 0))
    return { x = world.x + x, y = world.y + (floor and floor.y - here.y or 0), z = world.z + z, yaw = yaw }
end

-- For someone new: in front of the player as the camera sees it, to the left, facing the camera.
local function in_view()
    local me, view = player(), scene.camera_transform()
    if not (me and view) then
        return nil
    end
    local here, from = me:call("get_Transform"):call("get_Position"), view:call("get_Position")
    local dx, dz = here.x - from.x, here.z - from.z
    local length = math.max(math.sqrt(dx * dx + dz * dz), 0.01)
    dx, dz = dx / length, dz / length
    return spot_at(me, dx * AHEAD + dz * ASIDE, dz * AHEAD - dx * ASIDE, math.deg(math.atan(-dx, -dz)))
end

-- A step ahead of the player, facing them.
local function before_player()
    local me = player()
    if not me then
        return nil
    end
    local front = me:call("get_Transform"):call("get_AxisZ")
    local length = math.max(math.sqrt(front.x ^ 2 + front.z ^ 2), 0.01)
    local x, z = front.x / length, front.z / length
    return spot_at(me, x * NEAR, z * NEAR, math.deg(math.atan(-x, -z)))
end

-- ── what a row does to the draft ────────────────────────────────────────────

local function tab_of()
    return pick(TABS, edit.tab)
end

-- The clothes for a part, by name; those without one only when asked for, or when none has.
local function styles_of(part)
    local named, others = {}, {}
    for _, row in ipairs(human_fit.styles(part)) do
        table.insert(row.name ~= "" and named or others, row)
    end
    table.sort(named, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.style < b.style
    end)
    local only_others = #named == 0
    if edit.all or only_others then
        table.move(others, 1, #others, #named + 1, named)
    end
    return named, #others > 0 and not only_others
end

-- The style worn at a part in the draft, its own included.
local function style_now()
    local choice = edit.draft[edit.tab]
    return choice and choice.style or people.own_style(edit.person.id, edit.tab)
end

local function variants_now()
    local style = style_now()
    local row = style and style ~= NOTHING and human_fit.style(edit.tab, style)
    return row and row.variants or {}
end

local function zones()
    return edit.zone == "both" and { "metal", "cloth" } or { edit.zone }
end

-- The draft with a row of the tab's list applied.
local function with(value)
    local draft = hub.copy(edit.draft)
    local choice = draft[edit.tab] or {}
    if not edit.colours then
        if value ~= (choice.style or OWN) then
            choice.style, choice.variant = value ~= OWN and value or nil, nil
        end
    elseif value:find("^variant ") then
        choice.style, choice.variant = style_now(), math.tointeger(tonumber(value:match("%d+")))
    else
        local color = value ~= OWN and pick(dye.palette(), value) or nil
        choice.dye = choice.dye or {}
        for _, zone in ipairs(zones()) do
            choice.dye[zone] = color and { id = color.id, name = color.name, r = color.r, g = color.g, b = color.b,
                finish = color.finish } or nil
        end
        if value == OWN then
            choice.variant = nil
        end
        if next(choice.dye) == nil then
            choice.dye = nil
        end
    end
    draft[edit.tab] = next(choice) and choice or nil
    return draft
end

-- The rows of the tab's list that the draft has, by id; on the last tab, the pose.
local function worn_rows()
    if edit.tab == "place" then
        return { [edit.pose or OWN] = true }
    end
    local choice = edit.draft[edit.tab] or {}
    if not edit.colours then
        return { [choice.style or OWN] = true }
    end
    local worn, list = {}, zones()
    local first = choice.dye and choice.dye[list[1]]
    for _, zone in ipairs(list) do
        local color = choice.dye and choice.dye[zone]
        if (color and color.id) ~= (first and first.id) then
            first = nil
        end
    end
    if first then
        worn[first.id] = true
    end
    if choice.variant then
        worn["variant " .. choice.variant] = true
    end
    if next(worn) == nil and not choice.dye then
        worn[OWN] = true
    end
    return worn
end

-- ── the windows ─────────────────────────────────────────────────────────────

local function button(id, label, disabled, color)
    return { kind = "button", id = id, label = label, disabled = disabled or nil, color = color }
end

local function list_window()
    local options = {}
    for _, person in ipairs(hub.list()) do
        options[#options + 1] = { id = person.id, label = person.name, detail = people.body(person.id) and "" or "not here" }
    end
    return {
        title = "People of the room", anchor = "right", input = "hold", closable = true, size = LIST_SIZE,
        #options > 0 and { kind = "list", id = "row", rows = "fill", options = options } or { kind = "text", text = "Nobody yet" },
        { kind = "text", text = status or "Choose one to edit them." },
        { kind = "row", button("add", "Add a person"), button("exit", "Exit") },
    }
end

local function add_window(api)
    local tabs, options = {}, {}
    for index, range in ipairs(LETTERS) do
        tabs[index] = { id = tostring(index), label = range }
    end
    for _, row in ipairs(names or {}) do
        if letter_of(row.name) == letter then
            local there = hub.get(row.id) ~= nil
            options[#options + 1] = { id = row.id, label = row.name, detail = there and "in the room" or row.id,
                color = there and api.hud.GREEN or nil }
        end
    end
    return {
        title = "Add a person", anchor = "right", input = "hold", closable = true, size = EDIT_SIZE,
        { kind = "tabs", id = "letter", value = tostring(letter), tabs = tabs },
        #options > 0 and { kind = "list", id = "row", rows = "fill", options = options }
            or { kind = "text", text = names and "Nobody with these letters" or "Reading the names..." },
        { kind = "text", text = status or "Stop on a name to see them. Choose it to add them." },
        { kind = "row", button("home", "Back") },
    }
end

local GENDERS = { m = "male bodies", f = "female bodies" }

local function clothes_options(api)
    local own = people.own_style(edit.person.id, edit.tab)
    local options = {
        { id = OWN, label = "Their own" .. (own and ": " .. (own == NOTHING and "nothing" or people.style_name(edit.tab, own)) or "") },
        { id = NOTHING, label = "Nothing" },
    }
    for _, row in ipairs((styles_of(edit.tab))) do
        options[#options + 1] = { id = row.style, label = people.style_name(edit.tab, row.style), detail = GENDERS[row.genders] }
    end
    return options
end

local function colour_options()
    local options = { { id = OWN, label = "Their own" } }
    for _, number in ipairs(variants_now()) do
        options[#options + 1] = { id = "variant " .. math.tointeger(number), label = "The game's colour " .. math.tointeger(number) }
    end
    for _, color in ipairs(tab_of().dyed and dye.palette() or {}) do
        options[#options + 1] = { id = color.id, label = color.name }
    end
    return options
end

local function edit_window(api)
    local tab = tab_of()
    local tabs = {}
    for index, each in ipairs(TABS) do
        tabs[index] = { id = each.id, label = each.label .. ((edit.draft[each.id] or each.id == "place" and edit.pose) and " *" or "") }
    end
    local window = {
        title = edit.person.name, anchor = "right", input = "hold", closable = true, size = EDIT_SIZE,
        { kind = "tabs", id = "tab", value = edit.tab, tabs = tabs },
    }
    if tab.id == "place" then
        local worn, options = worn_rows(), { { id = OWN, label = "Just standing" } }
        table.move(hub.copy(POSES), 1, #POSES, 2, options)
        for _, option in ipairs(options) do
            if worn[option.id] then
                option.color, option.detail = api.hud.GREEN, "chosen"
            end
        end
        window[#window + 1] = { kind = "list", id = "row", rows = "fill", options = options }
        window[#window + 1] = { kind = "text", text = "Stopping on a pose tries it. Choose it to keep it." }
        window[#window + 1] = { kind = "row", button("bring", "Bring in front of me"), button("left", "Turn left"), button("right", "Turn right") }
        window[#window + 1] = { kind = "row", button("remove", edit.sure and "Yes, remove them" or "Remove from the room", false, api.hud.RED) }
    else
        local options = edit.colours and colour_options() or clothes_options(api)
        local worn = worn_rows()
        for _, option in ipairs(options) do
            if worn[option.id] then
                option.color, option.detail = api.hud.GREEN, "worn"
            end
        end
        local can_colour = tab.dyed or #variants_now() > 0
        window[#window + 1] = { kind = "row", button("clothes", "Clothes", false, not edit.colours and api.hud.GREEN or nil),
            button("colours", "Colours", not can_colour, edit.colours and api.hud.GREEN or nil) }
        if edit.colours and tab.dyed then
            local row = { kind = "row" }
            for index, zone in ipairs(ZONES) do
                row[index] = button(zone.id, zone.label, false, edit.zone == zone.id and api.hud.GREEN or nil)
            end
            window[#window + 1] = row
        end
        window[#window + 1] = { kind = "list", id = "row", rows = "fill", options = options }
        window[#window + 1] = { kind = "text", text = "Stopping on a row tries it on. Choose it to keep it." }
        local row = { kind = "row", button("left", "Turn left"), button("right", "Turn right") }
        local _, more = styles_of(edit.tab)
        if not edit.colours and more then
            table.insert(row, 1, button("all", edit.all and "Only with a name" or "Show all"))
        end
        window[#window + 1] = row
    end
    window[#window + 1] = { kind = "row", button("ok", "OK: save", false, api.hud.GREEN), button("cancel", "Cancel") }
    return window
end

local function entry_of()
    for _, entry in ipairs(ui.windows()) do
        if entry.kind == ui.LOCAL and entry.id == WINDOW then
            return entry
        end
    end
end

local function show(api)
    api.ui.show(WINDOW, screen == "edit" and edit_window(api) or screen == "add" and add_window(api) or list_window())
    if focus then
        local entry = entry_of()
        if entry then
            ui.select(entry, { element = "row", value = focus })
            hover = { value = focus, since = os.clock(), done = true }  -- the player has not moved to it
        end
        focus = nil
    end
end

-- The row the player is stopped on: its value, and for how long.
local function stopped_on()
    local entry = entry_of()
    local target = entry and ui.selected(entry)
    local value = target and target.element == "row" and target.value or nil
    if value ~= hover.value then
        hover = { value = value, since = os.clock() }
    end
    return value, os.clock() - (hover.since or 0)
end

-- ── going from one to another ───────────────────────────────────────────────

local function forget_met()
    if met and not hub.get(met.id) then
        people.release(met.id)
    end
    met = nil
end

local function go(to)
    forget_met()
    screen, status, hover, changed = to, nil, {}, true
end

-- The row of the tab to stop on: what is worn, or the player would try on the first one.
local function focus_worn()
    hub.show(edit.person.id, edit.draft)        -- without what was only being tried
    hub.show_pose(edit.person.id, edit.pose or false)
    focus = OWN
    for id in pairs(worn_rows()) do
        focus = id
    end
    hover, changed = {}, true
end

local function start_edit(person, new)
    go("edit")
    edit = { person = person, new = new, spot = hub.copy(person.spot), draft = hub.copy(person.outfit), pose = person.pose, tab = new and "place" or "tops",
        front = person.spot.yaw, zone = "both" }
    focus_worn()
end

-- Leaves things as they were.
local function cancel()
    local person = edit.person
    if edit.new then
        hub.remove(person.id)
    else
        hub.show(person.id, nil)
        hub.show_pose(person.id, nil)
        local spot, was = person.spot, edit.spot
        if spot.x ~= was.x or spot.y ~= was.y or spot.z ~= was.z or spot.yaw ~= was.yaw then
            hub.move(person.id, was)
        end
    end
    edit = nil
end

local function keep(api)
    local person = edit.person
    person.outfit, person.pose = edit.draft, edit.pose
    hub.show(person.id, nil)
    hub.show_pose(person.id, nil)
    local kept = hub.save()
    api.log.info("people menu: saved " .. person.id .. " " .. person.name)
    focus = person.id
    edit = nil
    go("list")
    status = kept and "Saved in the mode." or "It could not be saved: see the log."
end

local function close(api)
    if edit then
        cancel()
    end
    forget_met()
    screen, hover, status, focus = nil, {}, nil, nil
    camera.close()
    api.ui.hide(WINDOW)
end

local function turn(way)
    local spot = hub.copy(edit.person.spot)
    spot.yaw = (spot.yaw + way * TURN) % 360
    hub.move(edit.person.id, spot)
end

local function on_edit(api, event)
    local element, value = event.element, event.value
    if element ~= "remove" and edit.sure then
        edit.sure, changed = false, true
    end
    if element == "tab" then
        edit.tab, edit.colours = value, edit.colours and pick(TABS, value).dyed or false
        focus_worn()
    elseif element == "row" and edit.tab == "place" then
        edit.pose = value ~= OWN and value or nil
        hub.show_pose(edit.person.id, edit.pose or false)
        focus, changed = value, true
    elseif element == "row" then
        edit.draft = with(value)
        hub.show(edit.person.id, edit.draft)
        focus, changed = value, true
    elseif element == "clothes" or element == "colours" then
        edit.colours = element == "colours"
        focus_worn()
    elseif pick(ZONES, element) then
        edit.zone = element
        focus_worn()
    elseif element == "all" then
        edit.all = not edit.all
        focus_worn()
    elseif element == "left" or element == "right" then
        turn(element == "left" and -1 or 1)
    elseif element == "bring" then
        local spot = before_player()
        if spot then
            hub.move(edit.person.id, spot)
            edit.front, edit.film_again = spot.yaw, os.clock() + SETTLE_SECONDS
        end
    elseif element == "remove" and not edit.sure then
        edit.sure, changed = true, true
    elseif element == "remove" then
        api.log.info("people menu: removed " .. edit.person.id .. " " .. edit.person.name)
        hub.remove(edit.person.id)
        hub.save()
        edit = nil
        go("list")
    elseif element == "ok" then
        keep(api)
    elseif element == "cancel" then
        focus = not edit.new and edit.person.id or nil
        cancel()
        go("list")
    end
end

local function on_event(api, event)
    if event.closed and screen == "list" or event.element == "exit" then
        close(api)
    elseif event.closed then        -- back: one step
        if edit then
            cancel()
        end
        go("list")
    elseif screen == "edit" then
        on_edit(api, event)
    elseif event.element == "add" then
        go("add")
        camera.close()
        read_names()
    elseif event.element == "home" then
        go("list")
    elseif event.element == "letter" then
        letter = tonumber(event.value)
        go("add")
    elseif event.element == "row" and screen == "list" then
        start_edit(hub.get(event.value), false)
    elseif event.element == "row" and hub.get(event.value) then
        start_edit(hub.get(event.value), false)
    elseif event.element == "row" then
        local row = pick(names, event.value)
        local spot = met and met.id == row.id and people.spot(row.id) or in_view()
        if spot then
            local person = { id = row.id, name = row.name, spot = hub.copy(spot), outfit = {} }
            hub.add(person)     -- before going, so that whoever is out stays
            start_edit(person, true)
        end
    end
end

local function open(api)
    screen, status, changed, hover = "list", nil, true, {}
    camera.mend()
    api.ui.on(WINDOW, function(event)
        if screen then
            on_event(api, event)
        end
    end)
end

-- ── each frame ──────────────────────────────────────────────────────────────

local function tick_list()
    local here = 0
    for _, person in ipairs(hub.list()) do
        here = here + (people.body(person.id) and 1 or 0)
    end
    if here ~= listed then
        listed, changed = here, true
    end
    local id = stopped_on()
    local person = id and hub.get(id)
    local body = person and people.body(id)
    if body then
        camera.look(body, "body", person.spot.yaw)
    end
end

-- Makes whoever the player is stopped on, once the last one is gone.
local function tick_add()
    local id, seconds = stopped_on()
    if met and met.id ~= id and id then
        people.release(met.id)
        if not people.has(met.id) then
            met = nil
        end
    elseif not met and id and seconds >= MEET_SECONDS and not hub.get(id) and not people.has(id) then
        local row = pick(names, id)
        if people.want(id, in_view, function(what, text)
            if what ~= "there" then
                say(row.name .. " " .. text)
            end
        end) then
            met, status, changed = row, nil, true
        end
    end
end

local function tick_edit()
    local value, seconds = stopped_on()
    if not hover.done and (value == nil or seconds >= STOP_SECONDS) then
        hover.done = true
        if edit.tab == "place" then
            hub.show_pose(edit.person.id, (value or edit.pose or OWN) ~= OWN and (value or edit.pose))
        else
            hub.show(edit.person.id, value and with(value) or edit.draft)
        end
    end
    local body = people.body(edit.person.id)
    if body then
        if not edit.seen then       -- what they came with is known now
            edit.seen, changed = true, true
        end
        if edit.film_again and os.clock() >= edit.film_again then
            edit.film_again = nil
            camera.again()
        end
        camera.look(body, tab_of().view, edit.front)
    end
end

local function allowed(api)
    return people.works and api.players.count() == 1 and api.state.table("trainer"):get("now") ~= nil
end

function M.tick(api)
    local problem = camera.problem()
    if problem then
        api.log.info("people menu: the camera stays with the player: " .. problem)
    end
    local pressed = reframework:is_key_down(F2)
    if pressed and not down then
        if screen then
            close(api)
        elseif not hub.can_edit() then
            api.log.info("people menu: F2 only works where the mode is made")
        elseif allowed(api) then
            open(api)
        else
            api.log.info("people menu: F2 only works alone and between fights")
        end
    end
    down = pressed
    if screen and not allowed(api) then
        close(api)
    end
    if not screen then
        return
    end
    if changed then
        changed = false
        show(api)
    end
    if screen == "edit" then
        tick_edit()
    elseif screen == "add" then
        tick_add()
    else
        tick_list()
    end
end

function M.stop(api)
    close(api)
end

return M
