# Tileset Creator

Open the level editor and choose **Tileset** from the top toolbar.

## Create a tileset

1. Drop a PNG/JPG spritesheet into the game window, or use **Import image...** and enter its path.
2. Set the tile size. The image is sliced into a regular grid.
3. Click tiles in the atlas to select them. Hold **Shift** while clicking to add/remove tiles from the selection.
4. Choose a **Material type** from the dropdown. The tool reads the project's `assets/materials/*.txt` definitions, so new material files appear in this list after resources are reloaded.
5. Toggle the gameplay flags for one or multiple selected tiles.
6. Click **SAVE TILESET** or press **Ctrl+S**.

## Edit an existing tileset

Drop an existing `assets/tilesets/<name>.txt` file into the tool. Its tile sections, material types, flags, custom properties, animation settings, and per-tile image references are loaded for editing. If the file came from the project's `assets/tilesets` folder, saving writes it back to that same file. Changing the tileset name makes the next save create a separate file instead.

For a text file outside the project, associated images should be in the same folder as the `.txt` file. The tool copies the referenced images into `assets/tilesets` when saving a new project tileset.

## Flags and properties

The built-in flag checklist includes:

- `breakable`, `container`, `coin`, `goal`, `lock`
- `hidden`, `solid`, `semisolid`, `liquid`, `climb`, `block_light`

Flags inherit their value from the selected material when the tile does not explicitly override them. Clicking a flag writes an explicit `1` or `0` for the selected tile(s).

Material defaults such as `friction`, `accel`, `damage`, `conveyor`, `bounce`, or lighting values are shown in **Material defaults**. Click a default to add a per-tile override. Existing extra properties are editable; blanking a property value removes that override. **+ Add custom property** adds a new key/value pair.

Unknown properties in imported files are preserved when saving, even when they are not shown as built-in flags.

## Useful controls

- **Tile dropdown:** select any tile definition, including entries that use their own image instead of the main atlas.
- **Up/Down:** move between tile definitions.
- **Left/Right:** cycle through available material types.
- **Ctrl+A:** select all tiles.
- **Ctrl+C / Ctrl+V:** copy a tile's behavior properties and apply them to the selection. Atlas coordinates are not copied.
- **Ctrl+S:** save and reload game resources.
- **Ctrl+mouse wheel:** zoom the atlas.
- **Mouse wheel over the property panel:** scroll properties.
- **Shift+mouse wheel over the atlas:** pan horizontally; regular wheel pans vertically.
