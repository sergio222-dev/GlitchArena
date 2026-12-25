-- Shows what the boss says in a fight (scripts/scene_speech.lua) under its health bar. The game's bar is
-- looked up like DD2gether does for the boss's name (coop/modes/boss_names_view.lua). While it
-- isn't on screen, as when the boss has died, the text stays where the bar was last.

local fonts = require("coop/gui/fonts")
local language = require("core_language")

local M = {}

-- In units of the game's own interface, which is `canvas` wide and high.
local SIZE = 30
local GAP = 46              -- under the bar: the boss's title and the dots of its other bars are in between
local WIDTH = 0.5           -- of the screen, before a line breaks
local UNKNOWN_Y = 0.16      -- of the screen's height, until a bar was seen
local COLOR, SHADOW = 0xFFF5F3F2, 0xC0000000
local LOOK_EVERY = 0.25     -- seconds between two looks for the bar

local text                  -- what is being said, or nil
local place                 -- { x, y } of the text's top middle, as shares of the screen
local next_look = 0

local function child_named(element, name)
    local child = element and element:call("get_Child")
    while child do
        if child:call("get_Name") == name then
            return child
        end
        child = child:call("get_Next")
    end
end

local function shown_bar()
    local manager = sdk.get_managed_singleton("app.GuiManager")
    local list = manager and manager:get_field("_GUIList")
    for index = 0, (list and list:call("get_Count") or 0) - 1 do
        local ui = list:call("get_Item", index)
        if ui and ui:get_type_definition():get_name() == "ui020501" then
            return ui:call("get_Valid") and ui:call("get_DrawSelf") and ui:get_field("Target") and ui or nil
        end
    end
end

local function find_place()
    local ui = shown_bar()
    local panel = ui and child_named(ui:get_field("Parent"), "PNL_All")
    local base, mark = child_named(panel, "s9g_Base"), child_named(panel, "tex_Startpos")
    local gui = base and mark and ui:get_GameObject():call("getComponent(System.Type)", sdk.typeof("via.gui.GUI"))
    local view = gui and gui:call("get_View")
    if not view then
        return
    end
    local canvas, at = view:call("get_ScreenSize"), base:call("get_GlobalPosition")
    place = {
        x = (at.x + mark:call("get_GlobalPosition").x) / 2 / canvas.w,
        y = (at.y + base:call("get_Size").h + GAP) / canvas.h,
    }
end

-- The text in lines no wider than `width`, with the current font.
local function wrapped(words, width)
    local lines, line = {}, nil
    for word in words:gmatch("%S+") do
        local longer = line and line .. " " .. word or word
        if line and imgui.calc_text_size(longer).x > width then
            lines[#lines + 1] = line
            longer = word
        end
        line = longer
    end
    lines[#lines + 1] = line
    return lines
end

function M.draw()
    if not text then
        return
    end
    local screen = imgui.get_display_size()
    local size = math.max(1, math.floor(SIZE * screen.y / 1080 + 0.5))
    local middle = (place and place.x or 0.5) * screen.x
    local y = math.floor((place and place.y or UNKNOWN_Y) * screen.y)
    local shadow = math.max(1, math.floor(size / 16 + 0.5))
    imgui.push_font(fonts.at(size))
    for _, line in ipairs(wrapped(text, WIDTH * screen.x)) do
        local x = math.floor(middle - imgui.calc_text_size(line).x / 2)
        draw.text(line, x + shadow, y + shadow, SHADOW)
        draw.text(line, x, y, COLOR)
        y = y + math.floor(size * 1.25)
    end
    imgui.pop_font()
end

function M.tick(api)
    local now = api.state.table("speech"):get("now")
    text = now and language.pick(now.text)
    if now and os.clock() >= next_look then
        next_look = os.clock() + LOOK_EVERY
        find_place()
    end
end

function M.stop()
    text = nil
end

-- Drawn by one callback; F9 only swaps what it runs.
local before = _G.__bossstrat_speech
_G.__bossstrat_speech = M
if not before then
    re.on_frame(function()
        _G.__bossstrat_speech.draw()
    end)
end

return M
