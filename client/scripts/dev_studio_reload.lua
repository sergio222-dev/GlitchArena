-- For the Forge Studio: F9 reads the package's enemies, skills and skill scripts from
-- their files again, so a change made outside the studio shows without starting it
-- again. The studio closes and opens on what was being edited. With unsaved changes it
-- asks for a second press first, as when it is closed.
--
-- The studio has no call for this. It keeps its enemies and skills' moves in a local table, which is
-- reached here through the function that uses it, so an update could break it: then
-- F9 only says so. To take it out, delete this file and its line in
-- vocations/warrior_skills.lua.

local creations = require("coop/forge/creations")
local custom_skills = require("coop/modes/custom_skills")
local custom_skills_service = require("coop/modes/custom_skills_service")
local forge_package = require("coop/forge/forge_package")
local forge_service = require("coop/modes/forge_service")
local library = require("coop/forge/library")
local loader = require("coop/modes/loader")
local studio = require("coop/forge/studio/studio")

local F9 = 0x78
local FORGE_MODE = "forge"
local ANSWER_SECONDS = 2    -- how long the launcher may take to list new files
local CLOSE_SECONDS = 5     -- how long the studio may take to close

local M = {}

local read_scripts  -- what reads the skills' scripts again, or nil
local waiting       -- when the launcher was asked, or nil
local closing       -- when the studio was asked to close, or nil

local function note(text)
    log.info("[bossstrat] studio: " .. text)
end

-- A local that a function of the studio uses.
local function kept_by(fn, wanted)
    for index = 1, debug.getupvalue and 255 or 0 do
        local name, value = debug.getupvalue(fn, index)
        if not name then
            return nil, false
        elseif name == wanted then
            return value, true
        end
    end
    return nil, false
end

-- What the studio keeps, the skills the player uses and their scripts.
local function read_files()
    local open, known = kept_by(studio.open, "enemies")
    if not known then
        note("not reloaded, this version of DD2gether keeps its enemies elsewhere")
        return
    end
    local function take(def)
        forge_service.add(def)
        if open then    -- nil until the studio is opened: then it takes the ones above
            open[def.id] = def
        end
    end
    local count, skills = 0, 0
    for _, id in ipairs(creations.list()) do
        local enemy, reason = creations.load(id)
        if enemy then
            take(enemy)
            count = count + 1
        else
            note(id .. " not read, the one before stays: " .. tostring(reason))
        end
    end
    for _, id in ipairs(custom_skills.list()) do
        local skill, reason = custom_skills.load(id)
        if skill then
            take(custom_skills.definition(skill))
            custom_skills_service.add(skill)    -- for its button
            skills = skills + 1
        else
            note("skill " .. id .. " not read, the one before stays: " .. tostring(reason))
        end
    end
    library.activate(open or forge_service.enemies(), "bossstrat reload")
    if read_scripts then
        read_scripts()
    end
    note("read " .. count .. " enemies and " .. skills .. " skills again")
end

local function go_on(outcome)
    if not waiting then
        return
    end
    waiting = nil
    note("list of files: " .. outcome)
    if not studio.is_open() then
        read_files()
        return
    end
    -- the files are read once it is closed: until then its enemies are in use
    closing = os.clock()
    studio.request_close()
end

local function reload()
    local status = loader.status()
    if status.mode ~= FORGE_MODE or not status.authority or waiting then
        return
    end
    waiting = os.clock()
    forge_package.refresh(function(answer, problem)
        go_on(answer and "up to date" or "refused, " .. tostring(problem))
    end)
end

local function step()
    local now = os.clock()
    if waiting and now - waiting >= ANSWER_SECONDS then
        go_on("no answer from the launcher, new files may be missing")
    end
    if not closing then
        return
    end
    if not studio.is_open() then
        closing = nil
        if loader.status().mode == FORGE_MODE then
            read_files()
            studio.open()
        end
    elseif now - closing >= CLOSE_SECONDS then
        closing = nil       -- it waits for a second press, or was left open
    end
end

-- One watcher for the whole game: loading this file again only swaps what it runs.
local watcher = _G.__bossstrat_studio_reload
if watcher then
    watcher.reload, watcher.step = reload, step
else
    watcher = { reload = reload, step = step, down = false }
    _G.__bossstrat_studio_reload = watcher
    re.on_frame(function()
        local down = reframework:is_key_down(F9)
        if down and not watcher.down then
            watcher.reload()
        end
        watcher.down = down
        watcher.step()
    end)
end

-- `read` is called at every F9, after the skills' files were read.
function M.with_scripts(read)
    read_scripts = read
end

return M
