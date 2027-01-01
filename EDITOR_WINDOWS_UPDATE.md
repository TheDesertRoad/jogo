# Editor layout update

## Right sidebar removed
The editor no longer reserves or draws a right-side property bar. The canvas uses the full width. Level and section settings are available in the floating **Level** window in the top toolbar.

## Entity Report
Use the **Entity Report** button at the right side of the top toolbar. It lists placed entities from every section with:
- entity definition ID
- instance name (or — when unnamed)
- class/kind/category

Click a row to select and teleport the camera to that entity. Double-click the same row to open Object Properties. Click the × at the end of a row to remove the entity. Scroll inside the report to browse long levels.

## Level & Section Settings
The **Level** toolbar button opens a movable settings window. It exposes level name, next level, time and gameplay rules, plus section navigation, add/delete section, dimensions, music, background, autoscroll and free scrolling.

Click a setting row to edit it. Section controls are at the top of the window.

## Eraser
The Erase tool removes collision lines when clicked near them, in addition to erasing tiles. Right-clicking a line in the canvas also removes it when not using Select.

## Window behavior
Both new windows are modeless and movable by dragging their title bars. They can be closed independently, and the canvas remains editable outside their bounds. The Entity Report button is kept full-width at the top-right; other toolbar labels compact automatically on narrow windows.
