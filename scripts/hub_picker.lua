-- The window of the picker's bench: the next boss and the player's class, one tab each. It looks
-- like the skill trainer's (prog_skills.lua): the tabs name what is chosen now, and each row has
-- a panel that tells about it. What a pick does is in authority.lua. Runs on the host only.

local classes = require("prog_classes")
local dyes = require("prog_dyes")
local gear = require("prog_gear")
local settings = require("core_settings")
local trophies = require("prog_trophies")

local M = {}

local function boss_row(api, pid, name, boss, chosen)
    local beaten = trophies.has_beaten(api, pid, name)
    local color, dye = chosen and api.ui.GREEN or nil, dyes.name_of(name)
    return {
        id = name, label = boss.NAME, detail = chosen and "next" or beaten and "beaten" or nil, color = color,
        info = {
            { text = boss.NAME, big = true },
            "Level " .. gear.set_level(boss.STEP) .. " boss",
            { text = beaten and "You have beaten it" or "You have not beaten it yet", color = beaten and api.ui.GREEN or api.ui.YELLOW },
            { text = chosen and "It is the next boss" or "Choose it to make it the next boss, for everyone", color = color },
            "",
            boss.ABOUT,
            "",
            "Its chest: the " .. gear.set_for(boss.STEP).name .. " set",
            dye and "Rank S: the colour " .. dye or nil,
        },
    }
end

-- `bosses`: every boss's rules, by name; `next_boss`: those of the chosen one.
function M.window(api, pid, bosses, next_boss)
    local rows = {}
    for index, name in ipairs(settings.BOSSES) do
        rows[index] = boss_row(api, pid, name, bosses[name].settings, bosses[name] == next_boss)
    end
    local class = classes.of(api.characters.get(pid).job)
    return {
        title = settings.PICKER.label, input = "hold", size = settings.PICKER.size,
        closable = true,        -- going back does what Exit does
        { kind = "tabs", id = "choice", value = "boss", tabs = {
            { id = "boss", label = "Boss: " .. next_boss.settings.NAME, content = {
                { kind = "text", text = "The boss everyone fights next." },
                { kind = "list", id = "boss", rows = "fill", options = rows },
            } },
            { id = "class", label = class and "Class: " .. class.name or "Class", content = { classes.list(api, pid) } },
        } },
        { kind = "button", id = "exit", label = "Exit" },
    }
end

return M
