// The four levels' data, by level (levels.c): each level's own tables live in the level
// window (md.ld, cart.c), so these pointers are only good while that level is mapped.
#ifndef LEVELS_H
#define LEVELS_H
#include <genesis.h>
#include "level.h"
#include "screens.h"
#include "actors.h"
#include "arcs.h"
#include "displays.h"
#include "foreground.h"
#include "water.h"

typedef struct
{
    const LevelData *data;
    const u8 *mem;                          // its 64 KB memory image
    const ScreenLooks *screens;             // both looks' pictures (make_screens.py)
    const ActorObject *objects;             // the screens' objects (export_actors.py)
    const u8 *object_first;
    const u16 *entrances_table;
    const ArcData *arcs;                    // v2: arcs and engines (capture_wrecks.py)
    const ArcPipe *pipes;
    const u16 *pipe_count;
    const Engine *engines;
    const u16 *engine_count;
    const Displays *displays;               // v2: computer screens (capture_displays.py)
    const u16 *display_count, *display_samples, *display_step;
    const Foreground *foreground;           // v2: the pillars (export_foreground.py)
    const u16 *foreground_count;
    const Water *water;                     // v2: the sea (export_water.py)
    const u16 *water_count;
} LevelSet;

extern const LevelSet *lv;                  // the current level's
#define LEVEL_COUNT 4
void levels_select(u16 n);                  // level n (1-4): its banks mapped, lv set
u16 levels_mapped(void);                    // which level's data the window shows (0: none)
void levels_restart(u16 n);                 // start the game again at level n (a hard reset)
void levels_next(u16 n, u32 score);         // on to level n, the score kept (levels_carried)
u32 levels_carried(bool *carried);          // at the start: the score kept, and if there was one

#endif
