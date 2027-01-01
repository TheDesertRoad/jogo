INTEGRATED WORLD MAP + GAMEPLAY UPDATE
======================================

This ZIP contains the original jogo project with the world-map/runtime and
TXT-editable world editor update integrated.

START
-----
Extract the complete ZIP into a folder and launch the project with LÖVE as
usual. Back up your previous game folder before replacing it.

WORLD MAP
---------
The default world is selected by world=overworld in
assets/gameplay/default.txt. World data is stored in assets/worlds/*.txt.
Press F2 to open the World Editor. The level editor also has a Worlds toolbar
entry. The editor can create and edit map tiles, nodes, paths, entities and
NPC path points; save changes as TXT.

The sample map is assets/worlds/overworld.txt. World NPC definitions are in
assets/npcs/world_*.txt. See the original patch documentation in
assets/worlds/overworld.txt and the world module comments for format details.

GAMEPLAY UPDATE
---------------
The integration adds configurable charged directional throws, shell movement,
reusable vegetables, freeze tuning, smoother chase behavior, and separate
ground/air acceleration where the existing source anchors supported it.
All tuning is editable in the gameplay/NPC TXT definitions.

COMPATIBILITY NOTE
------------------
The supplied source version differs slightly from the patch's expected
baseline: the variable-jump gravity anchor was already implemented in a
different form and was therefore left unchanged. The rest of the available
patch anchors were applied. This is a Lua/LÖVE adaptation inspired by SMBX
Legacy Source, not a line-for-line VB6 port.

Before distributing the game, test it with your installed LÖVE version and
keep a backup of your original project.
