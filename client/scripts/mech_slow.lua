-- The slowness the wolf's breath leaves on this game's own player. The game has no setting
-- for it, so part of every step they take is taken back. Every hit doubles it; it
-- all goes when the time is up, when they fall or when the fight ends.

local move_runner = require("coop/forge/move_runner")

local M = {}

local WINDOW = "slow"
local LEAP = 2          -- metres in one frame that are not walking: the game moved the player

local share, left = 0, 0    -- how much of their speed is gone, and for how many seconds
local last                  -- where the player was, and what was taken back since: { x, z, dx, dz }

-- `slow` is { first, most, seconds }.
function M.add(slow)
    share = share == 0 and slow.first or math.min(slow.most, share * 2)
    left = slow.seconds
end

function M.stop(api)
    share, last = 0, nil
    api.ui.hide(WINDOW)
end

-- What to push a player by, whose own step was x, z.
function M.taken_back(x, z)
    if x * x + z * z > LEAP * LEAP then
        return 0, 0
    end
    return -x * share, -z * share
end

function M.tick(api, dt)
    local me = api.players.me()
    left = left - dt
    if share == 0 or left <= 0 or not (me and me.alive) or me.downed or not api.state.table("arena"):get("now") then
        M.stop(api)
        return
    end
    api.ui.show(WINDOW, {
        anchor = "right", input = "none", frame = false,
        { kind = "text", color = api.hud.RED, text = string.format("Slowed: -%.0f%% speed (%d s)", share * 100, math.ceil(left)) },
    })
    local player = sdk.get_managed_singleton("app.CharacterManager"):call("get_ManualPlayer")
    if not player or not me.grounded then
        last = nil      -- a jump or a blow keeps its speed
        return
    end
    local at = player:call("get_Transform"):call("get_UniversalPosition")
    local dx, dz = 0, 0
    if last then
        dx, dz = M.taken_back(at.x - last.x - last.dx, at.z - last.z - last.dz)
        move_runner.push_root(player, dx, dz, 0)
    end
    last = { x = at.x, z = at.z, dx = dx, dz = dz }
end

return M
