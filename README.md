# bossStrat

A boss mode for [DD2gether](https://github.com/But-Frog/forge-documentation), the co-op mod of Dragon's
Dogma 2. Up to 8 players get ready in a room, choose a boss and fight it in the arena.

This repository is the package itself. It goes in
`reframework/data/dd2gether-v2/packages/sergiodev/bossstrat/`, in the game's folder.

## Turning on the test keys

The test keys are off by default, so players never have them. To turn them on, create
`reframework/data/bossstrat_dev.json` in the game's folder:

```json
{ "tools": true }
```

Then start the game again. The file is not part of the package. Set it to `false` to see the mode as
a player does.

## Test keys

| Key | What it does | When it works |
|---|---|---|
| F2 | Opens the menu of the room's people: add or remove them, change their clothes, colours, pose and place | Alone, between fights, and only where the package has its `.git` folder |
| F4 | Records your character's looks, gear and pose, for the simulated player. Stand still with the weapon away | Any time |
| F5 | Draws a lava pool on the floor, larger with each press, with green circles where its edge should be. The press after the last size removes it | Alone |
| F6 | Lowers the boss's HP to where its next phase begins, and after the last phase to almost nothing | Alone, in a fight |
| F7 | Makes you immune, or ends it. The screen shows the damage each hit would have done | Alone |
| F8 | Notes where you stand and how much open floor there is around you | Any time |
| F9 | Reloads the package and restarts the mode from the room, without closing the game | Alone |
| F9, in the Forge Studio | Reads the enemies, skills and skill scripts again. With unsaved changes it asks for a second press | In the studio |
| F10 | Lists every object the game can create | Any time |
| F11 | Goes to the arena and shows the next page of objects from the F10 list, with their names. The press after the last page removes them | After F10 has been used once |
| Shift+F11 | Skips to the next folder of objects | As F11 |
| Alt+F11 | Shows the objects of the page one at a time | As F11 |

F9 is not enough after converting sounds: the game loads new sounds only when it starts.

In the scene before a fight, holding Space or A (Cross) for a second votes to skip it. That is part of
the mode and is always on.

## Files the tools write

All of them are in the game's `reframework/data/` folder, except the list of people.

| File | Written by | What it holds |
|---|---|---|
| `client/scripts/hub_people_list.lua`, in this package | F2 | The room's people, the same for every player |
| `bossstrat_body.json` | F4 | Your character, for the simulated player |
| `bossstrat_spots.json` | F8 | The places you noted |
| `bossstrat_gimmicks.json` | F10 | The game's objects |

## Finding a problem

The log is `re2_framework_log.txt`, in the game's folder. It starts over each time the game starts, and
the one before is kept as `re2_framework_log.prev.txt`. The mode's lines contain `bossstrat`:

```sh
grep bossstrat re2_framework_log.txt
```

- **The mode does not load, and the log repeats `handshake sent`.** Check that only one DD2gether
  launcher is open. An old one keeps the connection, and the game talks to it instead.
- **An error in a script after F9.** It is shown on screen, and the version that was running goes on.
- **No music in a fight.** The log says `it has to be converted` when the sounds were not converted.
- **How long a fight takes.** After each fight, the `meter:` line tells how fast the boss lost HP.

## Music

The songs are in `sounds/music/`, and `MUSIC` in `scripts/core_settings.lua` says which boss has which.
Each song is two files with the same music: a muffled one, heard until the fight begins, and the full
one. They have to be the same length and in time with each other.

After changing a sound, press **Convert** on the launcher's **Sounds** card and start the game again.
The converted files are not compressed, so their size depends on the length, the sample rate and the
number of channels, not on the quality of the mp3.

## Where things are

What each file takes from DD2gether and what straight from the game is in
[docs/what-we-use.md](docs/what-we-use.md). What we would like its api to offer is in
[docs/api-requests.md](docs/api-requests.md).

`scripts/` has the rules, which run on the host's game. `client/scripts/` has what runs on every
player's game. The start of each file's name tells what it is about:

| Prefix | What it is about |
|---|---|
| `boss_` | One boss and its settings |
| `core_` | Shared settings and helpers |
| `dev_` | Test tools. The dresser and the dyes (`dev_dresser*.lua`, `dev_dye.lua`) also have this prefix, but they are part of the mode |
| `hub_` | The room |
| `mech_` | Mechanics of the fights |
| `prog_` | Classes, gear, levels and rewards |
| `scene_` | Scenes, speech and music |
| `skill_` | Skills |
