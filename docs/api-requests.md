# What we would like in DD2gether's api

For the author of DD2gether, from [bossStrat](../README.md), a boss mode for up to 8 players.

The api covers most of what the mode does, and thank you for it. This is the rest: what we had to take
from DD2gether's own code (`require("coop/...")`) or do straight in the game with REFramework, where an
update can break it. It was checked against DD2gether alpha-0.40.2 and the
[documentation](https://github.com/But-Frog/forge-documentation) on 2026-12-27. If something here
already exists, we missed it and would be glad to know.

The calls are only examples of what would do. Each part says where our own version is, in case it helps.

## Already in DD2gether, not in the api

These are likely the cheapest: the code exists, and a documented call would be enough. The first three
matter most to us, as every boss depends on them.

| # | What we need | What we use now | A call that would do | Our files |
|---|---|---|---|---|
| 1 | Play and stop a Forge move of an enemy, and know if one is playing. The api only has `opening`, when it spawns | `forge/move_runner`: `editor`, `in_move` | `api.enemies.play(id, move)`, `stop(id)`, `move(id)` | `scripts/boss_*`, `scripts/mech_*`, `scripts/scene_intro.lua` |
| 2 | Where an enemy is now, which way it faces, and its HP. `pos` in `api.enemies.get` is its spawn point | `modes/unit_bodies`: `chara`, then the game | `position`, `facing` and `hp` in the enemy's row | `scripts/core_common.lua` |
| 3 | Turn an enemy towards a place, or move it a little each frame | `forge/turning`, `move_runner.push_root` | `api.enemies.turn(id, pos, degrees)`, `push(id, x, y, z)` | `scripts/core_common.lua`, `scripts/boss_wolf_powers.lua` |
| 4 | The floor under a place, and the first wall between two | `core/raycast` | `api.world.floor(pos)`, `api.world.hit(from, to)` | `scripts/core_common.lua`, `scripts/hub_room.lua` |
| 5 | Push this game's own player a little each frame, to hold or slow them | `move_runner.push_root` | `api.players.push(x, y, z)` in the client half | `client/scripts/mech_ring.lua`, `mech_slow.lua` |
| 6 | A supported way to watch functions of the game and to run something at a safe moment | `core/hook_registry`, `frame_queue`, `hook_lane`, `safe_state` | The same modules, documented as stable | Most of what is in the next section |
| 7 | An effect to look at, that hurts nobody | `sync/shells/cast` | `api.effects.play(name, pos)` | `client/scripts/mech_blast.lua` |
| 8 | Know which skill step this player is in, and go to another or stop | `modes/skill_runner` | `api.skills.playing()`, `go(step)`, `stop()` in a vocation's script | `client/scripts/skill_rekka.lua`, `skill_landing_jump.lua` |
| 9 | Hold the player's controls and camera during a scene | `gui/input_owner` | `api.players.hold(true or false)` in the client half | `client/scripts/scene_intro.lua` |
| 10 | The language of this player's game | `modes/custom_items_service` | `api.session.language` | `client/scripts/core_language.lua` |
| 11 | Know when a warp has ended | `sync/connect_warp` | A callback, or `yaw` in `api.players.warp` | `client/scripts/mech_arrival.lua` |
| 12 | Set a level without the level-up sign | We wrap `modes/native_xp` | `set_level(pid, level, { quiet = true })` | `client/scripts/prog_quiet_levels.lua` |

## Not in DD2gether's api, done straight in the game

| # | What we need | What the api has today | A call that would do | Our files |
|---|---|---|---|---|
| 13 | Damage a player, with or without knocking them down | `heal` and `revive` | `api.players.hurt(pid, amount, opts)` | `client/scripts/core_hurt.lua` |
| 14 | Change or stop a hit before it lands: shields, debuffs, a side that takes no damage | Rates for a whole enemy, when it spawns | A callback, `on_hit(api, hit)`, that can change `hit.damage` | `client/scripts/mech_shield.lua`, `mech_shield_side.lua`, `mech_debuff.lua` |
| 15 | How much damage each player did to an enemy | Only who killed it | `player`, `enemy` and `damage` in that callback | `client/scripts/mech_enmity.lua` |
| 16 | Choose which player an enemy goes for | `aggro`, for all the players | `api.enemies.target(id, pid)` | `client/scripts/mech_enmity.lua` |
| 17 | An enemy that is a friend and does nothing, to use as a figure | Nothing | `friendly = true` and `still = true` when it spawns | `scripts/hub_npc.lua`, `client/scripts/hub_peaceful.lua` |
| 18 | People of the game: place them, dress them, give them a pose, keep them quiet | Nothing | `api.npcs.spawn(type, pos, { yaw, clothes, pose, silent })` | `client/scripts/core_people.lua` |
| 19 | Background music for each player, at the music volume, with a fade and with the game's own turned down | `api.sounds` plays from a place, at the effects volume | `api.music.play(name, { loop, fade })`, `stop({ fade })` | `client/scripts/scene_music.lua`, `scene_game_music.lua` |
| 20 | A camera for a scene: from a place, looking at another, for some seconds | Nothing | `api.camera.look(from, at, seconds)`, `release()` in the client half | `client/scripts/scene_intro.lua` |
| 21 | Objects that players use: sit down, open. Who did, and a way to keep one for a single player | Objects that stay put | `on_gimmick_used(api, id, pid)`, `api.gimmicks.lock(id, pid)` | `client/scripts/hub_seat.lua`, `dev_dresser.lua` |
| 22 | The size of an object and the strength of its light | `yaw`, `tag`, `id`, `persist` | `scale` and `light` when it is placed | `client/scripts/hub_room.lua` |
| 23 | The colours of what a player wears | Nothing | `api.characters.dye(pid, slot, colours)` | `client/scripts/dev_dye.lua` |
| 24 | Buttons, on the keyboard and the gamepad | Only inside windows | `api.input.pressed(action)` in the client half | `client/scripts/skill_rekka.lua`, `skill_landing_jump.lua` |
| 25 | Attack and defence of gear multiplied for a while, for a level sync | `add_bonus_stats`, in whole points | Rates next to the points: `{ Attack = "x0.8" }` | `client/scripts/prog_level_sync.lua` |

## Small things

| # | What | Why |
|---|---|---|
| 26 | A marker without its hum, or a `silent` option | Its circle is drawn with a spell whose sound never ends, which is tiring in a room where players wait. We mute it in `client/scripts/hub_quiet_circles.lua` |
| 27 | A marker's `label` only up to some distance, or only for some players | It is seen from anywhere, so the signs of one place show in another. We draw our own with `api.hud.label` |
| 28 | Text in `api.hud` with a size | We draw what a boss says with `imgui` and `gui/fonts`, in `client/scripts/scene_speech.lua` |
| 29 | Compressed sounds from Convert | Two songs of 6 minutes, 15 MB as mp3, take well over 100 MB converted. Every player downloads that, and GitHub refuses files over 100 MB |
| 30 | A warning when another launcher is already open | The new one cannot take port 9091. The game then talks to the old one and the mode does not load, with nothing on screen to say why |

## If only a few are possible

1. Playing an enemy's moves and knowing where it is (1, 2, 3).
2. A callback for hits, and hurting a player (13, 14, 15).
3. Hooks and safe moments as a stable part of the api (6). With that, a mode can do the rest by itself.

The whole list of what we use, by file, is in [what-we-use.md](what-we-use.md).
