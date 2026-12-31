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
| F3 | Shows how much hate the game has the boss hold against each player, and whom it is really after. Below, its stagger and knockdown by part of the body. It all goes to the log too | On the host, in a fight |
| F4 | Records your character's looks, gear and pose, for the simulated player. Stand still with the weapon away | Any time |
| F5 | Draws a lava pool on the floor, larger with each press, with green circles where its edge should be. The press after the last size removes it | Alone |
| Shift+F5 | Tests the rock that falls on the wolf. In the wolf's ring it puts up the ring of the fight, the tower at its place with the rock on top, and a wolf that stands still. Climb up and push the rock: the game moves it, and the screen tells the HP the wolf lost and whether it fell. The next press clears it, to start over. Leaving the arena takes the ring away | Alone, between fights |
| Ctrl+Shift+F5 | Chooses another place for that tower: circles show where it would go, ahead of you, in red where it does not fit. Shift+F5 builds it there | As Shift+F5 |
| F6 | Lowers the boss's HP to where its next phase begins, and after the last phase to almost nothing | Alone, in a fight |
| F7 | Makes you immune, or ends it. The screen shows the damage each hit would have done | Alone |
| F8 | Notes where you stand and how much open floor there is around you | Any time |
| Shift+F8 | Opens a list of places of the game's map and of the spots saved with F8, and takes you to the one you choose, to the wolf's ring or back to the arena. It also turns night into day | Alone, between fights |
| F9 | Reloads the package and restarts the mode from the room, without closing the game | Alone |
| F9, in the Forge Studio | Reads the enemies, skills and skill scripts again. With unsaved changes it asks for a second press | In the studio |
| F10 | Lists every object the game can create | Any time |
| F11 | Goes to the arena and shows the next page of objects from the F10 list, with their names. The press after the last page removes them | After F10 has been used once |
| Shift+F11 | Skips to the next folder of objects | As F11 |
| Alt+F11 | Shows the objects of the page one at a time | As F11 |
| Ctrl+F11 | Lets the objects of the page be used and broken, or stops it. Some can crash the game. The first pages, of things to throw, always allow it | As F11 |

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
- **How long a fight takes.** After each fight, the `meter:` line tells how fast the boss lost HP.

## Releasing a version

Change `version` in `package.json` and push to `main`. The Package workflow makes the release
`v<version>` with the package's zip, which is what the launcher's **Download from GitHub** button
gets. A push with a version that is already released only leaves the zip in the workflow's run.

Host with the released version: the launcher refuses the download when the host's `client/` is not the
same as the release's.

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
| `scene_` | Scenes and speech |
| `skill_` | Skills |
