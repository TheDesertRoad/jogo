# Explosion particle effects

All runtime explosion visuals now use the existing data-driven particle engine. The old expanding circle/ring renderer and its separate boom timer/light records have been removed. Explosion gameplay remains in `src/game.lua`: radius damage, enemy kills, breakable tile handling, sound, shake, and `explode` event outputs are unchanged.

The default particle set lives in `assets/particles/`:

- `explosion_flash.txt`: short additive center flash and temporary light.
- `explosion_sparks.txt`: 360-degree pixel spark burst.
- `explosion_smoke.txt`: expanding, fading smoke puffs.

No new image assets or tiles were created; these effects use the particle renderer's built-in circle and pixel primitives.

NPCs can override the particle set with a comma-separated `explosion_particles=` value in their definition TXT (and expose it for per-instance editing by including `explosion_particles` in `props=`). The supplied powder keg, fire keg, and bomb shell definitions demonstrate this. Unknown profile names are skipped; if no configured profile exists, the default three-profile explosion is used.

`radial=1`, `speed=`, and `speed_random=` are now supported by particle definitions for a full 360-degree burst. Existing non-radial particle definitions keep their previous motion behavior.
