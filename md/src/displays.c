// v2 look: the scenery's computer screens alive (Godot's displays.gd), played back: the
// cells under a screen's displays get tiles of their own in VRAM, side by side, and every
// 2nd frame the next captured sample is copied in with one DMA (a loop of 48).
// A smashed display's map tile changes: the cell then shows that tile, not these.
#include "displays.h"
#include "levels.h"
#include "display.h"

#define list (lv->displays)                 // (the current level's: levels.h)
#define count (lv->display_count)
static const Displays *now;            // this screen's (NULL: none)
static u16 base, sample, wait;

void displays_screen(u16 screen)
{
    now = NULL;
    for (u16 i = 0; i < *count; i++)
        if (list[i].screen == screen)
            now = &list[i];
    if (!now)
        return;
    base = display_alloc_tiles(now->cell_count);
    if (!base)
    {
        now = NULL;
        return;
    }
    for (u16 i = 0; i < now->cell_count; i++)
        display_set_picture_entry(now->cells[i * 2], TILE_ATTR_FULL(now->cells[i * 2 + 1], TRUE, FALSE, FALSE, base + i));
    sample = 0;
    wait = 0;
    display_tiles(now->frames, base, now->cell_count, DMA_QUEUE);
}

// a sample's first half of the cells one frame, the rest the next (each frame's DMA half
// as big: a whole sample at once ran past the vertical blank)
volatile u8 test_no_displays;           // test: no playback (speed.py --poke=test_no_displays,1)

void displays_tick(void)
{
    if (!now || test_no_displays)
        return;
    u16 half = now->cell_count / 2;
    const u32 *f = now->frames + (u32)sample * now->cell_count * 8;
    if (wait == 0)
        display_tiles(f, base, half, DMA_QUEUE);
    else if (wait == 1)
        display_tiles(f + half * 8, base + half, now->cell_count - half, DMA_QUEUE);
    if (++wait >= *lv->display_step)
    {
        wait = 0;
        if (++sample >= *lv->display_samples)
            sample = 0;
    }
}
