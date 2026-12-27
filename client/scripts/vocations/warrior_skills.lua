-- What the package's Warrior skills do beyond their steps (vocations/warrior_skills.json
-- gives them to the Warrior). DD2gether runs this wherever one can play a Warrior: in
-- the Forge Studio, in game modes and in the story.

local package_files = require("coop/modes/package_files")
local packages = require("coop/modes/packages")

local M = {}

local PACKAGE = "sergiodev/bossstrat"

local rekka

-- Reads skill_rekka.lua again, and with it skill_landing_jump.lua; with an error in one, those before stay.
-- This file itself is read again only when the game starts: what changes goes in those.
local function read_rekka()
    local ok, new, reason = pcall(packages.script_loader(package_files.client_root(PACKAGE)), "skill_rekka")
    if ok and new then
        rekka = new
    end
    log.info("[bossstrat] skill script " .. (ok and new and "read" or "not read: " .. tostring(ok and reason or new)))
end

-- DD2gether runs this file once per game, but on_start at every start of a mode, which
-- is what F9 does in a mode. In the Forge Studio F9 calls read_rekka, whatever the vocation.
function M.on_start()
    read_rekka()
    local script = packages.script_loader(package_files.client_root(PACKAGE))
    if script("dev_tools").shown() then
        script("dev_studio_reload").with_scripts(read_rekka)
    end
end

function M.on_tick(api, dt)
    if rekka then
        rekka.tick(api, dt)
    end
end

return M
