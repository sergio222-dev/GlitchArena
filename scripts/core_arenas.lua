-- The places where the bosses are fought. Each boss's settings say its ARENA; without one it is
-- "home", the ring by the players' room. Angles are degrees around `middle`, 0 towards +x and 90
-- towards +z; distances are metres from it.
--
--   middle    where the bosses dash to, and what everything is measured from
--   radius    the edge that holds everyone; ARENA_POSTS show it where there is floor that far
--   landing   where players arrive
--   door      where the way back to the room is; at the landing without one
--   halt      metres before the middle where the boss stops in its scene, so that it isn't on top of the
--             players; the middle itself without one
--   start     metres from the boss at which a player starts the fight; START_DISTANCE without one
--   boss      where the boss appears when there is no clear way for its scene
--   rise      metres the floor may be over or under the middle; further than that is a gap
--   uneven    whether the ground itself closes it: then nothing is put past a step too high to walk
--   hour      the time of day there
--   chest     where the beaten boss's chest goes
--   stones    PROPS.STONES lie, in each group, at every distance of every angle
--   camps     one at every angle, `distance` away or as far as it can, but not under `from`; it takes
--             the place of the stones of its same angle from there on

return {
    home = {
        middle = { x = 688.18, y = 73.92, z = 1997.67 }, radius = 40,
        landing = { x = 688.18, y = 73.70, z = 2023.67 },
        boss = { x = 704.23, y = 73.71, z = 1994.96 },
        rise = 2, hour = 20,        -- start_hour in package.json
        chest = { angle = 90, distance = 14 },      -- on the landing's side
        stones = { {
            angles = { 20, 45.7, 71.4, 97.1, 122.9, 148.6, 200, 225.7, 251.4, 277.1, 302.9, 328.6 },
            distances = { 17, 23, 30, 36 },
        } },
        camps = { angles = { 45.7, 122.9, 200, 328.6 }, distance = 33, from = 23 },
    },

    -- A hollow near the Ancient Ruins. F8 measured it: 33 m open towards 0
    -- degrees, 21 to 27 around it up to 70, 21 at 160, 15 to 18 at 180 and from 270 to 340, and
    -- only 9 to 12 at 90 to 110 and at 200 to 250. The floor goes from 1.4 m under the middle to 2.9 over it.
    hollow = {
        middle = { x = -1562.50, y = 94.60, z = -1320.08 }, radius = 25,
        landing = { x = -1542.50, y = 96.00, z = -1320.08 },    -- over the floor, which is not measured there
        boss = { x = -1570.50, y = 96.00, z = -1320.08 },
        halt = 8, start = 10,
        rise = 5, uneven = true, hour = 12,
        chest = { angle = 20, distance = 12 },
        door = { angle = 315, distance = 12 },      -- 18 m open there, off the way to the middle and to the tower
        stones = {
            { angles = { 78, 95, 112, 180, 197, 214, 231, 248, 263, 295 }, distances = { 7, 10, 14, 18 } },
            { angles = { 14, 52, 160, 342 }, distances = { 6, 9.5 } },
            { angles = { 50 }, distances = { 21 } },
        },
        camps = { angles = { 25, 66, 310 }, distance = 22, from = 12 },
    },
}
