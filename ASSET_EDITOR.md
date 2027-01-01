# Asset Definition Editor

Open the level editor and click **Data** in the top toolbar. The tool edits the game's existing plain-text definitions directly, so no separate database or new runtime format is introduced.

## Asset families

- **NPCs** — `assets/npcs/*.txt`. Configure `image`, frame sizes, `kind`, `category`, `ai`, `action`, animation, dimensions, damage, speed, lighting, spawn behavior, `props`, `inputs`, output hooks such as `on_killed`, `on_touched`, `on_start`, and arbitrary custom properties. Dropdowns are populated from existing project definitions where possible, including NPC categories, AI/action values, NPC references, forms/states, particles, backgrounds, materials, water profiles, sounds, music and tiles. The boolean flag checklist includes common enemy, object, trigger and light flags.
- **Player** — `assets/player/mario.txt` is Pip's master definition. It contains `[physics]`, form sections such as `[small]`, `[big]`, `[ember]`, `[ice]`, `[kite]`, and event sections such as `[state_jump]`. The loader also discovers other player `.txt` files in `assets/player`. Use **New** to add a form to the selected file, **+ State** to add an event state, and the section selector to switch between them. A dropped legacy power-up `.txt` is merged as one or more named sections into `mario.txt`.
- **Particles** — `assets/particles/*.txt`. Edit shapes, tile references, count, velocity/randomness, gravity, lifetime, size, color, alpha, sway, drag, spin, fade, additive rendering, collision and lighting.
- **Gameplay** — `assets/gameplay/*.txt`. Edit movement/rule values and named sections such as reward definitions. The `[game]` section in `default.txt` now stores lives, coins-per-life, timer rate and first level.
- **Backgrounds** — `assets/backgrounds/*.txt`. Edit the clear color and each `[layer]` image, parallax speed, vertical speed, drift, scale, tint, alpha and y offset.
- **Materials** — `assets/materials/*.txt`. Edit collision, friction, acceleration, conveyor, bounce, damage, liquid, climb and light-blocking properties.
- **Water** — `assets/water/*.txt`. `default.txt` defines the general wave shader settings and tile overrides such as `[meadow:lavatop]`. Additional files are named profiles; a tile can select one with `wave_set=profile_name`.

## Editing controls

Select an asset family at the top and a `.txt` file in the left list. Choose **ROOT** or a named section with the section selector. Click a value to edit it, or use its dropdown when options are known. The **FLAGS** checklist toggles common boolean fields between `0` and `1`; its list scrolls independently from the properties so large NPC flag sets fit smaller windows. Right-click a property row to remove it; click its key to rename it. **Add field** accepts `key=value`. Use **+ Sect** to add a section for non-player assets; in Player mode that button creates a `state_` section. **New**, **Copy**, **Rename**, **Delete** and **Save** operate on definitions. The editor keeps comments and the order of existing fields when saving.

Drop a `.txt` file into the window to load it for editing. Drop a PNG/JPG to copy it into the active asset folder and assign it to the active `image` property. For Player, a dropped non-`mario.txt` definition is merged into `mario.txt` as a form/state section. Save writes into the corresponding `assets/...` folder.

## Reloading

Click **Rld** in the level editor toolbar or press **F5**. The resource loader rescans all supported definition folders. Added files appear in palettes and dropdowns; edited definitions are reloaded; deleted files disappear from the registries. Pip power-up forms are consolidated in `mario.txt` (including `ice` and `kite`); other player definition files in the folder are also discovered. `assets/config.txt` is reserved for key bindings; game-wide defaults belong in the `[game]` section of a gameplay rules file.
