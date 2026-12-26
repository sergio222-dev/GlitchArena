-- Hangs this player's trophies on the room's wall: the models of weapons, one for each boss they
-- have beaten (scripts/prog_trophies.lua). Only this game shows them, so every player sees
-- their own wall. They are not solid.
--
-- A model is put flat against the wall by its box: its thinnest side is its depth and its
-- longest its height. The hand that holds it is at its origin, behind a shield and over most
-- of it, which tells its front and its top.
--
-- The models come from DD2gether's own weapon looks, so an update could break this.

local lane = require("coop/core/hook_lane")
local forge_objects = require("coop/forge/forge_objects")
local model_loader = require("coop/forge/model_loader")
local raycast = require("coop/core/raycast")
local skin_rig = require("coop/forge/skin_rig")
local weapon_models = require("coop/forge/weapon_models")

local M = {}

local HOLDER = "room_bench"     -- the tag of the object they hang from, which the game keeps in place
local OBJECT = "BossStratTrophy"
local LOAD_SECONDS = 20         -- how long a model may take
local GAP = 0.03                -- metres between the wall and the model
local LOOK = 2                  -- metres in front of the wall it is looked for from
local BUMP = 0.6                -- metres; anything further from the wall's place is not the wall

-- By boss name: { row, key, state, since, holder, loader, holders, go, mesh }, with state "loading",
-- "building", "hung" or "failed". Kept in _G so that F9 can take down what the last version hung.
local hung = _G.__bossstrat_trophies or {}
_G.__bossstrat_trophies = hung
local asked = false             -- whether a step of the work is on its way

local function drop(name)
    local trophy = hung[name]
    hung[name] = nil
    if trophy.go then
        if trophy.go:get_Valid() then
            forge_objects.destroy(trophy.go)
        end
        trophy.go:release()
        trophy.mesh:release()
    end
    for _, holder in ipairs(trophy.holders or {}) do
        holder:release()
    end
    if trophy.loader then
        model_loader.release(trophy.loader)
    end
end

local function model_of(weapon)
    for _, model in ipairs(weapon_models) do
        if model.id == weapon then
            return model
        end
    end
end

local function key_of(row)
    return string.format("%s %.2f %.2f %.2f %.2f", row.weapon, row.x, row.y, row.z, row.height)
end

local function bench(api)
    local view = _G.__mode_gimmicks_view
    for id in api.gimmicks.each(HOLDER) do
        for _, copy in pairs(view and view.copies or {}) do
            if copy.id == id and copy.state == "placed" and copy.go and copy.go:get_Valid() then
                return copy.go
            end
        end
    end
end

-- The quaternion of a turn, from where it takes x, y and z.
local function quaternion(x, y, z)
    local w = 1 + x[1] + y[2] + z[3]
    if w > 0.001 then
        local s = 2 * math.sqrt(w)
        return s / 4, (y[3] - z[2]) / s, (z[1] - x[3]) / s, (x[2] - y[1]) / s
    elseif x[1] > y[2] and x[1] > z[3] then
        local s = 2 * math.sqrt(1 + x[1] - y[2] - z[3])
        return (y[3] - z[2]) / s, s / 4, (y[1] + x[2]) / s, (z[1] + x[3]) / s
    elseif y[2] > z[3] then
        local s = 2 * math.sqrt(1 + y[2] - x[1] - z[3])
        return (z[1] - x[3]) / s, (y[1] + x[2]) / s, s / 4, (z[2] + y[3]) / s
    end
    local s = 2 * math.sqrt(1 + z[3] - x[1] - y[2])
    return (x[2] - y[1]) / s, (z[1] + x[3]) / s, (z[2] + y[3]) / s, s / 4
end

-- How a model with its box from `low` to `high` hangs from a wall that looks towards -z:
-- its size, its turn (w, x, y, z), and where its origin goes from the middle of its back.
function M.fit(low, high, height)
    local sides, centre, axes = {}, {}, { 1, 2, 3 }
    for n = 1, 3 do
        sides[n], centre[n] = high[n] - low[n], (low[n] + high[n]) / 2
    end
    table.sort(axes, function(a, b)
        return sides[a] < sides[b]
    end)
    local deep, wide, long = axes[1], axes[2], axes[3]
    local turned = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
    turned[deep][3] = centre[deep] >= 0 and -1 or 1     -- its front, away from the wall
    turned[long][2] = centre[long] > 0 and -1 or 1      -- its far end, down
    -- the third way is what keeps it from being mirrored
    local a, b = turned[wide % 3 + 1], turned[(wide + 1) % 3 + 1]
    turned[wide] = { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
    local size = height / sides[long]
    local origin = { 0, 0, -sides[deep] / 2 * size }
    for n = 1, 3 do
        for axis = 1, 3 do
            origin[axis] = origin[axis] - turned[n][axis] * centre[n] * size
        end
    end
    return size, { quaternion(turned[1], turned[2], turned[3]) }, origin
end

-- The wall's face, where it was measured or where it should be.
local function wall_face(x, y, z)
    local from = Vector3f.new(x, y, z - LOOK)
    local hit = raycast.first_hit(from, from + Vector3f.new(0, 0, LOOK * 2))
    return hit and math.abs(hit.z - z) <= BUMP and hit.z or z, hit ~= nil
end

local function place(api, name, trophy)
    local box, row = trophy.mesh:call("get_ModelLocalAABB"), trophy.row
    local low = { box.minpos.x, box.minpos.y, box.minpos.z }
    local high = { box.maxpos.x, box.maxpos.y, box.maxpos.z }
    if high[1] - low[1] <= 0 or high[2] - low[2] <= 0 or high[3] - low[3] <= 0 then
        error("its box is empty")
    end
    local size, turn, origin = M.fit(low, high, row.height)
    -- the game draws around the player's part of the map, not from the world's origin
    local base = trophy.holder:get_Transform()
    local here, world = base:call("get_Position"), base:call("get_UniversalPosition")
    local x, y, z = row.x + here.x - world.x, row.y + here.y - world.y, row.z + here.z - world.z
    local face, found = wall_face(x, y, z)
    local transform = trophy.go:get_Transform()
    transform:set_LocalScale(Vector3f.new(size, size, size))
    transform:set_Rotation(Quaternion.new(turn[1], turn[2], turn[3], turn[4]))
    transform:set_Position(Vector3f.new(x + origin[1], y + origin[2], face - GAP + origin[3]))
    api.log.info(string.format("trophy: %s hung, box %.2f %.2f %.2f to %.2f %.2f %.2f, size %.2f, wall %+.2f m (%s)", name,
        low[1], low[2], low[3], high[1], high[2], high[3], size, face - z, found and "seen" or "not seen"))
end

local function build(trophy)
    local model = model_of(trophy.row.weapon)
    local mesh_holder, material_holder = skin_rig.holder("mesh", model.mesh), skin_rig.holder("material", model.material)
    trophy.holders = {}
    trophy.holders[#trophy.holders + 1] = mesh_holder
    trophy.holders[#trophy.holders + 1] = material_holder
    if not (mesh_holder and material_holder) then
        error("its files were not found")
    end
    local parent = { get_GameObject = function() return trophy.holder end }
    trophy.go, trophy.mesh = skin_rig.child(parent, OBJECT, mesh_holder, material_holder, false)
end

local function step(api, name, trophy)
    if trophy.state == "loading" then
        if not trophy.loader then
            if not model_of(trophy.row.weapon) then
                error("no weapon " .. trophy.row.weapon)
            end
            local loader, reason = model_loader.start("weapon", trophy.row.weapon)
            if not loader then
                error(reason)
            end
            trophy.loader = loader
        elseif model_loader.ready(trophy.loader) then
            build(trophy)
            trophy.state = "building"
        else
            model_loader.update(trophy.loader)
        end
    elseif trophy.mesh:call("get_MeshReady") and trophy.mesh:call("get_MaterialReady") then
        place(api, name, trophy)
        trophy.state = "hung"
        return
    end
    if os.clock() - trophy.since > LOAD_SECONDS then
        error("it took too long to load")
    end
end

local function work(api, wanted, holder)
    for _, name in ipairs(M.names()) do
        local trophy, row = hung[name], wanted[name]
        local gone = trophy.go and not trophy.go:get_Valid()
        if not row or trophy.key ~= key_of(row) or gone or trophy.holder ~= holder and trophy.state ~= "failed" then
            drop(name)
        end
    end
    if not holder then
        return
    end
    for name, row in pairs(wanted) do
        hung[name] = hung[name] or { row = row, key = key_of(row), state = "loading", since = os.clock(), holder = holder }
        local trophy = hung[name]
        if trophy.state == "loading" or trophy.state == "building" then
            local ok, reason = pcall(step, api, name, trophy)
            if not ok then
                trophy.state = "failed"
                api.log.info("trophy: no " .. name .. ": " .. tostring(reason))
            end
        end
    end
end

function M.names()
    local names = {}
    for name in pairs(hung) do
        names[#names + 1] = name
    end
    return names
end

-- Whether there is something to do: most of the time there isn't.
local function is_pending(wanted, holder)
    for name, row in pairs(holder and wanted or {}) do
        local trophy = hung[name]
        if not trophy or trophy.state == "loading" or trophy.state == "building" or trophy.key ~= key_of(row) then
            return true
        end
    end
    for name, trophy in pairs(hung) do
        if not wanted[name] or trophy.go and not trophy.go:get_Valid()
                or trophy.holder ~= holder and trophy.state ~= "failed" then
            return true
        end
    end
    return false
end

function M.tick(api)
    local me = api.players.me()
    local wanted = me and api.state.table("trophy_wall"):get(me.pid) or {}
    local holder = bench(api)
    if asked or not is_pending(wanted, holder) then
        return
    end
    asked = lane.post(function()
        asked = false
        work(api, wanted, holder)
    end, "bossstrat:trophies")
end

function M.stop()
    for _, name in ipairs(M.names()) do
        drop(name)
    end
end

return M
