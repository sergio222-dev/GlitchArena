-- For testing alone: F9 reads the whole package again and restarts the mode from
-- the circle, without closing the game. An error in a file is shown on screen and
-- the version that runs goes on. The floor and what the player isn't wearing are
-- cleared (scripts/authority.lua). Before that it asks the launcher to list the
-- package's files again (content.json), so new enemies and skills are found too.
--
-- It uses DD2gether's own mode loader, so an update could break it. To take it
-- out, delete this file and its line in init.lua.

local loader = require("coop/modes/loader")
local packages = require("coop/modes/packages")
local package_files = require("coop/modes/package_files")
local client_scripts = require("coop/modes/client_scripts")
local package_content = require("coop/modes/package_content")
local frame_queue = require("coop/core/frame_queue")

local PACKAGE = "sergiodev/bossstrat"
local F9 = 0x78
local ANSWER_SECONDS = 2    -- how long the launcher may take before the reload goes on without it

-- What init.lua returned when the game started. DD2gether keeps that table, so
-- newer functions are put into it.
local function replace_client(new)
    local half = client_scripts.half(PACKAGE)
    if not half then
        error("the client half is not running")
    end
    for name in pairs(half) do
        half[name] = nil
    end
    for name, value in pairs(new) do
        half[name] = value
    end
end

local function read_again()
    local status = loader.status()
    if status.mode ~= PACKAGE or not status.authority then
        return
    end
    if status.players > 1 then
        loader.mode_error("reload", "F9 only works alone: the others would keep the old version")
        return
    end
    -- a trial run first: a mistake must not stop the version that works
    local definition, reason = packages.load(PACKAGE)
    if not definition then
        loader.mode_error("reload", reason)
        return
    end
    local script = packages.script_loader(package_files.client_root(PACKAGE))
    local ok, client = xpcall(function()
        return assert(script("init"))
    end, debug.traceback)
    if not ok then
        loader.mode_error("reload", client)
        return
    end
    replace_client(client)
    package.loaded["bossstrat/tidy"] = true
    loader.reset()    -- stops the mode; the loader starts it again from the files
    log.info("[bossstrat] reloaded with F9")
end

local waiting       -- when the launcher was asked, or nil

-- Reads the package once the launcher has answered, or has taken too long.
local function go_on(outcome)
    if not waiting then
        return
    end
    waiting = nil
    log.info("[bossstrat] list of files: " .. outcome)
    frame_queue.post_late("bossstrat:read_again", read_again)
end

local function reload()
    if waiting then
        return
    end
    waiting = os.clock()
    local asked, reason = package_content.list(PACKAGE, function(answer, problem)
        go_on(answer and "up to date" or "refused, " .. tostring(problem))
    end)
    if not asked then
        go_on("not asked, " .. tostring(reason))
    end
end

local function check_answer()
    if waiting and os.clock() - waiting >= ANSWER_SECONDS then
        go_on("no answer from the launcher, new files may be missing")
    end
end

-- The key is watched once for the whole game, outside the mode, so it works even
-- if the mode's own scripts fail. A reload only swaps what it runs.
local watcher = _G.__bossstrat_reload
if watcher then
    watcher.reload = reload
else
    watcher = { reload = reload, down = false }
    _G.__bossstrat_reload = watcher
    re.on_frame(function()
        local down = reframework:is_key_down(F9)
        if down and not watcher.down then
            -- not from here: the game is drawing
            frame_queue.post_late("bossstrat:reload", function()
                watcher.reload()
            end)
        end
        watcher.down = down
    end)
end

local ticking = watcher.check_answer ~= nil
watcher.check_answer = check_answer
if not ticking then
    re.on_frame(function()
        watcher.check_answer()
    end)
end
