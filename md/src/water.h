// v2 look: what swims in Godot's v2 sea (water.gd): fish and bubbles as sprites, kept to
// the water's cells. Data: tools/md/export_water.py.
#ifndef WATER_H
#define WATER_H
#include <genesis.h>

typedef struct { s16 y; s16 speed; u16 phase; u8 kind, colour; u16 start; u8 school; } WaterFish;  // speed: 1/256 px a frame
typedef struct { s16 x, bottom, top; u16 phase; u16 speed; } WaterBubble;
typedef struct
{
    u16 screen, line, bubble_line;
    const u32 *tiles;               // per colour: small (1), medium (2), big (3); then dot, ring
    u16 tile_count;
    const u32 (*cells)[2];          // per play-area row: its water cells (bits 0-31, 32-39)
    const WaterFish *fish;
    u16 fish_count;
    const WaterBubble *bubbles;
    u16 bubble_count;
} Water;

extern const Water l1_water[];
extern const u16 l1_water_count;

void water_screen(u16 screen);      // a screen drawn (v2; 0xFFFF: none)
u16 water_draw(u16 n, u16 max);

#endif
