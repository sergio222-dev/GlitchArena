-- The Golem's numbers, so they are easy to tune.

return {
    ENEMY = "golem",        -- enemies/golem.json: its HP there is for one player
    NAME = "Golem",
    ABOUT = "Only its medallions take damage. Mind the marks on the floor: its lasers and explosions land there.",    -- for the picker's window
    STEP = 3,           -- its level is nine times this, and it gives the gear set of this step
    TOUGHNESS = 0.51,   -- times the HP of its step (settings.BOSS_HP); the HP in its enemy file doesn't count
    GAME_HP = 22000,   -- its body's HP in the game itself, for its stagger (common.flinch)
    PHASES = { 0.75, 0.5, 0.25 },   -- for F6 (dev_skip.lua)

    -- Between its plain attacks, which the game chooses, it uses the powers of the
    -- phase it is in, in this order, over and over. A phase begins below `hp`, a share
    -- of its HP. With `trap_every` it also sends a mini golem (TRAP) that many seconds
    -- after the last one is gone; "trap" in the rotation sends one as a power. With
    -- `bombs` the phase begins with the BOMBS, and with `lava` the LAVA comes after them.
    STAGES = {
        { hp = 1, rotation = { "laser", "tumult", "explosion", "tumult" } },
        { hp = 0.75, rotation = { "laser_triple", "tumult", "explosion", "tumult" }, trap_every = { 15, 22 } },
        { hp = 0.5, rotation = { "laser_triple", "tumult", "explosion", "tumult", "trap" }, bombs = true },
        { hp = 0.25, rotation = { "laser_triple", "tumult", "explosion", "tumult", "trap" }, bombs = true, lava = true },
    },
    FIRST_TRAP = 4,         -- seconds from the beginning of a phase to its first trap
    POWER_EVERY = { 5, 7 }, -- seconds between the end of a power and the next one

    -- With a single player: `damage` multiplies what the powers take and `wait` the
    -- seconds between them.
    ALONE = { damage = 0.6, wait = 1.3 },

    TURN_SPEED = 150,       -- degrees per second it turns to its target with
    AIM_SECONDS = { laser = 0.5, laser_triple = 0.5, tumult = 0.5 },    -- how long it keeps turning

    -- A straight line from the golem through its target. The line is set, and shown
    -- on the floor, when the move sends laser_lock; it burns at laser_fire. The triple
    -- one has a line for each of up to three players.
    TRIPLE = 3,
    LASER = { damage = 700, half_width = 1.75, length = 60, step = 4 },

    -- One circle under each player, set and shown at explosion_lock; they blow up at
    -- explosion_fire.
    EXPLOSION = { damage = 600, radius = 4.5, launch = 5, lift = 6 },

    -- A small cone in front of it. Each one that hits adds a stack of the debuff:
    -- everything from the golem takes `more` of its damage more per stack. Another
    -- hit starts the seconds again.
    TUMULT = { damage = 200, length = 10, half_angle = 35 },
    DEBUFF = { more = 0.25, seconds = 25 },

    -- A mini golem (enemies/mini_golem.json: its HP there is for one player). It is a
    -- small cyclops painted as stone, because the game never wakes a second golem
    -- while the boss is there.
    -- It takes `damage` every `every` seconds from the player it holds. With a single
    -- player it only hunts them, from `hunt_distance` metres away.
    TRAP = {
        ENEMY = "mini_golem", damage = 40, every = 1,
        distance = 3, hunt_distance = 10,
    },

    -- One mini golem in the middle and `around` it, `distance` metres away, all blowing
    -- up `seconds` after they are awake (at most `wake` after they came). Each reaches
    -- `radius` metres, or more when walls push them together and a gap would be left.
    -- However many reach a player, they hurt once.
    BOMBS = {
        ENEMY = "mini_golem", around = 6, distance = 34, radius = 23,
        seconds = 20, wake = 12,
        damage = 1000, launch = 5, lift = 7, blast = 5,
        most_room = 15,
    },

    -- Mini golems that hunt the players, from `distance` metres off the middle. Where
    -- one dies a pool stays until the fight ends: `damage` every `every` seconds.
    -- They have `toughness` times the HP of the other mini golems.
    LAVA = {
        ENEMY = "mini_golem", count = 2, distance = 15, toughness = 2,
        radius = 18, damage = 60, every = 0.5,
    },

    WARNING_SECONDS = 5,    -- a warning goes by itself when its power was cut short
}
