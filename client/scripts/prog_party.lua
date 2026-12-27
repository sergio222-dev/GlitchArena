-- A card for each player in the game, at the left, under the corner's messages: name, level, class and
-- health. Classes and levels come from the host (scripts/prog_gear.lua). Windows only go to
-- fixed places and cover each other there, so the cards are drawn with api.hud.

local ui = require("coop/modes/ui")

local M = {}

local LEFT, TOP = 20, 160               -- pixels, like everything here; messages take up to 130
local WIDTH, HEIGHT, GAP = 260, 72, 8
local PAD, LINE, BAR = 10, 20, 8
local PANEL, EDGE = 0xE61A1D27, 0xFFA7AEBD      -- the colours of DD2gether's windows
local NAME_LENGTH = 20                  -- longer names are cut
local LOW, VERY_LOW = 0.5, 0.25         -- shares of health at which the bar changes colour
local PARTS = { "panel", "top", "bottom", "left", "right", "name", "level", "health" }

local drawn = 0     -- how many cards are on the screen

local function id_of(card, part)
    return "party_" .. card .. "_" .. part
end

-- Leaves only the first `count` cards.
local function keep(api, count)
    for card = count + 1, drawn do
        for _, part in ipairs(PARTS) do
            api.hud.clear(id_of(card, part))
        end
    end
    drawn = count
end

local function short(name)
    local cut = utf8.len(name) and utf8.offset(name, NAME_LENGTH + 1)
    return cut and cut <= #name and name:sub(1, cut - 1) .. "..." or name
end

local function level_line(known)
    if not known then
        return ""
    end
    return "Level " .. known.level .. " " .. known.class
        .. (known.own ~= known.level and " (synced from " .. known.own .. ")" or "")
end

local function menu_at_left()
    for _, entry in ipairs(ui.windows()) do
        if entry.window.anchor == "left" then
            return true
        end
    end
    return false
end

local function draw(api, card, y, player)
    local hud = api.hud
    local function box(part, x, top, width, height, color)
        hud.bar(id_of(card, part), 0, x, top, width, height, color, color)
    end
    box("panel", LEFT, y, WIDTH, HEIGHT, PANEL)
    box("top", LEFT, y, WIDTH, 1, EDGE)
    box("bottom", LEFT, y + HEIGHT - 1, WIDTH, 1, EDGE)
    box("left", LEFT, y, 1, HEIGHT, EDGE)
    box("right", LEFT + WIDTH - 1, y, 1, HEIGHT, EDGE)

    local down = player.downed or not player.alive
    local hp = down and 0 or player.hp or 1
    hud.text(id_of(card, "name"), short(player.name or player.steam_name or "?") .. (down and ": down" or ""),
        LEFT + PAD, y + PAD, down and hud.RED or hud.WHITE)
    hud.text(id_of(card, "level"), level_line(api.state.table("party"):get(player.pid)), LEFT + PAD, y + PAD + LINE, EDGE)
    hud.bar(id_of(card, "health"), hp, LEFT + PAD, y + HEIGHT - PAD - BAR, WIDTH - 2 * PAD, BAR,
        hp <= VERY_LOW and hud.RED or hp <= LOW and hud.YELLOW or hud.GREEN)
end

function M.tick(api)
    if menu_at_left() or api.state.table("scene"):get("now") then
        keep(api, 0)
        return
    end
    local players = api.players.all()
    for card, player in ipairs(players) do
        draw(api, card, TOP + (card - 1) * (HEIGHT + GAP), player)
    end
    keep(api, #players)
end

function M.stop(api)
    keep(api, 0)
end

return M
