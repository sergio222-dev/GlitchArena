-- Every player always has the game's lantern, and between fights a used one is changed for a full
-- one. What takes items away (prog_gear.tidy) takes it too: it is back a moment later. Runs on the
-- host only.

local settings = require("core_settings")

local M = {}

local FULL, USED = settings.LANTERN.FULL, settings.LANTERN.USED
local CHECK_SECONDS = 1
local AGAIN_SECONDS = 5     -- between two changes for a player: the game takes a moment to show one

local wait = 0
local since = {}            -- seconds since the last change for each player, by player id

local function give(api, pid, item, count)
    local ok, reason = api.characters.give_item(pid, item, count)
    if not ok then
        api.log.info(string.format("lantern: %d of item %d for %s failed: %s", count, item, pid, tostring(reason)))
    end
    return ok
end

local function check(api, pid, between_fights)
    local held = api.characters.get(pid).items.arisen or {}
    if (held[FULL] or 0) > 0 then
        return false
    end
    local used = false
    for _, item in ipairs(USED) do
        local count = held[item] or 0
        used = used or count > 0
        if count > 0 and between_fights then
            give(api, pid, item, -count)
        end
    end
    if used and not between_fights then
        return false
    end
    if give(api, pid, FULL, 1) then
        api.log.info("lantern: " .. pid .. (used and " has it full again" or " got one"))
    end
    return true
end

-- `ready`: the players whose character was already set up, by player id.
function M.tick(api, dt, ready, between_fights)
    wait = wait - dt
    if wait > 0 then
        return
    end
    wait = CHECK_SECONDS
    for _, player in ipairs(api.players.all()) do
        local pid = player.pid
        since[pid] = (since[pid] or AGAIN_SECONDS) + CHECK_SECONDS
        if ready[pid] and since[pid] >= AGAIN_SECONDS and api.characters.ready(pid) and check(api, pid, between_fights) then
            since[pid] = 0
        end
    end
end

function M.leave(pid)
    since[pid] = nil
end

return M
