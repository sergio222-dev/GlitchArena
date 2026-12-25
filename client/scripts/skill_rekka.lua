-- Skills with follow-ups: pressing a skill's button again while it plays goes on to
-- its next step, and without a press it ends there. Skills that charge: they do so while
-- the button is held, and letting go strikes. Runs for this game's own player
-- (vocations/warrior_skills.lua).
--
-- The skill itself (skills/<id>.json) is made in the Forge Studio, which plays every
-- step in order; the times are here. It uses DD2gether's own skill runner, so an
-- update could break it. Without this file a skill plays all its steps by itself, and
-- so it does while the Forge Studio's editor is open, where no button can be pressed.

local package_files = require("coop/modes/package_files")
local packages = require("coop/modes/packages")
local skills = require("coop/modes/custom_skills_service")
local runner = require("coop/modes/skill_runner")
local studio = require("coop/forge/studio/studio")
local hooks = require("coop/core/hook_registry")

-- Read from here so that F9 reads it again too.
local landing_jump = packages.script_loader(package_files.client_root("sergiodev/bossstrat"))("skill_landing_jump")

local M = {}

-- For each skill, by step that waits for a press, in frames of that step's clip:
--   from   a press counts from here on
--   at     the next step begins here at the earliest
--   stop   the skill ends here when there was no press
local FOLLOW_UPS = {
    hs1 = {
        [1] = { from = 40, at = 105, stop = 260 },
    },
}

-- For each skill level that charges:
--   hold      by step played while the button is held, in frames of that step's clip:
--               from        letting go counts from here on; before it, the charge goes on
--               at, next    still held at this frame, it goes on to that step
--   strikes   the step it strikes with, by charge level; it ends after that step
--   seconds   how long to hold for charge level 2, and any after it
--   level_up  the steps that show charge levels 2, 3...
-- How much more a charge level hurts is in the skill: the "hit" of its strike's step.
local CHARGES = {
    ["ws1/level_1"] = {
        hold = { [1] = { from = 45 }, [2] = { from = 0, at = 150, next = 2 }, [3] = { from = 0, at = 70, next = 2 } },
        strikes = { 4, 5 },
        seconds = { 1.5 },
        level_up = { 3 },
    },
    ["ws1/level_2"] = {
        hold = { [1] = { from = 45 }, [2] = { from = 0, at = 150, next = 2 }, [3] = { from = 0, at = 70, next = 2 },
            [4] = { from = 0, at = 70, next = 2 } },
        strikes = { 5, 6, 7 },
        seconds = { 1.5, 3.0 },
        level_up = { 3, 4 },
    },
}

local STRIKE_END = 6        -- frames before its end at which a strike hands back to the game
local LET_GO = 0.05         -- seconds without the button that count as letting it go
local NEW_PRESS = 0.12      -- seconds without the button that make the next one a new press

local busy = skills.stats.busy      -- grows whenever the button is down while a skill plays
local since = 0                     -- seconds since it last grew
local playing                       -- the step that waits: "key#number", or nil
local pressed = false               -- whether the button was pressed again during it

local function forget()
    playing, pressed = nil, false
end

-- Whether the button was pressed anew since the last frame.
local function new_press(dt)
    local grew = skills.stats.busy ~= busy
    busy = skills.stats.busy
    local fresh = grew and since >= NEW_PRESS
    since = grew and 0 or since + dt
    return fresh
end

-- The game reports a skill's button only when it is pressed, not while it is held. So the
-- press that starts a skill is kept here: which button it was, as bits of the player's
-- input, where the same bits tell whether it is still down.
local press_input, press_bits       -- the player's input and the button's bits in it
local press_note = "no press seen"  -- the same for the log
local up = 0                        -- seconds since the button was last seen down
local charged, level = 0, 1         -- seconds held, and the charge level they reached
local striking                      -- the step it strikes with, or nil while it charges

hooks.add("app.PlayerInputProcessorDetail",
    "processCustomSkill(app.HumanCustomSkillID, System.UInt64, app.LockOnController.Option, "
    .. "System.Boolean, System.Boolean, System.Boolean, app.LocomotionSpeedTypeEnum, System.Boolean)", {
    name = "bossstrat_charge_button",
    order = 50,     -- before DD2gether's own, which starts the skill
    pre = function(args)
        if runner.running() then
            return
        end
        press_input, press_bits = nil, nil
        up, charged, level, striking = 0, 0, 1, nil
        local input = sdk.to_managed_object(args[2]):call("get_Input")
        local bits = sdk.to_int64(args[4])
        local on, trigger = input:get_field("ButtonOnFlags"), input:get_field("ButtonTriggerFlags")
        press_note = string.format("button %x, down %x, new %x", bits, on, trigger)
        if bits & on == 0 and trigger & on ~= 0 then
            bits = trigger & on
        end
        press_input, press_bits = input:add_ref(), bits
    end,
})

local function button_held()
    return press_input ~= nil and press_input:get_field("ButtonOnFlags") & press_bits ~= 0
end

-- Goes on with a skill that charges: a higher charge level the longer the button is held,
-- and the strike of that level once it is let go.
local function charge(api, key, id, rules, dt)
    local state = runner.editor_state()
    if not state then
        return
    end
    if striking then
        -- The steps after it are the other levels' strikes.
        if state.node > striking or state.frame >= state.ends_at - STRIKE_END then
            runner.stop()
        end
        return
    end
    local times = rules.hold[state.node]
    if not times then
        return
    end
    up = button_held() and 0 or up + dt
    local step
    if up >= LET_GO then
        step = state.frame >= times.from and rules.strikes[level]
        striking = step or nil
    else
        charged = charged + dt
        local needed = rules.seconds[level]
        if needed and charged >= needed then
            step = rules.level_up[level]
            level = level + 1
        elseif times.at and state.frame >= times.at then
            step = times.next
        end
    end
    if not step then
        return
    end
    local ok, reason = runner.start(key, { node = step })
    if not ok then
        api.log.info("rekka: " .. id .. " cannot go on: " .. tostring(reason))
    elseif striking then
        api.log.info(string.format("rekka: %s strikes with charge level %d after %.1f s (%s)", id, level, charged,
            press_note))
    end
end

function M.tick(api, dt)
    landing_jump.tick(api, dt)
    if studio.is_open() then
        forget()
        return
    end
    local press = new_press(dt)
    local key = runner.running()
    local id = key and key:match("([a-z0-9_]+)/level_%d+$"):gsub("^skill_", "")
    local rules = id and CHARGES[key:gsub("^.*skill_", "")]
    if rules then
        forget()
        charge(api, key, id, rules, dt)
        return
    end
    local state = id and FOLLOW_UPS[id] and runner.editor_state()
    local times = state and FOLLOW_UPS[id][state.node]
    if not times or state.node >= state.nodes then
        if not key then
            since = 0       -- the press that starts a skill may still be held
        end
        forget()
        return
    end
    local step = key .. "#" .. state.node
    if playing ~= step then
        playing, pressed = step, false
    end
    if press then
        api.log.info(string.format("rekka: %s pressed at frame %d of step %d", id, math.floor(state.frame), state.node))
    end
    if press and state.frame >= times.from then
        pressed = true
    end
    if pressed and state.frame >= times.at then
        forget()
        local ok, reason = runner.start(key, { node = state.node + 1 })
        api.log.info(ok and "rekka: " .. id .. " goes on to step " .. state.node + 1
            or "rekka: " .. id .. " cannot go on: " .. tostring(reason))
    elseif state.frame >= times.stop then
        forget()
        runner.stop()
        api.log.info("rekka: " .. id .. " ends at step " .. state.node)
    end
end

return M
