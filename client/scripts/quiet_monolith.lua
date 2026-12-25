-- A monolith is an ogre to the game, a boss with its own battle music, so destroying one played
-- the music of a boss's defeat. Here it takes no part in the battle music. Every game plays its
-- own, so this runs on all of them.

local hooks = require("coop/core/hook_registry")
local look = require("coop/forge/look")

local OWNER = "app.BattleStateController"
local MONOLITH = "monolith"

local said = {}         -- the methods already told in the log

local function is_monolith(controller)
    local object = controller and controller:call("get_GameObject")
    local body = object and object:call("getComponent(System.Type)", sdk.typeof("app.Character"))
    local definition = body and look.definition(body)
    return definition ~= nil and definition.id == MONOLITH
end

local kind = sdk.find_type_definition(OWNER)
for _, name in ipairs({ "registBGMManager", "requestAdvantageBattleBGM", "onAdvantageBattleBGM" }) do
    local method = kind and kind:get_method(name)
    -- what a skipped method would return is unknown, so only those that return nothing
    if method and method:get_return_type():get_full_name() == "System.Void" then
        hooks.add(OWNER, name, {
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
    else
        log.info("[bossstrat] monolith music: no " .. name .. " to keep it out of")
    end
end
