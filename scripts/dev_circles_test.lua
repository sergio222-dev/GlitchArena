-- For testing alone: F5 draws a pool like the Golem's lava on the floor, larger each
-- time, around where the player stood at first. Small green circles mark where its
-- edge should be, so one can see whether it is really drawn that large. After the last size the next
-- press takes it all away. Runs on the host only.

local common = require("core_common")

local M = {}

local F5, SHIFT = 0x74, 0x10   -- Shift+F5 is dev_rock_test.lua's
local SIZES = { 4, 6, 9, 12, 18, 25 }   -- metres
local POSTS = 8                         -- green circles around the edge
local COLOR, POST_COLOR = 0xFFFF6A00, 0xFF30FF30

local down = false
local step = 0
local middle        -- where the player stood at the first press

function M.stop(api)
    common.hide_area(api, "size_test")
    for n = 1, POSTS do
        api.markers.hide("size_test_post_" .. n)
    end
    step = 0
end

local function show(api, radius)
    common.show_area(api, "size_test", middle, radius, COLOR)
    for n = 1, POSTS do
        local angle = 2 * math.pi / POSTS * n
        api.markers.show("size_test_post_" .. n, {
            pos = { x = middle.x + math.cos(angle) * radius, y = middle.y, z = middle.z + math.sin(angle) * radius },
            radius = 0.7, color = POST_COLOR, label = radius .. " m",
        })
    end
    api.log.info("circle size test: " .. radius .. " m")
end

function M.tick(api)
    local pressed = reframework:is_key_down(F5)
    if pressed and not down and not reframework:is_key_down(SHIFT) and api.players.count() == 1 then
        local me = api.players.all()[1]
        if step == #SIZES then
            M.stop(api)
        elseif me and me.pos then
            if step == 0 then
                middle = { x = me.pos.x, y = me.pos.y, z = me.pos.z }
            end
            step = step + 1
            show(api, SIZES[step])
        end
    end
    down = pressed
end

return M
