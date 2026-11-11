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

extern const u16 l1s0_glow_tile_count;
extern const u32 l1s0_glow_tiles[];
extern const u16 l1s0_glow_sprite_count;
extern const GlowSprite l1s0_glow_sprites[];

#endif
