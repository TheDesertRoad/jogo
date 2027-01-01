# Gameplay systems and configuration notes

## Background foreground layers
Foreground artwork is now configured in the selected background TXT, not in section settings. Open `assets/backgrounds/hills.txt` or another background file and add a `[layer]` section with `foreground=1`. Set `image`, `speed`, `speed_y`, `scale`, `y`, `alpha`, and `drift`. The image must already exist in `assets/backgrounds/`; no artwork is generated. The Backgrounds category in the Data editor edits these sections.

## Camera tracks
Place `camera_track` node entities in the level. Their `order` property determines travel order, `speed` is camera travel speed in pixels per second, and `wait` is a pause in seconds at the node. Camera track nodes are now collected before generic path nodes (they share `kind=node`), which fixes the previous issue where they were silently treated as ordinary path nodes. One node pins the camera; multiple nodes create a route.

## Camera trigger
A `trigger_camera` now activates when Pip enters it. Set `zoom`, `angle`, and `transition` (seconds). Camera zoom and angle ease toward the target instead of snapping.

## Physics box
`trigger_physics_box` converts tiles in its region into a rigid cluster, preserving each tile's image offset. The cluster has a shared collision body and samples liquid volumes at its centre and corners. Adjust `physics_gravity`, `physics_buoyancy`, `physics_water_drag`, `physics_bounce`, `physics_min_impact`, `physics_kill_player`, `physics_kill_npcs`, and `physics_lava_destroy` in its placed properties. The cluster uses a bounding-box collider, so irregular shapes may have empty collision space between separated tiles.

## Whomp
The Whomp damages Pip while its configured `falling` or `ground` damage box overlaps the player, with a TXT-configurable cooldown. It remains a one-way platform. `flop_attacks` controls accepted powerful attacks.

## Weather
Weather particles now render using existing tile artwork instead of procedural circles or lines. Set `tile` on the weather profile to select an existing tile ID; if blank, the first registered tile is used. No new sprites or sounds are included.

## Red snail / shell
Red snails use the red edge-turning walking behaviour. Kicked shells now continue moving and collide with walls rather than stopping because the AI branch skipped physics. Shell artwork is bottom-aligned to the NPC's feet; `shell_y_offset` can adjust its placement.

## Player shell states
`assets/player/mario.txt` includes `state_shell_moving` and `state_shell_sliding` animation sections. Add or change frame sequences there to use existing player sprite frames.

## Post-processing definitions
`assets/postprocessing/default.txt` is an editable profile reference for post-processing settings. Shader algorithms are still implemented in `src/game.lua`; the TXT file is a configuration foundation rather than a complete shader-authoring language.

## Remaining limitations
Physics clusters currently use one rectangular bounding-box collider; exact per-tile rigid-body contact would require a more extensive compound-collision solver. The editor still uses its existing UI drawing code and has not been fully reskinned to a sprite-sheet UI theme. New Koopaling and Boom Boom boss implementations, new boss animations, redesigned giant/kite power-up artwork, detailed ice-enemy float/freeze behaviour, and the reserve-item animation still need a separate implementation and testing pass. Existing game art and audio are reused; no new assets are generated.

## Post-processing profiles
`assets/postprocessing/default.txt` provides editable defaults for the post-processing trigger. Set `profile=default` on `trigger_post`, and select the effect and strength on the trigger. The current Lua shader exposes only its supported effect modes; the TXT values are not arbitrary shader code.

## Frozen enemies
Frozen enemies now shake during the final `freeze_shake_time` seconds, can float at the top of water volumes, and can be broken with a ground pound. `freeze_shake`, `freeze_shake_time`, and `freeze_float_speed` are per-NPC properties; add them to the affected NPC's `props=` list if you want to edit them in the object inspector.
