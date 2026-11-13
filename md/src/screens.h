// A screen's pictures in both looks (made by tools/md/make_screens.py and
// tools/md/capture_v2_tiles.py).
#ifndef SCREENS_H
#define SCREENS_H
#include <genesis.h>

// v2: the v2 drawing of one map tile in one place (an animation's frame): 16 map entries,
// palette line << 13 | flips << 11 | tile number from the picture's first tile (the
// picture's own tiles, then the variants'; tools/md/pack_v2tiles.py).
typedef struct
{
    u8 ti;                  // place: row * 10 + column
    u16 tile;               // the map tile
    u16 e[16];
} V2Variant;

typedef struct
{
    const u16 *base;        // the map tiles the picture shows (50)
    const u32 *tiles;       // the variants' 8x8 tiles
    u16 tile_count;
    const V2Variant *variants;
    u16 variant_count;
} V2Tiles;

typedef struct
{
    const Image *c64;
    const Image *v2;        // with the lamps' glows drawn in (owner, 2026-11-11: option C)
    const V2Tiles *v2tiles;
} ScreenLooks;

extern const ScreenLooks level1_screens[];

#endif
