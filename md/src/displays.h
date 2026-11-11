// v2 look: Godot's displays.gd (the scenery's computer screens alive), played back from
// captured frames (tools/md/capture_displays.py -> md/src/gen/lN_displays.c).
#ifndef DISPLAYS_H
#define DISPLAYS_H
#include <genesis.h>

typedef struct
{
    u16 screen;
    u16 cell_count;
    const u16 *cells;           // pairs: cell, palette line
    const u32 *frames;          // per sample, the cells' tiles side by side
} Displays;

extern const Displays l1_displays[];
extern const u16 l1_display_count, l1_display_samples, l1_display_step;

void displays_screen(u16 screen);   // a screen drawn (v2): its displays' cells (0xFFFF: none)
void displays_tick(void);

#endif
