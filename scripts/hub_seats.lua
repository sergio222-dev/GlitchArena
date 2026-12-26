-- Who uses each place of the room: the trainer's and the picker's benches and the closet's chest. One
-- player at a time, or their bodies would be in the same spot. Each game tells when its player sits
-- down and stands up (client/scripts/hub_seat.lua) or opens and closes the dresser
-- (client/scripts/dev_dresser.lua), and reads here who has each place. Runs on the host only.

local settings = require("core_settings")

local M = {}

local PLACES = { trainer = settings.TRAINER, picker = settings.PICKER, closet = settings.CLOSET }

local turn = 0          -- grows with each player who starts to use something
local sitting = {}      -- the turn of each player who sits or is sitting down, by player id
local settled = {}      -- whether they are already seated, by player id
local dressing = {}     -- the turn of each player at the closet's chest, by player id
local users = {}        -- the player who has each place, by its name in PLACES

local function shared(api)
    return api.state.table("places")    -- { pid, pos, label } by place; none when it is free
end

local function take_turn(list, pid, wanted)
    if not wanted then
        list[pid] = nil
    elseif not list[pid] then
        turn = turn + 1
        list[pid] = turn
    end
end

function M.start(api)
    turn, sitting, settled, dressing, users = 0, {}, {}, {}, {}
    for name in pairs(PLACES) do
        shared(api):remove(name)
    end
    api.mailbox.on("seat", function(data, from)
        take_turn(sitting, from, data.sitting)
        settled[from] = data.seated or nil
    end)
    api.mailbox.on("closet", function(data, from)
        take_turn(dressing, from, data.open)
    end)
end

-- Whoever came first has the place until they leave it.
function M.tick(api)
    for name, place in pairs(PLACES) do
        local first, best
        for pid, order in pairs(name == "closet" and dressing or sitting) do
            local player = api.players.get(pid)
            local pos = player and player.pos
            if pos and (pos.x - place.pos.x) ^ 2 + (pos.z - place.pos.z) ^ 2 <= settings.SEAT_REACH ^ 2 and (not best or order < best) then
                first, best = pid, order
            end
        end
        if first ~= users[name] then
            users[name] = first
            if first then
                shared(api):set(name, { pid = first, pos = place.pos, label = place.label })
            else
                shared(api):remove(name)
            end
        end
    end
end

-- Whether a player is seated at a bench and has it: "trainer" or "picker".
function M.at(pid, name)
    return settled[pid] ~= nil and users[name] == pid
end

function M.leave(pid)
    sitting[pid], settled[pid], dressing[pid] = nil, nil, nil
end

return M
