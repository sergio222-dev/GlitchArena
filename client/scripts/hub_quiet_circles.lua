-- Keeps the circles quiet between fights. DD2gether draws each one with a spell of the game, whose
-- hum never ends, and the one that starts the fight is inside the room. During a fight they sound as
-- always, as they warn of something.
--
-- A sound is asked for with a request that names objects; it is a circle's when one of them, or the
-- object that asks, is the circle's spell.

local cast = require("coop/sync/shells/cast")
local hooks = require("coop/core/hook_registry")

local M = {}

local REQUEST = "soundlib.SoundManager.RequestInfo"
local SPELL = "ShellBase"       -- the name of a spell's object
local TELL_SECONDS = 5          -- with a circle there and nothing kept quiet, before the log says so

local quiet = false
local object_fields             -- the names of a request's fields that hold an object
local kept = 0                  -- sounds kept off since the circles came
local since                     -- when the circles came
local told = false

local function is_circle(go)
    if not go or not go:call("get_Valid") or go:call("get_Name") ~= SPELL then
        return false
    end
    local shell = go:call("getComponent(System.Type)", sdk.typeof("app.Shell"))
    local spec = shell and cast.spec_of(shell:call("get_RequestId"))
    return spec ~= nil and spec.marker == true
end

local function fields()
    if not object_fields then
        object_fields = {}
        for _, field in ipairs(sdk.find_type_definition(REQUEST):get_fields()) do
            if not field:is_static() and field:get_type():get_full_name() == "via.GameObject" then
                object_fields[#object_fields + 1] = field:get_name()
            end
        end
    end
    return object_fields
end

local function comes_from_circle(container, request)
    if container and is_circle(container:call("get_GameObject")) then
        return "its own object"
    end
    for _, name in ipairs(request and fields() or {}) do
        if is_circle(request:get_field(name)) then
            return name
        end
    end
end

local function watch(type_name)
    return hooks.add(type_name, "trigger(" .. REQUEST .. ")", {
        name = "bossstrat_quiet_circles " .. type_name,
        pre = function(args, ctx)
            ctx.skipped = nil
            if not quiet or not cast.any() then
                return
            end
            local from = comes_from_circle(sdk.to_managed_object(args[2]), sdk.to_managed_object(args[3]))
            if from then
                kept, ctx.skipped = kept + 1, true
                if kept == 1 then
                    log.info("[bossstrat] circles: a sound kept off, known by " .. from)
                end
                return hooks.SKIP
            end
        end,
        post = function(retval, ctx)
            return ctx.skipped and sdk.to_ptr(0) or retval
        end,
    })
end

local app, plain = watch("app.WwiseContainerApp"), watch("soundlib.SoundContainer")
if not (app or plain) then
    log.info("[bossstrat] circles: their sounds can't be watched")
end

function M.tick(api)
    quiet = api.state.table("arena"):get("now") == nil
    if not (quiet and api.state.table("signs"):get("start")) then
        kept, since, told = 0, nil, false
        return
    end
    since = since or os.clock()
    if kept == 0 and not told and os.clock() - since > TELL_SECONDS then
        told = true
        log.info("[bossstrat] circles: no sound of theirs was seen")
    end
end

function M.stop()
    quiet = false
end

return M
