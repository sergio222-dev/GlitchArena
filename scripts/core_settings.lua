-- The numbers every boss shares. Each boss's own are in boss_<boss>_settings.lua.

return {
    -- The one number of the balance: a boss's step, 1 for the first. Each step makes a
    -- player's weapon, armour and level stats, and a boss's HP, this many times the last
    -- one's: from the starting gear to step 15, weapons get 20 times stronger (the game's
    -- first sword has 55, the expansion's Ruin-Bringer's Woe 1100). A whole set of a step
    -- is 9 levels (PIECE_LEVELS). odd/tools/make_gear.py reads this line for the items.
    STEP_RATE = 20 ^ (1 / 15),
    -- The HP of a boss of step 1, for one player with the gear of the step before. Each
    -- boss_<boss>_settings.lua has its STEP, and TOUGHNESS for one easier or harder to reach.
    BOSS_HP = 15200,
    -- The HP of the wolf's body in the game itself: what its stagger limits and its damage are made for.
    GAME_HP = 35000,
    -- What the HP in a helper's enemy file is multiplied by, for one player.
    HELPER_HP = 0.7,

    -- The bosses to choose from, each a file in scripts/ that returns its rules. The
    -- first one is chosen until a player picks another.
    BOSSES = { "wolf", "harpy", "golem" },
    -- The bench in the room where they are chosen, one of ROOM.FURNITURE.
    PICKER = {
        pos = { x = 733.51, y = 79.89, z = 2061.92 },
        label = "Choose a boss or class",
        size = { w = 0.5, h = 0.55 },   -- of its window, as a share of the screen
        -- a small first boss beside it; yaw in radians, 0 towards +z
        NPC = { enemy = "picker_wolf", pos = { x = 731.61, y = 80.19, z = 2062.92 }, yaw = math.pi },
    },
    SEAT_REACH = 4,     -- how far from its pos a bench's seat can be: whoever sits there opens it
    CLOSET = { pos = { x = 725.11, y = 79.91, z = 2055.52 }, label = "Dresser" },    -- its chest: POS in client/scripts/dev_dresser.lua

    -- Where players choose the skills in their slots (scripts/prog_skills.lua).
    TRAINER = {
        OBJECT = "Gm51_131",    -- a low table with a lantern
        pos = { x = 736.01, y = 79.89, z = 2052.92 },    -- in the room
        label = "Skill trainer",
        size = { w = 0.38, h = 0.5 },   -- of each of its two windows, as a share of the screen
    },

    -- Every player adds the HP of one, and each one after the first also multiplies
    -- the total by this: 1 is the plain sum, 1.15 is x1, x2.3, x3.97, x6.08...
    BOSS_HP_GROWTH = 1.15,
    -- The score of a won fight, from 0 to 100: PERFECT_LIVES lives lost per player, a full
    -- health bar each, still make 100, and each one more takes LIFE_PERCENT.
    PERFECT_LIVES = 1,
    LIFE_PERCENT = 20,
    -- Its rank: the first one whose `percent` it reaches. `potions` of each kind come with the boss's chest, and its
    -- gear set but for the pieces in `without`; `hint` tells how to get those. S is to give a
    -- secret item too, still to be decided.
    RANKS = {
        { name = "S", percent = 100, potions = 3, tomes = { skill = 1, master = 1 }, dye = true, without = {} },
        { name = "A", percent = 80, potions = 2, tomes = { skill = 1 }, without = {} },
        { name = "B", percent = 51, potions = 1, tomes = {}, without = { weapon = true, shield = true },
            hint = "Reach rank A to get the weapon too." },
        { name = "C", percent = 0, potions = 0, tomes = {}, without = { weapon = true, shield = true, head = true },
            hint = "Reach rank B to get the helmet too, and rank A for the weapon." },
    },
    -- The colours for the gear, which everyone has: red, green and blue, from 0 to 1. They tint, so dark
    -- gear stays dark. A boss can give one of them polished into metal: DYE in its settings has its
    -- `color` here and its `finish` (client/scripts/dev_dye.lua), for the ranks with `dye`.
    DYES = {
        { id = "red", name = "Red", 0.6, 0.03, 0.03 },
        { id = "orange", name = "Orange", 0.8, 0.22, 0.03 },
        { id = "gold", name = "Gold", 0.8, 0.5, 0.08 },
        { id = "green", name = "Green", 0.03, 0.35, 0.06 },
        { id = "blue", name = "Blue", 0.03, 0.1, 0.6 },
        { id = "pink", name = "Pink", 0.8, 0.2, 0.4 },
        { id = "brown", name = "Brown", 0.25, 0.1, 0.04 },
        { id = "white", name = "White", 0.9, 0.9, 0.9 },
        { id = "black", name = "Black", 0.02, 0.02, 0.02 },
    },
    -- The tomes that ranks give besides, as many as their `tomes` says. A player spends one at the trainer
    -- to raise a weapon skill of their class to level `to` (prog_skills.lua). In the game itself level 3
    -- only comes from a relic, so here it takes the best rank.
    TOMES = {
        { id = "skill", name = "Skill Tome", to = 2 },
        { id = "master", name = "Master Tome", to = 3 },
    },
    -- How many levels each weapon skill has. One that is not here can't be raised: Hard Slash (hs1) has
    -- a second level, but it is not finished.
    SKILL_LEVELS = {
        [1] = 2, [2] = 3, [3] = 2, [4] = 3, [13] = 3, [14] = 3, [15] = 2, [17] = 2, [24] = 2,
        [25] = 2, [28] = 2, [34] = 2, [35] = 3, [50] = 3, [51] = 3, [52] = 2, [53] = 2, [54] = 3,
        [55] = 3, [56] = 2, [57] = 2, [58] = 2, [59] = 2, [60] = 2, [61] = 2, [62] = 3, [63] = 3,
        [110] = 3, [111] = 2,
    },
    -- The potions of each player, the same numbers for each kind: a class begins with START, a good rank
    -- gives more, up to MAX, and whoever loses a fight with none left gets AFTER_DEFEAT. The items are the
    -- game's Fine Mincemeat Roborant and Fine Harspud Roborant; `kept` is where what is left is saved.
    POTIONS = {
        START = 3, MAX = 5, AFTER_DEFEAT = 1,
        KINDS = {
            { name = "Health potions", item = 43, kept = "potions" },
            { name = "Stamina potions", item = 57, kept = "stamina_potions" },
        },
    },

    FIGHT_MINUTES = 7,     -- how long a fight should last; the log tells the TOUGHNESS for it
    START_DISTANCE = 15,    -- metres from the boss at which a player starts the fight
    BOSS_SPOT = { x = 704.23, y = 73.71, z = 1994.96 },

    COUNTDOWN = 5,          -- seconds between the circle and the fight
    RESULT_SECONDS = 8,     -- how long the result stays before the next try
    CONGRATULATIONS_SECONDS = 8,    -- how long the window with the rank stays; the boss's body goes with it

    -- What a beaten boss leaves, with its gear set inside.
    CHEST = {
        OBJECT = "Gm51_127",    -- a wooden cabinet: DD2gether's list has no chest
        ANGLE = 90, DISTANCE = 14,      -- from HOWL_SPOT, on the start circle's side
        RADIUS = 2.5,           -- how near a player has to be to open it
        COLOR = 0xFFFFC030,
    },

    LAUNCH_SPEED = 10,      -- metres per second away from the howl, for a player it hits
    LAUNCH_LIFT = 7,        -- and upwards

    -- The howl lands when its animation says so (the howl_impact signal, on the
    -- same frame as the explosion). HOWL_SECONDS is the countdown on screen: change
    -- it together with the "speed" of the howl moves.
    HOWL_IMPACT = "howl_impact",
    SIGNAL_GRACE = 6,       -- seconds to wait for a late signal before going on without it
    HOWL_SECONDS = 9,       -- the time to reach cover
    HOWL_RESULT_SECONDS = 4,
    -- the middle of the arena, where the boss dashes to before it howls
    HOWL_SPOT = { x = 688.18, y = 73.92, z = 1997.67 },
    DASH_SECONDS = 0.5,
    DASH_HEIGHT = 1.5,      -- metres it rises on the way, over gaps in the floor

    -- The circles on the floor, the same for every boss.
    WARNING_COLOR = 0xFFFFE000,     -- yellow: something is about to land here
    HARM_COLOR = 0xFFFF0000,        -- red: it hurts right now
    SAFE_COLOR = 0xFF30FF30,        -- green: it does not reach here

    -- The arena's edge, closed while a fight lasts. Posts show it, and whoever goes
    -- past it is pushed back. It has to be wider than
    -- the wolf's PILLARS.distance and CHARGE_DISTANCE.
    ARENA_RADIUS = 40,      -- metres from HOWL_SPOT
    ARENA_POST = "Gm51_565",    -- tall gravestone
    ARENA_POSTS = 30,       -- none where the arena has a wall of its own or no floor
    ARENA_POST_SCALE = 4,
    ARENA_POST_GAP = 2,     -- metres the posts stand outside the edge
    ARENA_PULL = 20,        -- metres per second an enemy is pushed back at, at most
    WALL_GAP = 4,           -- metres kept free in front of a wall
    STRAY_DISTANCE = 25,    -- a player this far past the edge is brought to the circle
    STRAY_SECONDS = 10,     -- between two tries

    -- What lies around the ring in every fight, for the players to pick up, throw and break. The
    -- directions, in degrees around HOWL_SPOT, are the middles between the ways of the wolf's
    -- stampede (its CHARGE_ANGLES), so it meets none of this unless somebody moved it.
    PROPS = {
        STONES = {
            OBJECT = "Gm80_009_01",
            ANGLES = { 20, 45.7, 71.4, 97.1, 122.9, 148.6, 200, 225.7, 251.4, 277.1, 302.9, 328.6 },
            DISTANCES = { 17, 23, 30, 36 },     -- metres from HOWL_SPOT
            STRAY = 1,      -- metres each one may lie away from there, so they don't look sown
        },
        -- Each camp takes the place of its direction's stones from `FROM` metres on. What is in it goes by
        -- metres to the side and towards the middle, from the tent.
        CAMPS = {
            ANGLES = { 45.7, 122.9, 200, 328.6 }, DISTANCE = 33, FROM = 23,
            TENT = "Gm83_139",
            THINGS = {
                { "Gm50_000_11", -2.8, 4 }, { "Gm50_000_99", -1.4, 4.6 }, { "Gm50_000_11", -2.4, 5.6 },
                { "Gm50_041_31", 0.2, 5 }, { "Gm50_041_31", 0.2, 6.2 },
                { "Gm04_014", 2, 4.4 }, { "Gm04_014", 2.8, 5.6 },    -- the explosive barrels
            },
        },
        -- What each kind takes from any boss in a hit: a share of the HP it has for one player, so
        -- it doesn't grow with the group, and a share of what staggers it, for one player too.
        HITS = {
            gm80_009_01 = { damage = 0.05, stagger = 0.1 },     -- stone
            gm50_000_11 = { damage = 0.03, stagger = 0.05 },    -- crates
            gm50_000_99 = { damage = 0.03, stagger = 0.05 },
            gm50_041_31 = { damage = 0.03, stagger = 0.05 },    -- jar
            gm04_014 = { damage = 0.08, stagger = 0.15 },       -- explosive barrel
        },
        -- The most that any other object of the game fills of what staggers the boss.
        MOST_STAGGER = 0.1,
        KEEP = 5,           -- metres free around where the players and the boss come in
        BACK_SECONDS = 60,  -- until one that was broken or lost is there again
        BACK_CLEAR = 3,     -- metres a player must be away for that
    },

    -- The game's lantern: every player always has one, filled between fights (prog_lantern.lua).
    LANTERN = { FULL = 86, USED = { 87, 88, 89 } },

    STONE = "Gm51_617",     -- standing stone in a ring of rocks
    STONE_SCALE = 4,        -- times its own size
    STONE_RADIUS = 2.5,     -- metres it covers to each side of its middle

    -- The gear sets, from the first to the best: "level" is their step, that of the boss that gives
    -- them. What each piece adds to the player's level is in PIECE_LEVELS.
    -- Their items are items/<id>_*.json.
    SETS = {
        { id = "recruit", name = "Recruit's", level = 0 },      -- what everyone starts with
        { id = "wolf", name = "Wolfhide", level = 1 },
        { id = "storm", name = "Stormfeather", level = 2 },
        { id = "golem", name = "Stoneheart", level = 3 },
    },
    -- The levels a piece adds for each step of its set: the first boss's body and legs make 4, with the
    -- helmet 6 and with the weapon 9, and every boss after it the same again. A body piece worn with
    -- nothing on the legs, as robes are, counts for both. The shield is part of the weapon; cloaks
    -- and rings add none, they are kept for the hidden prizes.
    PIECE_LEVELS = { body = 2, legs = 2, head = 2, weapon = 3 },
    -- What levels give, before the game's own share for the class (a Fighter gets 1.4
    -- times the Hitpoint): LEVEL_STATS spread over the levels of a step; of STEP_STATS,
    -- what STEP_RATE adds to it in a step. A stat left out stays the game's.
    LEVEL_STATS = { Hitpoint = 200 },
    STEP_STATS = { Attack = 110, MagicAttack = 110, Defence = 72, MagicDefence = 72 },

    -- The classes to choose from. "job" is the vocation of the game it is made
    -- from, "id" that vocation's name, also in the items' files, skills the game's ids or the package's own, for the slots in order,
    -- "known" all of those the class can choose from at the trainer (without it, only those),
    -- "weapon" and "about" what the picker's window tells of it,
    -- "cores" and "augments" the passive skills it can learn, one for each boss it beats, and
    -- "start" the stats it has on top of the game's level 1: what the game gives by level 20.
    CLASSES = {
        { job = 1, id = "fighter", name = "Fighter", weapon = "Sword and shield",
            about = "Holds the line up close: blocks for the group and keeps the boss's attention.",
            shield = true, skills = { 1, 2, 3, 4 },
            cores = { 5, 6, 7, 8 },     -- True Deflect, Tusk Toss, Steeled Foundation, Enchanted Counter
            augments = { 4, 5, 6, 7, 8 },     -- Provocation, Mettle, Thew, Dominion, Diligence
            start = { Hitpoint = 531, Stamina = 207, Attack = 85, Defence = 78, MagicAttack = 42, MagicDefence = 38, Blow = 19, Weight = 11 } },
        { job = 2, id = "archer", name = "Ranger", weapon = "Bow",
            about = "Hits from afar and keeps moving. Takes little punishment.",
            skills = { 13, 14, 15, 17 },
            cores = { 9, 10, 12, 11 },     -- Leaping Punt, Parting Shot, Swift Nock, Puncture Dart
            augments = { 9, 10, 11, 12, 13 },     -- Ambuscade, Endurance, Radiance, Lethality, Avidity
            start = { Hitpoint = 379, Stamina = 248, Attack = 78, Defence = 60, MagicAttack = 56, MagicDefence = 64, Blow = 19, Weight = 11 } },
        { job = 3, id = "mage", name = "Priest", weapon = "Staff",
            about = "Heals the group and strengthens its weapons.",
            skills = { 25, 28, 34, 35 },
            cores = { 13, 15, 14 },     -- Focused Bolt, Quickspell, Levitate
            augments = { 14, 15, 16, 17, 18 },     -- Apotropaism, Beatitude, Intervention, Perpetuation, Exaltation
            start = { Hitpoint = 303, Stamina = 207, Attack = 52, Defence = 48, MagicAttack = 98, MagicDefence = 90, Blow = 19, Weight = 11 } },
        { job = 5, id = "warrior", name = "Warrior", weapon = "Greatsword",
            about = "Slow, heavy blows and the most health of all.",
            skills = { "hs1", 50, 51, 53, 52, 56 },
            known = { "hs1", 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 110, 111 },
            -- 50 Goring Lunge, 51 Rending Sweep, 52 Skyward Sunder, 53 Gale Slash, 54 Surging Strike,
            -- 55 Tidal Fury, 56 Bellow, 57 Knoll Breaker, 58 Savage Lash, 59 Revivify, 60 Ladder Launch,
            -- 61 Arc of Might; the expansion's, which everyone has: 110 Iron Cleave, 111 Blood Pact
            cores = { 23, 24, 21, 22 },     -- Bulwark, Breakneck Strike, Chain of Blows, Repulse
            augments = { 24, 25, 26, 27, 28 },     -- Vitality, Impact, Pertinacity, Dominance, Intrepidity
            start = { Hitpoint = 569, Stamina = 207, Attack = 98, Defence = 72, MagicAttack = 42, MagicDefence = 32, Blow = 19, Weight = 11 } },
        { job = 6, id = "sorcerer", name = "Wizard", weapon = "Archistaff",
            about = "The strongest magic, from afar. Needs time to cast and falls easily.",
            skills = { 24, 25, 62, 63 },
            cores = { 25, 15, 14 },     -- Bursting Bolt, Quickspell, Levitate
            augments = { 29, 30, 31, 32, 33 },     -- Asperity, Stasis, Constancy, Catalysis, Sagacity
            start = { Hitpoint = 303, Stamina = 207, Attack = 46, Defence = 42, MagicAttack = 112, MagicDefence = 96, Blow = 19, Weight = 11 } },
    },

    -- Where players arrive for the fight, inside the arena's ring.
    CIRCLE = { pos = { x = 688.18, y = 73.70, z = 2023.67 } },

    -- Where players get ready between fights (scripts/hub_room.lua). To move it, change every
    -- position in here, in PICKER and in TRAINER by the same distance.
    ROOM = {
        pos = { x = 736.01, y = 79.89, z = 2058.12 },   -- the places below are measured from here
        -- Where its walls are, from pos. What is beyond x = -7 is for the closet.
        FROM = { x = -12, z = -6.6 },
        TO = { x = 7, z = 6.6 },
        LAND = { x = 738.51, y = 79.99, z = 2056.12 },  -- where players arrive
        DOOR = {        -- in the arena
            pos = { x = 688.18, y = 73.70, z = 2023.67 }, radius = 2.5, color = 0xFF40FFA0, label = "To the room",
        },
        START = {       -- the fight begins when everyone is in here
            pos = { x = 739.81, y = 79.89, z = 2061.12 }, radius = 2.5, color = 0xFFA040FF, label = "To the fight",
        },
        -- x, y and z from pos. A slab is the game's stacked stone slabs, 4.5 m high, 6.5 wide
        -- and 14.5 long once client/scripts/hub_room.lua makes it 6 times bigger. A plank table
        -- is 2.53 high, 7.9 wide and 3.5 long at 3.8 times. Tables overlap, so that there is
        -- no gap, and neighbours are 1 cm apart in height, or their planks would flicker.
        PIECES = {
            { object = "Gm05_042", tag = "room_table", x = -3.8, y = -2.53, z = -4.95 },     -- floor
            { object = "Gm05_042", tag = "room_table", x = 3.8, y = -2.54, z = -4.95 },
            { object = "Gm05_042", tag = "room_table", x = -3.8, y = -2.54, z = -1.65 },
            { object = "Gm05_042", tag = "room_table", x = 3.8, y = -2.53, z = -1.65 },
            { object = "Gm05_042", tag = "room_table", x = -3.8, y = -2.53, z = 1.65 },
            { object = "Gm05_042", tag = "room_table", x = 3.8, y = -2.54, z = 1.65 },
            { object = "Gm05_042", tag = "room_table", x = -3.8, y = -2.54, z = 4.95 },
            { object = "Gm05_042", tag = "room_table", x = 3.8, y = -2.53, z = 4.95 },
            { object = "Gm05_042", tag = "room_table", x = -9.4, y = -2.55, z = -4.95 },    -- floor of the closet
            { object = "Gm05_042", tag = "room_table", x = -9.4, y = -2.56, z = -1.65 },
            { object = "Gm05_042", tag = "room_table", x = -9.4, y = -2.55, z = 1.65 },
            { object = "Gm05_042", tag = "room_table", x = -9.4, y = -2.56, z = 4.95 },
            { object = "Gm51_568", tag = "room_slab", x = -6.7, y = -5, z = 0 },    -- under it, in case of a gap
            { object = "Gm51_568", tag = "room_slab", x = -12.9, y = -5, z = 0 },
            { object = "Gm51_568", tag = "room_slab", x = -0.5, y = -5, z = 0 },
            { object = "Gm51_568", tag = "room_slab", x = 5.7, y = -5, z = 0 },
            { object = "Gm51_568", tag = "room_slab", x = 10.2, y = -0.5, z = 0 },      -- walls
            { object = "Gm51_568", tag = "room_slab", x = -15.2, y = -0.5, z = 0 },
            { object = "Gm51_568", tag = "room_slab", x = 0, y = -0.5, z = 9.8, yaw = math.pi / 2 },
            { object = "Gm51_568", tag = "room_slab", x = 0, y = -0.5, z = -9.8, yaw = math.pi / 2 },
            -- a bit further out: where two walls overlap, their stones would flicker
            { object = "Gm51_568", tag = "room_slab", x = -11, y = -0.5, z = 9.85, yaw = math.pi / 2 },
            { object = "Gm51_568", tag = "room_slab", x = -11, y = -0.5, z = -9.85, yaw = math.pi / 2 },
        },
        TROPHY_WALL = 6.55,     -- z from pos of the face of the wall behind PICKER's bench, for each boss's TROPHY
        -- x and z from pos; it goes on the floor, whose height is measured there.
        FURNITURE = {
            { object = "Gm50_165_Indoor", tag = "room_flame", x = 5.4, z = -5 },    -- candelabra
            { object = "Gm50_165_Indoor", tag = "room_flame", x = -5.4, z = -5 },
            { object = "Gm05_054_Indoor", tag = "room_flame", x = 5.4, z = 5 },     -- candlestick
            { object = "Gm05_054_Indoor", tag = "room_flame", x = -5.4, z = 5 },
            { object = "Gm51_074_01", tag = "room_bench", x = -2.5, z = 3.8, yaw = math.pi },   -- PICKER's bench
            { object = "Gm50_165_Indoor", tag = "room_flame", x = -10.6, z = -5 },
            { object = "Gm05_054_Indoor", tag = "room_flame", x = -10.6, z = 5 },
            { object = "Gm51_127", tag = "room_closet", x = -11.2, z = 0, yaw = math.pi / 2 },     -- a wooden cabinet
        },
    },

    -- Whom the boss goes for (scripts/mech_enmity.lua): the player the game has it hate most. Its
    -- hate starts at 100, nearness adds about 100 less one a metre, damage a twentieth of itself
    -- for some seconds, and Bellow about 400. To take the boss's attention, a player needs MARGIN
    -- more than the one it is after.
    ENMITY = { MARGIN = 10 },
}
