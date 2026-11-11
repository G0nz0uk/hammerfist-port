// v2 look: fish and bubbles in the sea outside the windows (Godot's water.gd _draw_life),
// as sprites. A fish or bubble shows only where every cell under it is water (sprites
// can't be cut to the window frames pixel by pixel): it slips out of sight at the frames.
#include "water.h"
#include "trig.h"
#include "display.h"

static const Water *now;
static u16 base, clock;
static u32 run[8];                          // each fish's way across, 1/256 pixels
static u8 water_cell[20][40];               // 1: every pixel of this cell is water
static u16 rise[16][3];                     // each bubble's height, 1/256 pixels
static u16 wob_fish, wob_bubble;            // the wobbles' angles, 1/256 of 1/1024 turn
// (running counters: per-frame divisions and 32-bit modulos cost the 68000 most of a frame)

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
    for (u16 cy = 0; cy < 20; cy++)
        for (u16 cx = 0; cx < 40; cx++)
            water_cell[cy][cx] = ((cx < 32 ? now->cells[cy][0] >> cx : now->cells[cy][1] >> (cx - 32)) & 1);
    for (u16 i = 0; i < now->fish_count && i < 8; i++)
        run[i] = (u32)now->fish[i].start << 8;
    for (u16 i = 0; i < now->bubble_count && i < 16; i++)
    {
        const WaterBubble *b = &now->bubbles[i];
        u16 r = b->bottom - b->top;
        for (u16 k = 0; k < 3; k++)
            rise[i][k] = ((k * r / 3 + b->phase / 8) % (r ? r : 1)) << 8;
    }
}

// every cell under (x, y)-(x + w, y + h) is water
static bool wet(s16 x, s16 y, s16 w, s16 h)
{
    if (x < 0 || x + w > 320 || y < 40 || y + h > 200)
        return FALSE;
    for (s16 cy = (y - 40) >> 3; cy <= (y + h - 1 - 40) >> 3; cy++)
        for (s16 cx = x >> 3; cx <= (x + w - 1) >> 3; cx++)
            if (!water_cell[cy][cx])
                return FALSE;
    return TRUE;
}

volatile u8 test_no_water;              // test: no fish or bubbles

u16 water_draw(u16 n, u16 max)
{
    if (test_no_water)
        return n;

    clock++;
    if (!now)
        return n;
    wob_fish += 668;                        // t * 0.8 radians: 2.608 units a frame
    wob_bubble += 2504;                     // t * 3: 9.78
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
            s16 y = f->y + ((isin(((wob_fish >> 8) + f->phase + k * 163) & 1023) * 5) >> 7) + (k & 1) * 4 - k;
            if (!wet(x, y, w, HEIGHT[f->kind]))
                continue;
            u16 sw = TILES[f->kind] * 8;
            VDP_setSpriteFull(n, f->speed < 0 ? x - (sw - w) : x, y + TOP_BORDER, SPRITE_SIZE(TILES[f->kind], 1),
                              TILE_ATTR_FULL(now->line, TRUE, FALSE, f->speed < 0, base + f->colour * 6 + AT[f->kind]), n + 1);
            n++;
        }
    }
    for (u16 i = 0; i < now->bubble_count && i < 16; i++)
    {
        const WaterBubble *b = &now->bubbles[i];
        u16 r = (b->bottom - b->top) << 8;
        if (!r)
            continue;
        for (u16 k = 0; k < 3 && n < max; k++)
        {
            rise[i][k] += b->speed;
            if (rise[i][k] >= r)
                rise[i][k] -= r;
            u16 h = rise[i][k] >> 8;
            s16 x = b->x + ((isin(((wob_bubble >> 8) + b->phase + k * 163) & 1023) * 3) >> 7);
            s16 y = b->bottom - h;
            if (!wet(x - 1, y - 1, 3, 3))
                continue;
            bool ring = k == (b->phase >> 8 & 1) + (b->phase >> 9 & 1);  // (one of the three: a ring)
            VDP_setSpriteFull(n, x - 1, y - 1 + TOP_BORDER, SPRITE_SIZE(1, 1),
                              TILE_ATTR_FULL(now->bubble_line, TRUE, FALSE, FALSE, base + 24 + ring), n + 1);
            n++;
        }
    }
    return n;
}
