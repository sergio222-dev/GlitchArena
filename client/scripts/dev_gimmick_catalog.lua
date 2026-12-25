-- For finding objects to build with: F10 lists every object the game's own catalog can
-- create, in reframework/data/bossstrat_gimmicks.json. api.gimmicks only places the few
-- in DD2gether's list (coop/modes/gimmick_catalog.lua), but the game creates any object
-- of its catalog the same way, so this shows what else there is. Each entry has its
-- GimmickID name, the file it is made from and whether api.gimmicks already takes it.
-- It only reads. To take it out, delete this file and its two lines in init.lua.
--
-- The catalog is reached through the game's GenerateManager, as DD2gether does in
-- coop/sync/gimmicks/shared.lua, so an update could break it: then F10 only says so.

local api_list = require("coop/modes/gimmick_catalog")

local M = {}

local F10 = 0x79
local WINDOW = "gimmick_catalog"
local FILE = "bossstrat_gimmicks.json"
local SHOW_SECONDS = 10
-- Words in a file's path that may mean something to climb or stand on.
local HINTS = { "ladder", "stair", "step", "tower", "scaffold", "bridge", "plank", "platform", "wall", "lift",
    "elevator", "rope", "cliff", "rock", "pillar", "crate", "box", "board" }

local down = false
local shown_until

-- The names of app.GimmickID, by value.
local function names_by_value()
    local names = {}
    for _, field in ipairs(sdk.find_type_definition("app.GimmickID"):get_fields()) do
        if field:is_static() then
            local value = field:get_data(nil)
            if type(value) == "number" then
                names[value] = field:get_name()
            end
        end
    end
    return names
end

local function catalog()
    local generate = sdk.get_managed_singleton("app.GenerateManager")
    local control = generate and generate:get_field("_CatalogCtrl")
    local gimmicks = control and control:get_field("_GimmickCatalog")
    return gimmicks and gimmicks:get_field("<MergedCatalog>k__BackingField")
end

-- The file the object is made from, or nil when the game hasn't said.
local function prefab_path(entry)
    local ok, path = pcall(function()
        local controller = entry and entry:get_field("_Item")
        local prefab = controller and controller:get_field("_Item")
        return prefab and prefab:call("get_Path")
    end)
    return ok and type(path) == "string" and path ~= "" and path or nil
end

local function hints_of(text)
    local found = {}
    local lower = (text or ""):lower()
    for _, word in ipairs(HINTS) do
        if lower:find(word, 1, true) then
            found[#found + 1] = word
        end
    end
    return found
end

local function list()
    local dictionary = catalog()
    if not dictionary then
        return nil, "the game's catalog of objects was not found (an update may have moved it)"
    end
    local names = names_by_value()
    local rows, hinted, in_api = {}, 0, 0
    local items = dictionary:call("GetEnumerator")
    while items:call("MoveNext") do
        local current = items:call("get_Current")
        local id = current:get_field("key")
        local name = names[id] or tostring(id)
        local path = prefab_path(current:get_field("value"))
        local hints = hints_of(path)
        if #hints > 0 then
            hinted = hinted + 1
        end
        local listed = api_list[name]
        if listed then
            in_api = in_api + 1
        end
        rows[#rows + 1] = { id = id, name = name, prefab = path, in_api = listed ~= nil,
            api_name = listed and listed.name or nil, hints = hints }
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    json.dump_file(FILE, rows)
    return string.format("%d objects in the game's catalog (%d already in api.gimmicks, %d with a hint) saved in %s",
        #rows, in_api, hinted, FILE)
end

local function dump(api)
    local ok, text, reason = pcall(list)
    if not ok then
        text = "F10 failed: " .. tostring(text)
    elseif not text then
        text = "F10 failed: " .. tostring(reason)
    end
    api.log.info(text)
    api.ui.show(WINDOW, {
        anchor = "center", input = "none", frame = false,
        { kind = "text", text = text },
    })
    shown_until = os.clock() + SHOW_SECONDS
end

function M.tick(api)
    local pressed = reframework:is_key_down(F10)
    if pressed and not down then
        dump(api)
    end
    down = pressed
    if shown_until and os.clock() > shown_until then
        shown_until = nil
        api.ui.hide(WINDOW)
    end
end

return M
