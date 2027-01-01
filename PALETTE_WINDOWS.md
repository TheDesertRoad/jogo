# Floating object and tile palettes

The level editor now has two independent, movable catalogue windows: **Tiles** and **Objects / NPCs**. Their layout is inspired by the classic grouped sprite palette in the supplied reference image.

## Opening and moving the windows

- Click **Tiles Palette** or **Objects Palette** in the editor footer, or press **Space** to toggle the currently active palette.
- Both palettes can remain open at the same time.
- Drag a palette by its title bar. Use the `×` button to close it.
- Click a sprite to choose it as the current brush. The palette stays open; click anywhere outside its window to continue painting, placing, selecting, or editing the level.
- The Object Properties panel is also modeless and movable. Drag its title bar. Clicking and scrolling outside it continues to operate on the level. Its text fields, dropdown menus, and output-target picking temporarily capture input while those specific controls are active.

## Tabs, sections, and organization

- `+Tab` creates a tab; `-Tab` removes the selected tab. Double-click a tab name to rename it.
- `+Group` creates a section inside the selected tab; `-Group` removes the selected section. The **Rename** button or a double-click on a section header renames it.
- Drag tab headers to reorder tabs.
- Drag section headers to reorder sections, or drop a section onto another tab to move it there.
- Drag a sprite onto another section to move it. Drag a sprite onto a tab to place it in that tab's first section.
- Use Search to find any currently registered tile or NPC, including definitions that are not present in any tab. Click a result to select it, click its `+` badge to add it to the selected section, or drag it onto the search panel body to add it to the selected section / onto a tab to add it to that tab's first section.
- Right-click a sprite to remove it from its current section. This only changes the palette layout. It does **not** delete the TXT definition, unregister the tile/NPC, remove placed instances, or otherwise change the game.
- The search `×` clears the current query. The small arrows at the ends of the tab row scroll through large tab collections.

## Persistence and reload

Custom tabs, sections, names, ordering, and item membership are stored in the plain-text editor layout file `assets/editor/palettes.txt` (in LÖVE's writable save directory). Runtime asset definitions remain in their normal asset folders and continue to be loaded by `src.res`.

Use the editor's **Reload** button or **F5** after adding, editing, or deleting asset TXT files. The palettes search the refreshed runtime registries, so newly discovered definitions appear in Search without needing to add them to a default tab. Definitions genuinely deleted from disk are removed from the runtime registry and pruned from the visible palette layout. Removing an item manually from a custom tab never removes it from the runtime registry or Search.
