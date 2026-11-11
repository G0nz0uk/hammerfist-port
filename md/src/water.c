// v2 look: fish and bubbles in the sea outside the windows (Godot's water.gd _draw_life),
// as sprites. A fish or bubble shows only where every cell under it is water (sprites
// can't be cut to the window frames pixel by pixel): it slips out of sight at the frames.
#include "water.h"
#include "display.h"

static const Water *now;
static u16 base, clock;
static u32 run[8];                          // each fish's way across, 1/256 pixels

static const u8 WIDTH[3] = {7, 10, 22}, HEIGHT[3] = {3, 5, 5}, TILES[3] = {1, 2, 3}, AT[3] = {0, 1, 3};

void water_screen(u16 screen)
{
    now = NULL;
    for (u16 i = 0; i < l1_water_count; i++)
        if (l1_water[i].screen == screen)
            now = &l1_water[i];
    if (!now)
        return;
    base = display_alloc_tiles(now->tile_count);
    if (!base)
    {
        now = NULL;
        return;
    }
    VDP_loadTileData(now->tiles, base, now->tile_count, DMA);
    for (u16 i = 0; i < now->fish_count && i < 8; i++)
        run[i] = (u32)now->fish[i].start << 8;
}

// every cell under (x, y)-(x + w, y + h) is water
static bool wet(s16 x, s16 y, s16 w, s16 h)
{
    if (x < 0 || x + w > 320 || y < 40 || y + h > 200)
        return FALSE;
    for (s16 cy = (y - 40) >> 3; cy <= (y + h - 1 - 40) >> 3; cy++)
        for (s16 cx = x >> 3; cx <= (x + w - 1) >> 3; cx++)
            if (!((cx < 32 ? now->cells[cy][0] >> cx : now->cells[cy][1] >> (cx - 32)) & 1))
                return FALSE;
    return TRUE;
}

u16 water_draw(u16 n, u16 max)
{
    clock++;
    if (!now)
        return n;
    for (u16 i = 0; i < now->fish_count && i < 8; i++)
    {
        const WaterFish *f = &now->fish[i];
        u16 w = WIDTH[f->kind], span = 320 + w * 2 + 40;
        run[i] += f->speed < 0 ? -f->speed : f->speed;
        if ((run[i] >> 8) >= span)
            run[i] -= (u32)span << 8;
        for (u16 k = 0; k < f->school && n < max; k++)
        {
            s16 x = (run[i] >> 8) + k * 9;
            if (x >= span)
                x -= span;
            x -= w + 20;
            if (f->speed < 0)
                x = 320 - x - w;
            s16 y = f->y + ((sinFix16((clock * 2608 / 1000 + f->phase + k * 163) & 1023) * 5) >> 7) + (k & 1) * 4 - k;
            if (!wet(x, y, w, HEIGHT[f->kind]))
                continue;
            u16 sw = TILES[f->kind] * 8;
            VDP_setSpriteFull(n, f->speed < 0 ? x - (sw - w) : x, y + TOP_BORDER, SPRITE_SIZE(TILES[f->kind], 1),
                              TILE_ATTR_FULL(now->line, TRUE, FALSE, f->speed < 0, base + f->colour * 6 + AT[f->kind]), n + 1);
            n++;
        }
    }
    for (u16 i = 0; i < now->bubble_count; i++)
    {
        const WaterBubble *b = &now->bubbles[i];
        u16 rise = b->bottom - b->top;
        if (!rise)
            continue;
        for (u16 k = 0; k < 3 && n < max; k++)
        {
            u16 h = (u16)(((u32)clock * b->speed >> 8) + k * rise / 3 + b->phase / 8) % rise;
            s16 x = b->x + ((sinFix16((clock * 978 / 100 + b->phase + k * 163) & 1023) * 3) >> 7);
            s16 y = b->bottom - h;
            if (!wet(x - 1, y - 1, 3, 3))
                continue;
            bool ring = (k + b->phase * 3 / 1024) % 3 == 0;
            VDP_setSpriteFull(n, x - 1, y - 1 + TOP_BORDER, SPRITE_SIZE(1, 1),
                              TILE_ATTR_FULL(now->bubble_line, TRUE, FALSE, FALSE, base + 24 + ring), n + 1);
            n++;
        }
    }
    return n;
}
