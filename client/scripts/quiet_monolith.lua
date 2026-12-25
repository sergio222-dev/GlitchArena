-- A monolith is an ogre to the game, a boss with its own battle music, so destroying one played
-- the music of a boss's defeat. Here it takes no part in the battle music. Every game plays its
-- own, so this runs on all of them.
--
-- Which of its components asks for the music isn't documented: it is found on the first monolith,
-- by its methods, and named in the log.

local hooks = require("coop/core/hook_registry")
local look = require("coop/forge/look")

local M = {}

local MONOLITH = "monolith"
local METHODS = { "registBGMManager", "requestAdvantageBattleBGM", "onAdvantageBattleBGM" }
local EVERY = 0.2       -- seconds between two looks for a monolith

local found = false     -- whether its component was looked for
local next_look = 0
local said = {}         -- the methods already told in the log

local function is_monolith(component)
    local object = component and component:call("get_GameObject")
    local body = object and object:call("getComponent(System.Type)", sdk.typeof("app.Character"))
    local definition = body and look.definition(body)
    return definition ~= nil and definition.id == MONOLITH
end

local function keep_out(method)
    local owner, name = method:get_declaring_type():get_full_name(), method:get_name()
    -- what a skipped method would return is unknown, so only those that return nothing
    if method:get_return_type():get_full_name() ~= "System.Void" then
        log.info("[bossstrat] monolith music: " .. owner .. "." .. name .. " returns something, left alone")
        return
    end
    log.info("[bossstrat] monolith music: watching " .. owner .. "." .. name)
    hooks.add(owner, name, {
        name = "bossstrat_quiet_monolith",
        pre = function(args)
            if is_monolith(sdk.to_managed_object(args[2])) then
                if not said[name] then
                    said[name] = true
                    log.info("[bossstrat] monolith music: " .. name .. " kept out")
                end
                return hooks.SKIP
            end
        end,
    })
end

local function look_through(body)
    local components, known = body:call("get_GameObject"):call("get_Components"), {}
    for index = 0, components:call("get_Length") - 1 do
        local component = components:call("GetValue(System.Int32)", index)
        local kind = component and component:get_type_definition()
        for _, name in ipairs(METHODS) do
            local method = kind and not known[name] and kind:get_method(name)
            if method then
                known[name] = true
                keep_out(method)
            end
        end
    end
    if not next(known) then
        log.info("[bossstrat] monolith music: none of its components asks for it")
    end
end

function M.tick(api)
    if found or not api.state.table("monoliths"):get("now") or os.clock() < next_look then
        return
    end
    next_look = os.clock() + EVERY
    local manager = sdk.get_managed_singleton("app.EnemyManager")
    local list = manager and manager:call("getAllEnemies")
    for index = 0, (list and list:get_Count() or 0) - 1 do
        local controller = list:call("GetValue(System.Int32)", index)
        local body = controller and controller:call("get_Chara")
        local definition = body and body:call("get_Valid") and look.definition(body)
        if definition and definition.id == MONOLITH then
            found = true
            look_through(body)
            return
        end
    end
end

return M
