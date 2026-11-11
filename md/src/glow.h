// v2 lamp glows as highlight sprites (made by tools/md/glow_sprites.py)
#ifndef GLOW_H
#define GLOW_H
#include <genesis.h>

typedef struct
{
    s16 x, y;        // C64 screen pixels (320x200)
    u8 w, h;         // in 8x8 cells
    u16 tile;        // first tile in the glow's tile data
} GlowSprite;

#endif
