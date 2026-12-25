-- Runs on every player's game: tells the host when this player sits down and stands up.
-- What each bench of the room opens is up to scripts/hub_seats.lua. Also draws their signs.

local safe = require("coop/core/safe_state")
local shared = require("coop/sync/shells/shared")

local M = {}

local SIGN = "seat_"
local SIGN_HEIGHT = 2   -- metres above the ground

local SETTLED = 1       -- seconds seated before it counts: the character sits down first

local seated = 0        -- seconds in a sitting action
local told = false      -- what the host knows
local drawn = 0         -- how many signs are on screen
local last              -- the last sitting action logged

local function local_player()
    local characters = sdk.get_managed_singleton("app.CharacterManager")
    local player = characters and characters:call("get_ManualPlayer")
    return player and player:call("get_Valid") and player or nil
end

local function action_name(player)
    local action = safe.item_at(player:get_ActionManager().CurrentActionList, 0)
    return action and action.Name or ""
end

-- The game's names: SitOnChairStart, SitOnChairLoop, SitOnChairToStand, LivSitChairLean...
local function is_sitting(name)
    return name:find("Sit", 1, true) ~= nil and not name:find("ToStand", 1, true) and not name:find("End", 1, true)
end

-- The screen is drawn around the player's part of the map, not from the world's origin.
local function draw_signs(api, player)
    local now = api.state.table("trainer"):get("now")
    local signs = now and player and now.signs or {}
    for n, sign in ipairs(signs) do
        local x, y, z = shared.world_to_local(player, sign.pos.x, sign.pos.y + SIGN_HEIGHT, sign.pos.z)
        api.hud.label(SIGN .. n, { x = x, y = y, z = z }, sign.label)
    end
    for n = #signs + 1, drawn do
        api.hud.clear(SIGN .. n)
    end
    drawn = #signs
end

function M.tick(api, dt)
    local player = local_player()
    draw_signs(api, player)
    local name = player and action_name(player) or ""
    if name ~= last and (name:find("Sit", 1, true) or told) then
        api.log.info("seat: " .. name)
        last = name
    end
    seated = is_sitting(name) and seated + dt or 0
    local now = seated >= SETTLED
    if now ~= told then
        told = now
        api.mailbox.send(api.authority.pid(), "seat", { seated = now })
    end
end

function M.stop(api)
    for n = 1, drawn do
        api.hud.clear(SIGN .. n)
    end
    drawn = 0
end

return M
