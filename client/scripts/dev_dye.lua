-- Paints the gear every player wears, each piece by zones, with the colours the host keeps for their
-- class (scripts/prog_dyes.lua); the menu is in dev_dresser.lua. Each game paints all the bodies it
-- shows, its own player's and the others'. The first time a model is painted, the log gets its materials.

local access = require("coop/sync/puppet_bodies/access")
local enmity = require("mech_enmity")
local material_params = require("coop/forge/material_params")

local M = {}

local PIECES = { "helm", "tops", "pants", "mantle", "wp" }      -- folders of the models; skin and hair have others
-- A material is metal when its name has one of these, and cloth (or leather, bone...) when not.
-- Weapons' names tell nothing, so all of a weapon is one zone.
local METALS = { "iron", "metal", "steel", "scalemail", "chain", "plate", "gold", "silver", "bronze" }
local ZONES = { "metal", "cloth" }
-- The words in the names of parameters that belong to the game's effects, not to the material itself.
local EFFECTS = { "dirt", "wet", "snow", "poison", "petrif", "heat", "dust", "dragon", "corrupt", "brainwash", "blood",
    "velvet", "rim", "detail", "liquid", "oil", "burn", "freeze", "frost" }
local REPAINT_SECONDS = 0.5     -- the game builds the body again when the gear changes

-- Kept through F9, or the paint would pass for the gear's own colours.
-- own: the game's values, by model and material, then by parameter
local state = _G.__bossstrat_dye_values or { own = {} }
_G.__bossstrat_dye_values = state

local palette = {}      -- every colour, as the host tells them
local mine = {}         -- `worn` of this player's look
-- By player id:
-- worn: the colour { r, g, b, ... } of each piece's zones, by "piece zone"; none for its own
-- seen: what `worn` was made from
-- changed: whether it is still to be painted
-- next_paint: when to paint again
local looks = {}
local kinds = {}        -- what each material is, by model and name

local function player()
    local manager = sdk.get_managed_singleton("app.CharacterManager")
    return manager and manager:call("get_ManualPlayer")
end

-- An object and everything under it.
local function add_objects(list, go)
    list[#list + 1] = go
    local child = go:call("get_Transform"):call("get_Child")
    while child do
        add_objects(list, child:call("get_GameObject"))
        child = child:call("get_Next")
    end
end

local function piece_of(path)
    for _, piece in ipairs(PIECES) do
        if path:lower():find("/" .. piece .. "/", 1, true) then
            return piece
        end
    end
end

-- The meshes of the gear a character wears: { mesh, piece, path }, `path` those of its model and materials.
local function gear_meshes(chara)
    local objects, list, seen = {}, {}, {}
    add_objects(objects, chara:call("get_GameObject"))
    for _, hand in ipairs({ "get_RightWeapon", "get_LeftWeapon" }) do
        local weapon = chara:call(hand)
        if weapon then
            add_objects(objects, weapon:call("get_GameObject"))
        end
    end
    for _, go in ipairs(objects) do
        local mesh = go:call("getComponent(System.Type)", sdk.typeof("via.render.Mesh"))
        if mesh and not seen[mesh:get_address()] and mesh:call("get_MeshReady") and mesh:call("get_MaterialReady") then
            seen[mesh:get_address()] = true
            local model = mesh:call("getMesh")
            local path = model and tostring(model:call("get_ResourcePath")) or ""
            local look = mesh:call("get_Material")      -- two pieces can share a model and differ in this
            local piece = piece_of(path)
            if piece then
                list[#list + 1] = { mesh = mesh, piece = piece, path = path .. "|" .. (look and tostring(look:call("get_ResourcePath")) or "") }
            end
        end
    end
    return list
end

local function variables_of(mesh, material)
    local variables = {}
    for index = 0, mesh:call("getMaterialVariableNum", material) - 1 do
        variables[tostring(mesh:call("getMaterialVariableName", material, index))] = index
    end
    return variables
end

-- The parameter that colours a material, and the one that says how much, if it has it.
local function color_variables(variables)
    if variables.BaseColor then
        return variables.BaseColor
    elseif variables.ColorParam and variables.ColorParam_Influence_BaseColor then
        return variables.ColorParam, variables.ColorParam_Influence_BaseColor
    end
end

local function zone_of(piece, material)
    if piece == "wp" then
        return "whole"
    end
    for _, metal in ipairs(METALS) do
        if material:lower():find(metal, 1, true) then
            return "metal"
        end
    end
    return "cloth"
end

local function is_effect(name)
    for _, word in ipairs(EFFECTS) do
        if name:find(word, 1, true) then
            return true
        end
    end
    return false
end

-- What a material of a model is: its zone, its parameters by name, those that colour it if it can be
-- dyed, and the ones for its roughness and its metal. Read once, as there are about a hundred.
local function kind_of(api, item, material, name, key)
    local kind = kinds[key]
    if kind then
        return kind
    end
    local variables = variables_of(item.mesh, material)
    local color, influence = color_variables(variables)
    kind = { zone = zone_of(item.piece, name), variables = variables, rough = {}, metal = {} }
    kinds[key] = kind
    for variable, index in pairs(variables) do
        if index == color then
            kind.color = variable
        elseif index == influence then
            kind.influence = variable
        end
    end
    local found = {}
    for variable, index in pairs(variables) do
        local lower = variable:lower()
        local related = lower:find("rough", 1, true) or lower:find("metal", 1, true) or lower:find("extrapattern", 1, true)
        if related and not is_effect(lower) then
            if lower:find("color", 1, true) then
                found[#found + 1] = variable
            else
                found[#found + 1] = string.format("%s=%.2f", variable, item.mesh:call("getMaterialFloat", material, index))
                local list = lower:find("rough", 1, true) and kind.rough or lower:find("metal", 1, true) and kind.metal
                if list then
                    list[#list + 1] = variable
                end
            end
        end
    end
    table.sort(found)
    api.log.info("dye: " .. key .. ": " .. (color and kind.zone or "cannot be dyed") .. "; " .. table.concat(found, ", "))
    return kind
end

-- The values a material gets: a number, or a colour { r, g, b }, by parameter.
local function values_for(kind, chosen)
    local values = {}
    if not chosen then
        return values
    end
    if kind.color then
        values[kind.color] = chosen
        if kind.influence then
            values[kind.influence] = 1
        end
    end
    if chosen.finish then
        values.Enable_ExtraPatternMap, values.ExtraPatternMap_Color = 1, chosen
    end
    if chosen.finish == "chrome" then
        for _, name in ipairs(kind.rough) do
            values[name] = 0.05
        end
        for _, name in ipairs(kind.metal) do
            values[name] = 1
        end
    end
    return values
end

-- Writes the values, and the game's own where an earlier paint changed something else.
local function apply(mesh, material, kind, key, values)
    local own = state.own[key] or {}
    for name, value in pairs(values) do
        local index = kind.variables[name]
        if index and own[name] == nil then
            if type(value) == "table" then
                local now = mesh:call("getMaterialFloat4", material, index)
                own[name] = { r = now.x, g = now.y, b = now.z, a = now.w }
            else
                own[name] = mesh:call("getMaterialFloat", material, index)
            end
            state.own[key] = own
        end
    end
    for name, game in pairs(own) do
        local value, index = values[name] or game, kind.variables[name]
        if type(game) == "table" then
            material_params.set_float4(mesh, material, index, Vector4f.new(value.r, value.g, value.b, game.a))
        else
            material_params.set_float(mesh, material, index, value)
        end
    end
end

-- Gives every material of a body its zone's colour, or the game's own.
local function paint(api, chara, worn)
    for _, item in ipairs(gear_meshes(chara)) do
        for material = 0, item.mesh:call("get_MaterialNum") - 1 do
            local name = tostring(item.mesh:call("getMaterialName", material))
            local key = item.path .. "|" .. name
            local kind = kind_of(api, item, material, name, key)
            local place = item.piece .. " " .. kind.zone
            apply(item.mesh, material, kind, key, values_for(kind, worn[place]))
        end
    end
end

-- For a body that is no player's (hub_people.lua): `worn` as in `looks`, {} for its own colours.
M.paint = paint

-- The places in `worn` for a piece and a zone; nil means all of them.
local function places(piece, zone)
    local list = {}
    for _, each in ipairs(piece and { piece } or PIECES) do
        if each == "wp" then
            if not zone then
                list[#list + 1] = "wp whole"
            end
        else
            for _, part in ipairs(zone and { zone } or ZONES) do
                list[#list + 1] = each .. " " .. part
            end
        end
    end
    return list
end

function M.palette()
    return palette
end

-- The id of the colour a piece's zone has, "own" for its own and nil when its places differ.
function M.choice(piece, zone)
    local list = places(piece, zone)
    for _, place in ipairs(list) do
        if mine[place] ~= mine[list[1]] then
            return nil
        end
    end
    return mine[list[1]] and mine[list[1]].id or "own"
end

-- Asks the host for a colour, which then comes back in its table. `piece`: a name of PIECES, or nil for
-- all; `zone`: "metal", "cloth" or nil for both; `id`: a colour's, or "own".
function M.choose(api, piece, zone, id)
    api.mailbox.send(api.authority.pid(), "dye", { places = places(piece, zone), color = id ~= "own" and id or nil })
end

-- Takes what the host tells of a player into their look.
local function read(api, pid, look)
    local row = api.state.table("dye_box"):get(pid)
    if not row then
        return
    end
    local colors, told = {}, {}
    for _, color in ipairs(row.palette) do
        colors[color.id] = color
    end
    for index, place in ipairs(places()) do
        told[index] = row.worn[place] or "own"
    end
    local text = table.concat(told, ",")
    if text ~= look.seen then
        look.seen, look.worn, look.changed, look.next_paint = text, {}, true, 0
        for place, id in pairs(row.worn) do
            look.worn[place] = colors[id]
        end
    end
    return row.palette
end

function M.tick(api)
    local here = {}
    for _, player in ipairs(api.players.all()) do
        local look = looks[player.pid] or { worn = {}, next_paint = 0 }
        here[player.pid] = look
        local colors = read(api, player.pid, look)
        if player.me then
            palette, mine = colors or palette, look.worn
        end
        if (look.changed or next(look.worn)) and os.clock() >= look.next_paint then
            look.next_paint = os.clock() + REPAINT_SECONDS
            local body = enmity.body_of(api, player.pid)
            if body then
                look.changed = false
                paint(api, body, look.worn)
            end
        end
    end
    looks = here
end

function M.stop(api)
    looks, mine = {}, {}
    if not next(state.own) then
        return
    end
    local own = player()
    if own then
        paint(api, own, {})
    end
    for _, other in ipairs(access.party_puppets()) do
        if other.pi == 0 and other.chara:call("get_Valid") then
            paint(api, other.chara, {})
        end
    end
end

return M
