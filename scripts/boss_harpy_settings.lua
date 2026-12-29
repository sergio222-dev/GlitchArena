-- The Storm Harpy's numbers, so they are easy to tune. What each
-- move looks like is in enemies/storm_harpy.json.

local M = {
    ENEMY = "storm_harpy",  -- enemies/storm_harpy.json: its HP there is for one player
    NAME = "Storm Harpy",
    ABOUT = "Dives, claws and blasts cones in front and behind. Keep its only stone whole: at 75% health it is your cover from a howl that kills.",    -- for the picker's window
    STEP = 2,           -- its level is nine times this, and it gives the gear set of this step
    TOUGHNESS = 1,   -- times the HP of its step (settings.BOSS_HP); the HP in its enemy file doesn't count
    GAME_HP = 3000,   -- its body's HP in the game itself, for its stagger (common.flinch)
    WAIT_MOVE = "chase",    -- until a player comes close (mech_approach.lua): it hovers in place

    -- The fight is made for a group. With a single player there is nobody to share
    -- its attention or to help them up, so it is softer. The howl still kills.
    ALONE = {
        damage = 0.6,       -- times the damage of every hit
        wait = 1.4,         -- times the seconds between its cones and plain attacks
        flock_first = true, -- no plain attacks while the two harpies are up, only cones
    },

    CONE_EVERY = { 6, 8 },  -- seconds from one cone to the next, at least and at most
    CHASE_SPEED = 7,        -- metres per second towards the nearest player
    CHASE_STOP = 4,         -- metres from that player it stops at
    TURN_SPEED = 200,       -- degrees per second
    -- How long each move still turns after its player; then it holds its way, which
    -- is the time to step aside.
    AIM_SECONDS = { cone_front = 0.3, cone_back = 0.3, claw = 0.5, dive = 0.7 },

    -- Its plain attacks, between one cone and the next: claws when its player is
    -- near, a dive when they are farther, and now and then a dive from near too.
    MELEE_EVERY = { 1.5, 3 },   -- seconds of chasing between them, at least and at most
    CLAW_RANGE = 6,         -- metres
    DIVE_RANGE = 18,
    DIVE_CHANCE = 0.25,     -- from near, 0 to 1

    REEL_SECONDS = 3,       -- the longest a hit keeps it from its next move

    -- What each attack hits, by the signal its move sends when it lands: a cone from
    -- the harpy, `length` metres long and `half_angle` degrees to each side.
    -- single: it can only hurt the player the harpy goes after, and only if they are
    -- still within that reach; it goes past everyone else. All of them
    -- take a fixed amount of HP, so whoever has more of it can survive more.
    -- launch and lift: metres per second a player flies off with, along the cone and
    -- upwards; without them the player only flinches.
    -- breaks_stone: whether it wears the stone down.
    HITS = {
        cone_front = { damage = 900, length = 18, half_angle = 35, launch = 9, lift = 5, breaks_stone = true },
        cone_back = { back = true, damage = 900, length = 18, half_angle = 35, launch = 9, lift = 5,
            breaks_stone = true },
        claw = { single = true, damage = 200, length = 7, half_angle = 50 },
        talon = { single = true, damage = 100, length = 6, half_angle = 50 },    -- the small harpies
        -- it lands during the rush, so it reaches a little behind the harpy too
        dive = { single = true, damage = 350, length = 14, half_angle = 18, behind = 4,
            launch = 5, lift = 3 },
    },

    -- The stone that stands from the start. Every cone that hits it makes it
    -- smaller, down to ROCK_LEAST, and the last one breaks it. It is the only cover
    -- from the howl at 75% HP, which kills.
    ROCK_ANGLE = 180,       -- degrees around HOWL_SPOT
    ROCK_DISTANCE = 14,     -- metres from HOWL_SPOT
    ROCK_HITS = 5,
    ROCK_SCALE = 6,         -- times its own size
    ROCK_LEAST = 2.5,
    ROCK_SIZE = 2,          -- metres around its middle that a cone can hit
    HOWL_SIGNAL = "storm_signal",
    HOWL_HP = 0.75,         -- share of its HP it howls at
    HOWL_DAMAGE = 1,        -- share of a player's full HP

    -- At this share of its HP it calls two harpies. Each one drops an orb of its
    -- colour, and an orb gives a shield to whoever walks into it.
    FLOCK_HP = 0.5,
    FLOCK_SIGNAL = "storm_call",
    FLOCK = { red = "red_harpy", purple = "purple_harpy" },   -- enemies/<name>.json
    FLOCK_DISTANCE = 8,     -- metres from HOWL_SPOT they appear at, on opposite sides
    TALON_EVERY = { 3, 5 }, -- seconds between a small harpy's attacks
    COLORS = { "red", "purple" },
    ORB_COLORS = { red = 0xFFFF0000, purple = 0xFF7A00FF },
    ORB_LABELS = { red = "RED", purple = "PURPLE" },
    ORB_RADIUS = 1.5,       -- metres
    ORB_GLOW = { 0.75, 0.5, 0.25 },     -- smaller circles over the orb, as shares of its
                            -- radius: they add up to a stronger colour
    ORB_GAP = 5,            -- metres between the two orbs at least
    SHIELD_SECONDS = 6,
    SHIELD_RADIUS = 5,      -- metres around the place where the orb lay

    -- At this share of its HP it charges in the middle twice, once in each colour, in
    -- a random order. Only a shield of the same colour holds the explosion back,
    -- and no new orbs appear: the ones of the two harpies have to be saved for this.
    LAST_HP = 0.25,
    LAST_SIGNALS = { red = "storm_red", purple = "storm_purple" },
    LAST_TEXT = { red = "Use the RED orb!", purple = "Use the PURPLE orb!" },
    LAST_GAP = 4,           -- seconds from the first explosion to the second charge

    -- It is kept low enough to be hit from the ground, except while it howls.
    MIN_HEIGHT = 1,         -- metres above the floor
    MAX_HEIGHT = 2,
    SINK_SPEED = 6,         -- metres per second
}

M.PHASES = { M.HOWL_HP, M.FLOCK_HP, M.LAST_HP }     -- for F6 (dev_skip.lua)

return M
