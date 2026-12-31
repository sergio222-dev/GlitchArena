-- The Alpha Wolf's numbers, so they are easy to tune.

return {
    ENEMY = "alpha_wolf",   -- enemies/alpha_wolf.json: its HP there is for one player
    NAME = "Alpha Wolf",
    ABOUT = "Calls its pack and howls: hide behind a stone, or the howl hits you. A shield covers its left side.",    -- for the picker's window
    DYE = { color = "red", finish = "chrome" },     -- what it gives for the gear; see DYES in core_settings.lua
    ARENA = "hollow",   -- of core_arenas.lua; what stands at an angle and distance below was chosen for it
    STEP = 1,           -- its level is nine times this, and it gives the gear set of this step
    TOUGHNESS = 1,   -- times the HP of its step (settings.BOSS_HP); the HP in its enemy file does not count
    PHASES = { 0.75, 0.5, 0.25 },   -- for F6 (dev_skip.lua)
    -- What hangs on the room's wall for whoever has beaten it (prog_trophies.lua): the shield it
    -- wears, Firebird Ensign. x and y of its middle from the middle of the room's floor, and its
    -- height, in metres.
    TROPHY = { weapon = "wp01_107_00", x = -2.5, y = 2.4, height = 1.1 },
    WAIT_MOVE = "scene_stand",      -- until a player comes close (mech_approach.lua); nothing hurts it in it

    -- The scene before the fight (scripts/scene_intro.lua). It walks in from `distance` metres away
    -- to the middle, at `speed` metres per second, while the lines with `walk` last; walk and
    -- stand are its moves.
    -- text: the lines of the subtitle by language; English for any other.
    -- shot: where the camera stands: `angle` degrees around it from its front, `distance` metres from its
    -- head and `height` over it, getting `closer` by so many metres. Under 4 m it is not
    -- allowed: the game makes the wolf see-through.
    INTRO = {
        enemy = "alpha_wolf", walk = "scene_walk", stand = "scene_stand", distance = 24, speed = 2,
        lines = {
            { walk = true, seconds = 3.5, shot = { angle = 20, distance = 15, height = -1 },
                text = { es = { "Deténganse." }, en = { "Halt." } } },
            { walk = true, seconds = 3.5, shot = { angle = -75, distance = 8, height = -0.5 },
                text = { es = { "Los he observado." }, en = { "I have watched you." } } },
            { walk = true, seconds = 6.5, shot = { angle = 25, distance = 17, height = 1 },
                text = { es = { "No hay corrupción en ustedes... y sin embargo, vienen a buscarlo." },
                    en = { "There is no corruption in you... and yet, you come seeking it." } } },
            { seconds = 5, shot = { angle = 10, distance = 6.5, height = 0, closer = 1.5 },
                text = { es = { "¿Saben lo que hay del otro lado de esa puerta?" },
                    en = { "Do you know what lies beyond that door?" } } },
            { seconds = 3.5, shot = { angle = -50, distance = 5, height = -0.6 },
                text = { es = { "No. Claro que no." }, en = { "No. Of course not." } } },
            { seconds = 4, shot = { angle = 0, distance = 5, height = 0.2, closer = 0.8 },
                text = { es = { "Ese fue el precio: olvidar." }, en = { "That was the price: to forget." } } },
            { seconds = 4.5, shot = { angle = 65, distance = 6, height = 0.3 },
                text = { es = { "Me hicieron para cuidar de los suyos." },
                    en = { "I was made to watch over your kind." } } },
            { seconds = 4.5, shot = { angle = -25, distance = 5, height = -0.4 },
                text = { es = { "No me pidan que los ayude a hacerse daño." },
                    en = { "Do not ask me to help you harm yourselves." } } },
            { seconds = 3, shot = { angle = 40, distance = 9, height = -1 },
                text = { es = { "Den la vuelta." }, en = { "Turn back." } } },
            { seconds = 4.5, shot = { angle = 0, distance = 6.5, height = 0, closer = 2 },
                text = { es = { "Todavía puedo dejarlos ir." }, en = { "I can still let you go." } } },
        },
    },

    -- What it says once the fight is on (scripts/scene_speech.lua), each line once and in order: `phases` by its
    -- share of HP. At the end, one line at random of `defeated` or `wins`. wait: seconds of silence before a line.
    SPEECH = {
        phases = {
            { hp = 1, lines = {
            { seconds = 4, text = {
                es = "Entonces han sido engañados.",
                en = "Then you have been deceived." } },
            { seconds = 5.5, text = {
                es = "Los contendré... aunque me odien por ello.",
                en = "I will hold you here... even if you hate me for it." } },
            { wait = 20, seconds = 5, text = {
                es = "Ninguna amenaza cruzará mientras yo arda.",
                en = "No threat shall cross while I still burn." } },
            { wait = 20, seconds = 5.5, text = {
                es = "Conozco ese golpe. He visto miles como él.",
                en = "I know that blow. I have seen thousands like it." } },
            { wait = 20, seconds = 5, text = {
                es = "No quiero destruirlos. Solo apartarlos.",
                en = "I do not want to destroy you. Only to turn you away." } },
            { wait = 20, seconds = 5, text = {
                es = "¿Quién les dijo que la magia era el peligro?",
                en = "Who told you that magic was the danger?" } },
            { wait = 20, seconds = 5, text = {
                es = "Los suyos lo entregaron todo por abrirla.",
                en = "Your people gave everything to open it." } },
            } },
            { hp = 0.5, lines = {
            { wait = 2, seconds = 6.5, text = {
                es = "Estoy... viejo. Hay partes de mí que ya no responden.",
                en = "I am... old. There are parts of me that no longer answer." } },
            } },
            { hp = 0.25, lines = {
            { wait = 2, seconds = 7.5, text = {
                es = "Pero recuerdo la última orden. Protegerlos. Incluso de ustedes mismos.",
                en = "But I remember the last order. Protect you. Even from yourselves." } },
            } },
        },
        defeated = {
            { wait = 1, seconds = 6.5, text = {
                es = "He fallado... No. Ustedes no lo entienden, y no es su culpa.",
                en = "I have failed... No. You do not understand, and it is not your fault." } },
            { wait = 1, seconds = 10, text = {
                es = "Escuchen. Si la puerta se cierra y algo vuelve a despertar... no corran hacia su luz. No respondan cuando los llame.",
                en = "Listen. If the door closes and something wakes again... do not run toward its light. Do not answer when it calls you." } },
            { wait = 1, seconds = 5.5, text = {
                es = "Perdónenme... no pude mantenerlos a salvo.",
                en = "Forgive me... I could not keep you safe." } },
        },
        wins = {
            { seconds = 7.5, text = {
                es = "Descansen. La amenaza ha sido contenida... Lamento que la amenaza fueran ustedes.",
                en = "Rest. The threat has been contained... I am sorry that the threat was you." } },
        },
    },

    -- Between its plain attacks, which the game chooses, it uses the powers of the phase it
    -- is in, in this order, over and over. A phase begins below `hp`, a share of its HP, with
    -- the move `opening`, if it has one. With `monoliths` the MONOLITHS come then. With `fury`,
    -- every `seconds` after the opening everything it does hurts `more` of its damage more,
    -- without end: the players race against it.
    STAGES = {
        { hp = 1, rotation = { "breath", "heat", "breath", "spit" } },
        { hp = 0.75, opening = "pack_howl",
            rotation = { "breath", "heat", "breath", "hunt", "breath", "spit", "crimson" } },
        { hp = 0.5, monoliths = true,
            rotation = { "breath", "heat", "breath", "hunt", "breath", "spit", "crimson" } },
        { hp = 0.25, opening = "rage_howl", fury = { seconds = 30, more = 0.1 },
            rotation = { "breath", "heat", "breath", "hunt", "breath", "spit", "crimson" } },
    },
    POWER_EVERY = { 9, 12 },    -- seconds between the end of a power and the next one
    -- A power waits for the end of what the wolf is doing, this many seconds at most. The breath
    -- never cuts a grab: after these seconds of one the next power goes instead.
    BUSY_SECONDS = 15,
    FAR = { spit = true, hunt = true },     -- these go for the farthest player, the rest for its target
    TURN_SPEED = 180,           -- degrees per second it turns to its target with
    AIM_SECONDS = { breath = 0.6, spit = 0.6, crimson = 0.25 },     -- how long it keeps turning
    WARNING_SECONDS = 6,        -- a warning goes by itself when its power was cut short

    -- In the powers `damage` is the HP one takes, the same from everyone, so whoever has more of
    -- it can survive more; `alone` multiplies it with a single player. At level 6 a Warrior has
    -- about 1600, a Fighter 1350, a Ranger 1000, a Priest 850 and a Wizard 700.

    -- A small cone in front of it, at once. Each one that hits slows the player: `first` of
    -- their speed, twice as much with each more, up to `most`. Another starts the seconds again.
    -- It waits until its target is within `from` metres; after `patience` seconds the next power
    -- of the rotation goes instead.
    BREATH = {
        from = 6, patience = 5, damage = 20, length = 9, half_angle = 35,
        slow = { first = 0.05, most = 0.64, seconds = 180 },
    },

    -- Around it: nothing up to `near` metres, then more and more up to `full`, where it
    -- takes all its damage. It ends at `radius`.
    HEAT = { damage = 1000, near = 5, full = 11, radius = 16 },

    -- It lands where the `targets` farthest players stood, once on each, and its fire stays.
    SPIT = {
        targets = 2, damage = 150, alone = 0.6,
        fire = { radius = 4, seconds = 240, every = 0.5, damage = 30 },
    },

    -- It runs at the farthest player for `seconds` at most, and leaps from `leap_from`
    -- metres; `leap_aim` seconds into the leap it stops turning. What the leap takes is in its move.
    HUNT = {
        speed = 14, turn = 200, seconds = 6, leap_from = 9, leap_aim = 0.5, fire_every = 4,
        fire = { radius = 2.5, seconds = 20, every = 0.5, damage = 30 },
    },

    -- A cone over the whole arena, 3 seconds after it shows: the frames are in its move.
    CRIMSON = { damage = 800, alone = 0.75, half_angle = 35, step = 6 },

    -- `dogs` walk around each one, `circle` metres away, at `speed` metres per second. After `seconds`
    -- and `blast_seconds` more they explode. BLAST is the HP that takes, by what is left of all their HP
    -- together, 1 being all of it. Between two of its points it grows by multiplying, so it gets
    -- out of hand quickly: from 0.8 on nobody lives. Nobody is healed before it.
    MONOLITHS = {
        ENEMY = "monolith", DOG = "monolith_dog",
        ANGLES = { 2, 130 }, distance = 14, dogs = 3, circle = 2.8,
        seconds = 60, wake = 12, blast_seconds = 1.5, color = 0xFFC040FF,
        BLAST = {
            { left = 0.1, damage = 70 }, { left = 0.25, damage = 350 }, { left = 0.5, damage = 650 },
            { left = 0.8, damage = 4000 }, { left = 1, damage = 10000 },
        },
    },

    -- The stones that cover from its howls. They stand all through the fight and nothing breaks
    -- them but a howl. The two left for the last howl are on opposite sides, and it breaks them.
    PILLARS = {
        OBJECT = "Gm80_217",
        ANGLES = { 160, 43, 335, 280 },     -- degrees around the arena's middle
        distance = 15,      -- metres from there; one stands nearer where there is a gap or a wall
        scale = 1,          -- times its own size
        cover = 2.5,        -- metres it covers to each side of its middle
        clear = 5,          -- metres the wolf must be away after a hunt for them to stop it again
    },

    -- The rock on a pillar that a player pushes onto the wolf. It stands from the start of the
    -- fight, with one rock for all of it (mech_tower.lua). The game itself moves the rock. What its blow does is in settings.PROPS.HITS. Distances are metres from the pillar's middle, away from the ladder.
    ROCK = {
        PILLAR = "Gm62_100", OBJECT = "Gm80_019_01", LADDER = "Gm80_089",
        SIZE = { low = -0.07, high = 4.14 },  -- the rock's, from the point it is placed by; measured again each time
        -- Where the pillar stands in the wolf's arena, as core_arenas.lua measures, and the angle its rock
        -- falls towards. `clear`: metres around it and around the blow without loose stones.
        SPOT = { angle = 221, distance = 13, towards = 44, clear = 3.5 },
        BACKS = { 0.3, 0 }, -- where it is tried, in order, until it stays up by itself; at 0.6 or more it falls
        lands = 4,          -- about where it comes down
        radius = 2.5,       -- metres around there, for the circle on the floor
        speed = 3,          -- metres per second it has to come down at to count as a blow
    },

    -- The howls, by the signal their move in enemies/alpha_wolf.json sends.
    --   breaks  which of the PILLARS it breaks when it lands; they still cover from it
    --   seconds the countdown: change it together with the "speed" of the move
    --   damage  the HP that the howl takes without cover
    --   wolves  pack wolves that join when it ends, per player
    HOWLS = {
        howl_signal = { breaks = { 2, 4 }, seconds = 13, damage = 600, wolves = 0 },     -- below 75% HP
        rage_signal = { breaks = { 1, 3 }, seconds = 13, damage = 900, wolves = 0 },     -- below 25% HP
    },
    PACK_WOLF = "pack_wolf",
}
