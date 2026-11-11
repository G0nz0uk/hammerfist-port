// v2 look: Godot's lights.gd, the part not drawn into the picture (the lamps' glows and
// pools are, owner's choice C): a soft shadow on the floor below the player.
#ifndef LIGHTS_H
#define LIGHTS_H
#include <genesis.h>

void lights_load(void);             // tiles into VRAM (once)
u16 lights_draw(u16 n, u16 max);    // sprites from n on (after the player's: under him)

#endif
