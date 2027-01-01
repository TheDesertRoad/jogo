# Worlds and SMBX physics

## Worlds
- Files live in `assets/worlds/`. `assets/worlds/1.txt` is a small example.
- Browser: Tab (or the Levels/Worlds button) switches folders. N creates a new map or level.
- The editor shows WORLD MODE or LEVEL MODE. Each mode only lists the objects that make sense there.
- Title screen Enter opens `start_world` from `assets/settings/world.txt` (empty = levels, as before).
- On the map: arrows walk, jump or Enter plays the level, Esc saves and goes to the title.
- Saves are text files, `saves/<world>.txt`, in the LOVE save folder. Delete one to start over.

## Objects
| id | use | main properties |
|---|---|---|
| map_start | where a new game begins | name |
| player_world_path | one step of a road; place one per tile | speed, state, requires, hidden, reach, links |
| map_level | level entrance | level, title, requires, unlock, on_clear |
| map_roamer | hammer-bro style enemy | level, every, speed |
| color_switch | sets switch_<color>, on maps and in levels | color, mode (toggle or on) |
| color_block | solid while its color is on | color, invert |
| shared_relay | fires outputs from flags | requires, on_true, on_false |

Keep path nodes on the same row or column. For gaps, raise `reach` or list names in `links`.

## Shared flags
- Set by outputs: `on_touched=shared.set(bridge)`, `shared.clear(bridge)`, `shared.toggle(bridge)`.
- Read by `requires=bridge,!other` on map objects and shared_relay.
- Made automatically: `switch_red`, `cleared:<level>`, `cleared:<level>:<exit>` (exit= on trigger_goal).

## Walker and states
`assets/player/world.txt` sets the image, frames, speed, tint and sounds. A state comes from `state=` on a
path node, `map_state=` in an entity or tile TXT under the walker, or liquid tiles (`swim`).
An entity TXT may also set `map_speed=`, `map_image=` and `map_tint=`.
Weather, lights and triggers work on maps as they do in levels.

## Physics and objects
- `assets/settings/smbx.txt` holds the numbers in original SMBX units. `physics_model=classic` restores the old movement.
- Carrying: hold Run. Release throws, Up throws upward, Down puts it down.
- Vegetables: stand on a root_crop, hold Down and press Run.
- Per NPC: `hold=head|front`, `on_hit_self=die|bounce|continue`, `on_land=rest|break`, `kick_speed=`.

## What is and is not a 1:1 port
Ported from smbx-legacy-source: walking, running, skidding, friction, jump height and hold, stomp bounce,
shell speed, throw velocities, NPC gravity and walking speed, permanent ice blocks, turn on contact,
face the player, respawn off screen, pulling vegetables.
Not ported: swimming, slopes, flight, mounts, and the individual AI of bosses and special enemies.
Those still behave as this project had them.
