# What each thing is made with

The mode is built on three layers. Use the first one that can do the job:

1. **DD2gether's api** (`api.*`). Documented, and meant for modes. It keeps the players' games in step.
2. **DD2gether's own code** (`require("coop/...")`). Not documented for modes: any version may change it.
3. **The game itself**, through REFramework (`sdk`, `re`, `draw`, `imgui`, `reframework`). An update of
   the game may change it, and nothing done there reaches the other players by itself.

In the lists below a file is in `client/scripts/` unless it says `scripts/`.

## 1. The api

| Part | What we use it for |
|---|---|
| `api.state` | What every game has to know: the phase of the fight, who sits where |
| `api.mailbox` | What a player asks the host for: a seat, a dye, skipping the scene |
| `api.players`, `api.characters` | Who is there, their health and place; class, gear, skills and level |
| `api.enemies` | The bosses and what they call |
| `api.gimmicks` | The furniture of the room and the objects of the fights |
| `api.markers` | Circles on the ground, those that warn of an attack among them |
| `api.ui`, `api.hud` | Windows; signs and cards |
| `api.data` | What is kept between sessions |
| `api.loot` | Clearing the floor after F9 |
| `api.log`, `api.authority` | The log; who the host is |

29 of the 95 files need nothing else.

## 2. DD2gether's own code

| What for | Modules of `coop/` | Used by |
|---|---|---|
| Watching or changing a function of the game. Always this, never `sdk.hook`, so that DD2gether and the mode do not get in each other's way | `core/hook_registry` | Everything in section 3 marked with (h) |
| Doing something at a safe moment of the frame | `core/frame_queue`, `core/hook_lane`, `core/safe_state` | Whatever writes to the game |
| Playing or stopping the moves of a boss or a player | `forge/move_runner`, `forge/turning`, `modes/skill_runner` | The bosses, `mech_*`, `skill_*`, both `scene_intro` |
| Finding floor and walls | `core/raycast` | `hub_trophies`, `scene_intro`, `scripts/core_common`, `scripts/hub_room`, `dev_*`, `scripts/dev_rock_test` |
| Finding the body of an enemy or a player | `forge/look`, `modes/unit_bodies`, `sync/enemies/lookup`, `sync/puppet_bodies/access` | `hub_peaceful`, `mech_enmity`, `mech_monolith`, `mech_shield_side`, `scene_intro`, `dev_dye`, `dev_hate`, `scripts/core_common`, `scripts/hub_npc`, `scripts/mech_enmity` |
| The golem's body parts | `sync/enemies/unit_scales` | `scripts/boss_golem_body` |
| Places in the world, and spells only to look at | `sync/shells/shared`, `sync/shells/cast` | `hub_seat`, `mech_blast`, `hub_quiet_circles`, `scripts/hub_room` |
| Clothes and colours | `forge/human_fit`, `forge/material_params` | `core_people`, `dev_people_menu`, `dev_dye` |
| Moving a person of the game | `sync/copy_moves` | `core_people` |
| Objects the api does not offer | `sync/gimmicks/shared`, `sync/enemies/spawner`, `modes/gimmick_catalog` | `dev_dresser`, `dev_gimmick_*`, `mech_objects` |
| Hanging the trophies | `forge/forge_objects`, `forge/model_loader`, `forge/skin_rig`, `forge/weapon_models` | `hub_trophies` |
| Sounds | `forge/sound_files` | `hub_peaceful` |
| Windows, fonts and who has the keys | `modes/ui`, `gui/fonts`, `gui/input_owner` | `prog_party`, `dev_people_menu`, `scene_speech`, `scene_intro` |
| Items, language, levels and skills | `modes/custom_items`, `modes/custom_items_service`, `modes/native_xp`, `modes/custom_skills_service` | `prog_level_sync`, `core_language`, `prog_quiet_levels`, `skill_rekka` |
| Knowing when a trip ends | `sync/connect_warp` | `mech_arrival` |
| Where the package is, and loading its files | `modes/package_files`, `modes/packages` | `hub_people`, `skill_rekka`, `vocations/warrior_skills`, `dev_reload` |
| F4 and F9 | `core/network`, `core/wire`, `modes/loader`, `modes/client_scripts`, `modes/package_content`, `modes/custom_skills`, `modes/forge_service`, `forge/creations`, `forge/forge_package`, `forge/library`, `forge/studio/studio` | `dev_record_body`, `dev_reload`, `dev_studio_reload`. `prog_quiet_levels` uses the loader too, and `skill_*` the studio |

## 3. The game itself

(h): it watches or changes a function of the game.

| What for | Why not the api | Files | Classes of the game |
|---|---|---|---|
| People of the game, their clothes and poses (h) | It has none | `core_people`, `dev_people_menu` | `NPCManager`, `GenerateManager`, `GenerateExecuteDistributor`, `NpcTalkWorker`, `PartSwapper` |
| Colours of gear | It has none | `dev_dye` | `via.render.Mesh` |
| The camera | It has none | `scene_intro`, `dev_dresser_camera`, `dev_people_camera`, `mech_arrival` | The main camera, `CameraManager` |
| What the boss says, under its health bar | It cannot tell where the bar is | `scene_speech` | `GuiManager`, `via.gui.GUI` |
| Quiet circles and a quiet small wolf (h) | It cannot mute | `hub_quiet_circles`, `hub_peaceful` | `SoundContainer`, `WwiseContainerApp`, `Shell` |
| Damage: dealing it, changing it, stopping it (h) | It cannot hurt a player nor change a hit | `core_hurt`, `mech_shield`, `mech_shield_side`, `mech_debuff`, `mech_trapped`, `prog_lives`, `scripts/boss_golem_body` | `HitController`, `DamageRagdollBlow` |
| Who the boss goes for (h) | It cannot choose | `mech_enmity` | `TargetController`, `CharacterManager` |
| How near the boss is to staggering or falling (h) | It does not tell | `dev_stagger` | `HitController`, `ActionManager` |
| How much the boss hates each player | It does not tell | `scripts/mech_enmity`, `dev_hate` | `HateSystem`, `HateCalculator`, `TargetController`, `CharacterManager` |
| The small wolf as a friend (h) | Every enemy is hostile | `hub_peaceful` | `BattleManager`, `TargetController`, `HitController` |
| Pushing, slowing or turning the player | It can only move them to a place | `mech_ring`, `mech_slow`, `mech_arrival` | `CharacterManager` |
| Seats and the closet's chest (h) | It does not tell who uses an object | `hub_seat`, `dev_dresser` | `InteractiveObject` |
| Size and light of the room's objects | `api.gimmicks` places them as they are | `hub_room` | `via.render.PointLight` |
| Skills with follow-ups, and the leap (h) | It does not read buttons | `skill_rekka`, `skill_landing_jump` | `PlayerInputProcessorDetail`, `via.hid.GamePad` |
| Attack and defence in a fight of a lower level (h) | It can only add to them | `prog_level_sync` | `EquipParam` |
| Finding a body near a place | It gives ids and places, not the body | `mech_blast`, `mech_monolith`, `scripts/hub_room`, `scripts/scene_intro` | `CharacterManager`, `EnemyManager` |
| What a thrown object takes from the boss (h) | It cannot change a hit | `mech_throws` | `HitController`, `GimmickBase` |
| The blow of a tower's rock when a guest pushed it | It cannot hurt an enemy nor ask for a reaction | `scripts/mech_rock` | `HitController`, `DmgReaction` |
| Showing in every game the fall that one of them works out | It does not share where a loose object of ours is | `mech_rock_fall` | `via.dynamics.RigidBodySet`, `CharacterManager` |
| Letting the wolf run through the objects of the fight | Its objects are always solid | `mech_solid` | `via.physics.Colliders`, `CompositeColliderSet` |
| Objects that can be picked up and broken (h) | It places them unbreakable | `mech_objects`, `dev_gimmick_browser` | `InteractiveObject`, `GimmickBase`, `ObjectCarry` |
| Test keys and their files | They are ours alone | `dev_*` | `reframework:is_key_down`, `json` |
| Writing the list of the room's people | It writes no files of the package | `hub_people` | `fs` |

## Adding something new

- Look for it in the api first, then for how DD2gether does it, and only then in the game.
- Anything done in the game itself is done on one computer. If the others have to see it, the host says so
  in `api.state` and every game does its part.
- Put what goes straight to the game in one file, with a comment that says why the api was not enough.
- Watch functions of the game with `hook_registry`, and change things from `frame_queue` or `hook_lane`.

## After an update

- **Of DD2gether:** section 2 is what may break.
- **Of the game:** section 3 is.

Play one fight alone and look for `bossstrat` in the log before playing with others (see the
[README](../README.md#finding-a-problem)).
