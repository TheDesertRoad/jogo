# Modding with TXT files

Edit a file, then press F5 in game.

| What | Where |
|---|---|
| Default sound / particle for each game event, star music | assets/settings/events.txt |
| Global numbers (scores, timers, shakes, enemy gravity) and object ids | assets/settings/values.txt |
| Sound, particle and behaviour of one NPC | assets/npcs/<name>.txt |
| Sound file aliases | assets/sounds/config.txt, [sounds] in assets/player/mario.txt |
| Music names used by levels (meadow, cave, star) | assets/music/config.txt |
| Player physics and forms | assets/player/mario.txt |
| Rules and moves | assets/gameplay/default.txt |

## Overrides
An NPC TXT, tile section or placed object can define `sound_<event>=` and
`particle_<event>=`, using the event names in events.txt. Example:

    sound_stomp=tap
    particle_death=fire,smoke
    sound_kick=none

Priority: placed object, then NPC / tile TXT, then events.txt.
The older keys (death_fire_sound, hit_sound, impact_particle ...) still work.

Lines starting with `;` in NPC files show a default. Remove the `;` to change it.
These are left commented because the engine reads the same key in more than one
place (speed, jump, range ...), so setting it can affect more than one thing.
