-- Runs on every player's game: tells the host when this player sits down and stands up.
-- What each bench of the room opens is up to scripts/hub_seats.lua. Also draws their signs, and
-- keeps this player from using a place of the room that another one has.

local hooks = require("coop/core/hook_registry")
local safe = require("coop/core/safe_state")
local shared = require("coop/sync/shells/shared")

local M = {}

local SIGN = "seat_"
local SIGN_HEIGHT = 2   -- metres above the ground

local REACH = 4         -- SEAT_REACH in scripts/core_settings.lua
local SETTLED = 1       -- seconds seated before it counts: the character sits down first

local seated = 0        -- seconds in a sitting action
local told = ""          -- what the host knows: "", "sitting" or "seated"
local blocked = false   -- whether this player is by a place that another one has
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

hooks.add("app.InteractiveObject", "canPlayerInteract(System.UInt32)", {
    name = "bossstrat_place_in_use",
    post = function(retval)
        return blocked and sdk.to_ptr(0) or retval
    end,
})

-- The places another player has: { pos, label, user }.
local function taken_places(api, me)
    local list = {}
    for _, name in ipairs({ "trainer", "picker", "closet" }) do
        local place = api.state.table("places"):get(name)
        local user = place and place.pid ~= me.pid and api.players.get(place.pid)
        if user then
            list[#list + 1] = { pos = place.pos, label = place.label, user = user.name or user.steam_name or "another player" }
        end
    end
    return list
end

local function is_near(me, taken)
    for _, place in ipairs(taken) do
        if me.pos and (me.pos.x - place.pos.x) ^ 2 + (me.pos.z - place.pos.z) ^ 2 <= REACH ^ 2 then
            return true
        end
    end
    return false
end

local function in_room(me, room)
    local at = me.pos
    return at.x > room.from.x - 1 and at.x < room.to.x + 1 and at.z > room.from.z - 1 and at.z < room.to.z + 1
end

-- The signs of the side the player is on. The room's: the benches', telling who has them, and one
-- for the closet's chest while someone has it. On both sides, those of its circles
-- (scripts/core_common.lua, show_circle).
local function signs_of(api, me, taken)
    local now = api.state.table("trainer"):get("now")
    if not (now and me and me.pos) then
        return {}
    end
    local signs, users = {}, {}
    local inside = in_room(me, now.room)
    for _, sign in api.state.table("signs"):each() do
        if sign.in_room == inside then
            signs[#signs + 1] = sign
        end
    end
    if not inside then
        return signs
    end
    for _, place in ipairs(taken) do
        users[place.label] = place
    end
    for _, sign in ipairs(now.signs) do
        local place = users[sign.label]
        signs[#signs + 1] = { pos = sign.pos, label = sign.label .. (place and " (in use by " .. place.user .. ")" or "") }
        users[sign.label] = nil
    end
    for _, place in pairs(users) do
        signs[#signs + 1] = { pos = place.pos, label = place.label .. " (in use by " .. place.user .. ")" }
    end
    return signs
end

-- The screen is drawn around the player's part of the map, not from the world's origin.
local function draw_signs(api, player, me, taken)
    local signs = player and signs_of(api, me, taken) or {}
    for n, sign in ipairs(signs) do
        local x, y, z = shared.world_to_local(player, sign.pos.x, sign.pos.y + SIGN_HEIGHT, sign.pos.z)
        api.hud.label(SIGN .. n, { x = x, y = y, z = z }, sign.label, sign.color)
    end
    for n = #signs + 1, drawn do
        api.hud.clear(SIGN .. n)
    end
    drawn = #signs
end

function M.tick(api, dt)
    local player = local_player()
    local me = api.players.me()
    local taken = me and taken_places(api, me) or {}
    draw_signs(api, player, me, taken)
    local name = player and action_name(player) or ""
    if name ~= last and (name:find("Sit", 1, true) or told ~= "") then
        api.log.info("seat: " .. name)
        last = name
    end
    seated = is_sitting(name) and seated + dt or 0
    local now = seated >= SETTLED and "seated" or seated > 0 and "sitting" or ""
    if now ~= told then
        told = now
        api.mailbox.send(api.authority.pid(), "seat", { sitting = now ~= "", seated = now == "seated" })
    end
    blocked = now == "" and me ~= nil and is_near(me, taken)     -- whoever sits can always stand up
end

function M.stop(api)
    blocked = false
    for n = 1, drawn do
        api.hud.clear(SIGN .. n)
    end
    drawn = 0
end

return M
