// v2 look: Godot's arcs.gd on the Mega Drive: electric bolts where the C64 flashes its
// zigzag tiles, energy pulsing down pipes, and the engines a player can wreck.
// Data: tools/md/capture_wrecks.py (md/src/gen/lN_arcs.c). Display only.
#ifndef ARCS_H
#define ARCS_H
#include <genesis.h>

typedef struct { u8 x, y; } ArcPoint;
typedef struct { u16 first, count; } ArcBolt;                 // points along it, from one end
typedef struct { u16 tile, first, count; } ArcTile;           // a C64 arc frame's bolts
// a screen's bolts drawn ahead (in its colours): per bolt, `shapes` 16x16 sprites of 4 tiles
typedef struct { u16 screen; u16 line; const u32 *tiles; } ArcShapes;
typedef struct
{
    const ArcPoint *points;
    const ArcBolt *bolts;
    const ArcTile *tiles;
    u16 tile_count;
    const ArcShapes *sets;
    u16 set_count;
    u16 shapes;
} ArcData;
typedef struct { u16 screen; s16 x, top, bottom; } ArcPipe;     // screen pixels
typedef struct
{
    u16 screen;
    s16 box[4];                     // x0, y0, x1, y1 (screen pixels)
    s16 underside;                  // the line a shot going up meets it at
    u8 hits;                        // blows to wreck it
    u8 reach;                       // blows this far below it count too
    s16 pipe_break;                 // the pipe snaps at this line (-1 none)
    const ArcPoint *lamps;
    u16 lamp_count;
    const u32 *tiles;               // how it looks wrecked (captured from Godot)
    u16 tile_count;
    const u16 *cells;               // pairs: cell, map entry (line << 13 | tile from 0)
    u16 cell_count;
} Engine;

extern const ArcData l1_arcs;
extern const ArcPipe l1_pipes[];
extern const u16 l1_pipe_count;
extern const Engine l1_engines[];
extern const u16 l1_engine_count;

void arcs_init(void);
void arcs_load(void);                       // tiles into VRAM (once)
void arcs_screen(u16 screen, const u16 *palette);   // a screen drawn (v2 look): its palette
void arcs_tick(void);
u16 arcs_draw(u16 n, u16 max);              // sprites from n on; the next free
void arcs_struck(s16 x0, s16 y0, s16 x1, s16 y1);   // a blow's box (game coordinates)
void arcs_shot(s16 x0, s16 y0, s16 x1, s16 y1, bool up);   // the shot's box, each step
bool arcs_hides(s16 x, s16 y);              // is screen point (x, y) inside this screen's engine?
bool arcs_wrecked(u16 screen);
const Engine *arcs_engine(u16 screen);

#endif
