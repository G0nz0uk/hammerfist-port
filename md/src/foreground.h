// v2 look: Godot's foreground.gd: parts of the scenery (the pillars) in front of the
// sprites, so the player passes behind them. Data: tools/md/export_foreground.py.
#ifndef FOREGROUND_H
#define FOREGROUND_H
#include <genesis.h>

typedef struct { u16 tile; u8 cx0, cy0, cx1, cy1; } Foreground;   // cells within the map tile

extern const Foreground l1_foreground[];
extern const u16 l1_foreground_count;

#endif
