// v2 look: the scenery's computer screens alive (Godot's displays.gd), played back: the
// cells under a screen's displays get tiles of their own in VRAM, side by side, and every
// 2nd frame the next captured sample is copied in with one DMA (a loop of 48).
// A smashed display's map tile changes: the cell then shows that tile, not these.
#include "displays.h"
#include "display.h"

static const Displays *list = l1_displays;
static const u16 *count = &l1_display_count;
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
    VDP_loadTileData(now->frames, base, now->cell_count, DMA_QUEUE);
}

void displays_tick(void)
{
    if (!now || ++wait < l1_display_step)
        return;
    wait = 0;
    if (++sample >= l1_display_samples)
        sample = 0;
    VDP_loadTileData(now->frames + (u32)sample * now->cell_count * 8, base, now->cell_count, DMA_QUEUE);
}
