-- The figures of the room that are not people (those are in client/scripts/hub_people.lua): the
-- small boss at the bench where bosses are chosen. It is an enemy with its AI off;
-- client/scripts/hub_peaceful.lua makes it a friend and keeps it quiet.
-- To take one out, delete its NPC in core_settings.lua, its enemies/ file and its name in
-- hub_peaceful.lua.

local bodies = require("coop/modes/unit_bodies")
local common = require("core_common")
local frame_queue = require("coop/core/frame_queue")
local place = require("core_place")
local room = require("hub_room")
local safe_state = require("coop/core/safe_state")
local settings = require("core_settings")

local M = {}

local TAG = "room_figure"
local FALLEN = 1.5      -- metres under its place that count as having fallen
local NOWHERE = 50      -- metres; the game keeps it further down than this while it appears
local TRIES = 3         -- times it is put back after falling

-- Each one: npc, its settings; id, as api.enemies knows it; waiting, for the room's floor
-- before it appears; fallen; tries left; last, the last action logged.
local figures = {}

function M.close(api)
    figures = {}
    common.despawn_all(api.enemies, TAG)
end

function M.open(api)
    M.close(api)
    for _, npc in ipairs({ settings.PICKER.NPC }) do
        figures[#figures + 1] = { npc = npc, waiting = true, tries = TRIES }
    end
end

local function appear(api, figure)
    figure.waiting = false
    local npc, reason = figure.npc, nil
    figure.id, reason = api.enemies.spawn(npc.enemy, npc.pos, { tag = TAG, aggro = false, on_authority = true, yaw = npc.yaw })
    if not figure.id then
        api.log.info("no " .. npc.enemy .. ": " .. tostring(reason))
    end
end

local function keep_still(api, figure)
    local npc = figure.npc
    local body = figure.id and bodies.chara(figure.id)
    if not (body and body:call("get_Valid")) or body:call("get_IsDead") then
        return
    end
    local monster = body.EnemyCtrl and body.EnemyCtrl.Ch2
    local ai = monster and monster._ActInter
    if ai and ai:call("get_Enabled") then
        ai:call("set_Enabled", false)
    end
    local below = npc.pos.y - body:call("get_Transform"):call("get_UniversalPosition").y
    if below > FALLEN and below < NOWHERE and figure.tries > 0 then
        api.log.info(string.format("%s: fell %.1f m, put back", npc.enemy, below))
        figure.fallen = true
        return
    end
    local action = safe_state.item_at(body:call("get_ActionManager").CurrentActionList, 0)
    local name = action and action.Name or ""
    if name ~= figure.last then
        api.log.info(npc.enemy .. ": " .. name)
        figure.last = name
    end
end

function M.tick(api)
    for _, figure in ipairs(figures) do
        if figure.fallen then
            api.enemies.despawn(figure.id)
            figure.id, figure.last, figure.fallen = nil, nil, false
            figure.waiting, figure.tries = true, figure.tries - 1
        end
        -- not while the players are in a far arena: the room may not be loaded
        if figure.waiting and room.ready() and place.is_home() then
            appear(api, figure)
        end
    end
    -- late in the frame, when the game's characters are done updating
    frame_queue.post_late("bossstrat:npc", function()
        if safe_state.safe_to_write() then
            for _, figure in ipairs(figures) do
                keep_still(api, figure)
            end
        end
    end)
end

return M
