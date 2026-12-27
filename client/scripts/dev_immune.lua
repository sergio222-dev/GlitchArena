-- For testing alone: F7 makes this player immune, and F7 again ends it. Attacks
-- still land and the screen says what they would have taken, so a phase can be
-- seen to its end. It stays on after F9 and goes when the game is closed. The simulated
-- player of odd/tools/fake_player.py does not count as company.

local M = {}

local F7 = 0x76
local WINDOW = "immune"
local SHOW_SECONDS = 4
local FAKE = "76561190000000002"    -- PID in fake_player.py; no Steam account has it

local down = false
local last, shown_until    -- the last hit held back, and until when it is shown

function M.on()
    return _G.__bossstrat_immune == true
end

-- Tells what a hit would have done.
function M.held_back(api, damage, health)
    last = string.format("%.0f damage%s", damage, damage >= health and ", you would be down" or "")
    shown_until = os.clock() + SHOW_SECONDS
    api.log.info("immune: held back " .. last)
end

local function is_alone(api)
    return api.players.count() - (api.players.get(FAKE) and 1 or 0) == 1
end

function M.tick(api)
    local alone = is_alone(api)
    local pressed = reframework:is_key_down(F7)
    if pressed and not down then
        _G.__bossstrat_immune = alone and not M.on()
        api.log.info("immune: " .. (M.on() and "on" or "off"))
    end
    down = pressed
    if M.on() and not alone then
        _G.__bossstrat_immune = false
    end
    if not M.on() then
        api.ui.hide(WINDOW)
        return
    end
    if shown_until and os.clock() > shown_until then
        last, shown_until = nil, nil
    end
    api.ui.show(WINDOW, {
        anchor = "top_left", input = "none", frame = false,
        { kind = "text", text = "IMMUNE (F7)" .. (last and ": " .. last or ""), color = api.hud.GREEN },
    })
end

return M
