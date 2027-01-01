PIP'S LANTERN RUN (LOVE 11.x)   run: love path/to/this/folder
Play: arrows, Z jump/swim, X run/shoot, down enters warps, Enter start, Esc title, F5 reload assets.

EDITOR (F1; F1 again saves and playtests)
- Loot: place an NPC or item on a block or brick. In Select, set count for several hits.
- Warp: place trigger_warp, set target to the name of another object (any section). key=none is instant.
- Path: T names the track, place path_node in order, then set path=thatname on any objects (speed, loop=1).
- Sections, autoscroll, background, music: Level tab (left/right click). Select tab edits names and values.

ASSETS
tilesets/*.txt   image= for the set, or image= inside a [tile] to use another PNG; material=
materials/*.txt  solid, semisolid, liquid, friction, accel, damage
backgrounds/*.txt color= then [layer] image, speed (parallax), speed_y, drift, y
npcs/*.txt       one per NPC or trigger; category= sets the palette group; props= lists editable per-copy properties; inputs= restricts incoming entity inputs
player/mario.txt   shared image, [physics], forms such as [small], [ice], [kite], and [state_*] event sections

NEW: drag the yellow strips to resize a section (Ctrl+Z undoes). Level tab: scroll both ways.
O on the title screen opens options. particles/*.txt sets effects. Materials: climb, conveyor, bounce.
Animation: give any tile or NPC frames= and fps= (frames sit side by side in the PNG).

SCRIPTING: name an object, then give another an output such as on_killed=door1.enable,spawn1.spawn:2
Events: start touched killed bounce killedplayer timer(set timer=) warp activate end
Inputs: enable disable toggle kill activate spawn; player.hurt player.kill
info_target spawns npc= where it stands. trigger_autopilot script=right:2,jump:0.2,down:1,wait:1,pose:1
Warps: style=down, up, left, right, door or instant. Water needs trigger_swim; lava needs trigger_hurt.
NPC sounds: sound_death, sound_touch, sound_collide, sound_idle. Tiles: sound_break, sound_touch, particle.
Materials and particles: one txt each in assets/materials and assets/particles.

EDITOR: toolbar and sidebar work by mouse. In Select, click to pick, drag to move, right click deletes.
category= in a tile or NPC txt sets its palette group. Grid button: 32 to 2 (right click goes back).
TRIGGERS: affects=player, npc, all, or an npc id/name. PLAYER: all player forms and [state_*] sections live in assets/player/mario.txt; special forms such as ice and kite are sections inside that file. Rules: assets/gameplay/*.txt.
Left Shift releases the reserve item.

Hold run to grab shells and roots, release to throw. root_crop: contains=<npc id>.
Moving tile: put tile_mover on a tile, set period/ampx/ampy or path. Any object accepts those and size.
Slopes, roofs/ceilings and straight walls use editable collision lines stored in level TXT files. Level 3 is a workshop with the new objects. Particles: spin, fade, tint.
Tiles/NPCs: tint=r,g,b and alpha. Background layers: scale, tint, alpha.

COLLISION LINES: press 7 or choose Line, then click-drag. Horizontal/angled segments can be floors, roofs/ceilings, both or all; vertical segments block left/right movement. Hold Shift to lock to X (horizontal) or Y (vertical). Select a line to open its floating, resizable Collision Line Properties window. Lines support conveyor, ice/friction, damage, bounce, solid/enabled and visual settings. Old slope and roof tile definitions are replaced by level TXT line records.
AUTOSCROLL: place two or more camera_track objects in order (speed, wait). trigger_scroll speed=0 pauses it.
GOAL: trigger_goal walk=tiles, pose=seconds; th sets pole height. Level 4 shows a camera track.

LEVEL BROWSER: F1 opens it. Enter edits, N new, D copy, R rename, Del twice deletes. Level 5 shows the new features.
EDITOR: press Help (or H) for all controls. Esc returns to the level list.
PIPE PLANT (nipper): place it on the tile just above a pipe (left or right half centres it).
dir=up/down/left/right, shoot=1, rise, stay, hide, range, offset.
LIGHTS: light_environment (darkness, sun, player_light), light, light_spot (angle 90=down, cone, sweep).
WEATHER: trigger_weather; drag its green corner in Select. type, angle (0=right 90=down), speed, density, collide, tile.
WATER: assets/water/*.txt (default.txt supplies defaults; additional profiles can be selected with wave_set= on a tile). env_shake: touch it, activate it by output, or set every=seconds.
powder_keg: stomp to light it, hold run to carry, release to throw. switch_button swaps coins and bricks. cannon fires cannonballs.

=== NEW IN THIS VERSION ===
MOVES (assets/gameplay/default.txt turns each on/off, also underwater): down in mid-air = ground pound;
push into a wall and jump = wall jump; jump again right after landing while running = double/triple jump.
KITE: run until the meter fills, jump, then tap jump to fly. Run key = tail swipe.
MOUNT (lantern_newt): land on it. Run = tongue / spit / use ability, down = swallow, down+jump = get off.
  Settings in assets/npcs/lantern_newt.txt. Add ability=fire|wings|quake|speed|star or gives=... to any npc.
REWARDS: [eat_reward_x], [kill_reward_x], [collect_reward_x] sections in the gameplay txt.
EDITOR: Enter or double click an object (Select tool) = Object Properties with Properties / Outputs / Inputs.
  "pick" targets an object by clicking it. Fg button (B) paints fake walls. Section autoscroll is in the sidebar.
LIGHT: assets/lighting.txt (on/off, shadows, pixel size, bands). Any npc or tile: light_radius=, light_color=.
PARTICLES: assets/particles/*.txt; any npc or tile: emit=smoke, emit_rate=; or place particle_emitter.
LEVELS: 5 shows the effects, 6 lines up the new creatures. Mario equivalents: MARIO_EQUIVALENTS.txt

TILESET CREATOR: In the level editor, click Tiles on the top toolbar. Drop a PNG/JPG image or existing .txt into the window, set the tile size, select cells, and edit materials, flags and custom properties. Save writes assets/tilesets/<name>.txt and the image.

ASSET DEFINITION EDITOR: Click Data on the editor toolbar. Edit NPC/entity definitions, player forms and states, particles, gameplay rules, backgrounds, materials and water profiles. Choose a file on the left, then edit ROOT or a named section. The flag checklist edits boolean features; dropdowns offer valid kinds, categories, AI, actions, materials, forms, particles, sounds, images and references. Add/rename/remove properties and sections, create new definitions, duplicate/rename/delete files, save, or drop an existing .txt into the window. Dropping a legacy ice.txt/kite.txt player power-up merges its sections into mario.txt. NPC definitions support kind=, category=, ai=, action=, props=, inputs= and custom properties. Object Properties still has the live Outputs and Inputs wiring tabs.

RELOAD: Click Rld on the level editor toolbar or press F5. The loader rescans supported asset folders and picks up new, changed and removed text definitions, tilesets, NPCs, materials, backgrounds, particles, gameplay rules and water profiles. Pip power-up forms and [state_*] sections live in assets/player/mario.txt; any other player .txt files in assets/player are also discovered. Game defaults (lives, coins_per_life, timer_rate and first_level) are in [game] inside assets/gameplay/default.txt; assets/config.txt now stores controls only.

Editor palette windows: see PALETTE_WINDOWS.md for the movable Tiles and Objects/NPCs palettes, custom tabs/sections, search, drag-and-drop organization, and modeless Object Properties behavior.

UPGRADED GAMEPLAY SYSTEMS: See GAMEPLAY_SYSTEMS_GUIDE.md for foreground parallax,
circular secret walls, the stationary Whomp, physics-box triggers, warps, camera tracks,
weather profiles, sound aliases and the red snail. The Data editor now includes Weather,
Parallax and shared Sounds definitions. No new image assets are required by this upgrade.
