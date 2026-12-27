-- For testing: F4 writes what this game tells the others about its own player's body, in
-- reframework/data/bossstrat_body.json: looks, gear, class, pose and place. With it
-- odd/tools/fake_player.py gives its player a body like this one. Stand still, weapon away.
--
-- It listens to DD2gether's sending (coop/core/network.lua) until it has heard one of each,
-- then leaves it as it was. An update could break it: then F4 only says what is missing.

local network = require("coop/core/network")
local wire = require("coop/core/wire")

local M = {}

local F4 = 0x73
local WINDOW = "record_body"
local FILE = "bossstrat_body.json"
local WAIT_SECONDS = 12     -- the looks are sent every 2 seconds or so
local SHOW_SECONDS = 6
-- The packets of a player's body, by their type. Of these two there may be none.
local TEXTS = { pnp = "place", pna = "pose", eqs = "gear", voc = "class", pnst = "state", pnsm = "stamina" }
local OPTIONAL = { pnst = true, pnsm = true }

local down = false
local heard         -- what it has so far: { packets, looks, since }, or nil when it isn't listening
local real, ours    -- the functions of `network` it stands in for, and its own
local shown_until

-- Other bodies this game sends have a number.
local function is_own(number)
    return (tonumber(number) or 0) == 0
end

local function hear_text(data)
    local kind = type(data) == "string" and data:match('^{"t":"(%a+)"')
    if kind and TEXTS[kind] and is_own(data:match('"pi":(%d+)')) then
        heard.packets[kind] = data
    end
end

local function hear_record(record)
    local ok, packet = pcall(wire.decode_record, record)
    if ok and packet.t == "ap" and is_own(packet.pi) then
        heard.looks = record:gsub(".", function(byte) return string.format("%02x", byte:byte()) end)
    end
end

local function stop_listening()
    if real then
        for name, own in pairs(ours) do
            if network[name] == own then
                network[name] = real[name]
            end
        end
    end
    real, ours, heard = nil, nil, nil
end

local function listen()
    heard = { packets = {}, since = os.clock() }
    real = { send = network.send, send_record = network.send_record }
    local send, send_record = real.send, real.send_record
    ours = {
        send = function(data, ...)
            if heard then hear_text(data) end
            return send(data, ...)
        end,
        send_record = function(record, ...)
            if heard then hear_record(record) end
            return send_record(record, ...)
        end,
    }
    network.send, network.send_record = ours.send, ours.send_record
end

local function say(api, text)
    api.ui.show(WINDOW, { anchor = "bottom", input = "none", frame = false, { kind = "text", text = text } })
    shown_until = os.clock() + SHOW_SECONDS
end

local function missing()
    local names = {}
    for kind, name in pairs(TEXTS) do
        if not heard.packets[kind] and not OPTIONAL[kind] then
            names[#names + 1] = name
        end
    end
    if not heard.looks then
        names[#names + 1] = "looks"
    end
    table.sort(names)
    return names
end

local function finish(api, text)
    stop_listening()
    api.log.info("body: " .. text)
    say(api, text)
end

function M.tick(api)
    local pressed = reframework:is_key_down(F4)
    if pressed and not down and not heard then
        listen()
        say(api, "Recording your body: stand still")
    end
    down = pressed
    if heard then
        local without = missing()
        if #without == 0 then
            local written = json.dump_file(FILE, { packets = heard.packets, looks = heard.looks })
            finish(api, written and "recorded in " .. FILE or "could not write " .. FILE)
        elseif os.clock() - heard.since > WAIT_SECONDS then
            finish(api, "not recorded, never heard: " .. table.concat(without, ", "))
        else
            shown_until = os.clock() + SHOW_SECONDS
        end
    elseif shown_until and os.clock() > shown_until then
        shown_until = nil
        api.ui.hide(WINDOW)
    end
end

function M.stop(api)
    stop_listening()
    api.ui.hide(WINDOW)
end

return M
