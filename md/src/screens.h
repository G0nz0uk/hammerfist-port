// A screen's pictures in both looks, and its v2 lamp glows (made by tools/md/make_screens.py).
#ifndef SCREENS_H
#define SCREENS_H
#include <genesis.h>
#include "glow.h"

typedef struct
{
    const Image *c64;
    const Image *v2;
    const u32 *glow_tiles;
    const u16 *glow_tile_count;
    const GlowSprite *glow_sprites;
    const u16 *glow_sprite_count;
} ScreenLooks;

extern const ScreenLooks level1_screens[];

#endif
