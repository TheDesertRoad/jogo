EDITOR WINDOW CUSTOMIZATION

window_style.txt controls the shared palette-window skin.

[colors] accepts RGB values from 0 to 1:
window, title, panel, button, button_active, text, border

[sprites] accepts paths to existing game images:
window, title, panel, button, button_active

No images are created by this system. Leave a path blank to use its color.
Sprite images are stretched to the target region. Pick small/simple existing images
for buttons and title bars; large artwork can be used for the window background.

assets/editor/palettes.txt stores the tab and section layout plus window geometry.
Window dimensions/positions are saved when you move or resize a palette.

Palette controls:
- Drag title bar: move window
- Drag bottom-right corner: resize window
- Rename Tab: rename selected tab
- Rename Group: rename selected section
- Double-click tab/section header: quick rename
- Search: searches all registered definitions, not just visible palette items
- Right-click sprite: remove it from this palette section only
- Drag sprites/sections/tabs: organize the palette
