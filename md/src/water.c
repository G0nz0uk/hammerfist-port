// v2 look: fish and bubbles in the sea outside the windows (Godot's water.gd _draw_life),
// as sprites. A fish or bubble shows only where every cell under it is water (sprites
// can't be cut to the window frames pixel by pixel): it slips out of sight at the frames.
#include "water.h"
#include "levels.h"
#include "trig.h"
#include "display.h"

static const Water *now;
static u16 base, clock;
static u32 run[8];                          // each fish's way across, 1/256 pixels
static u32 wet_lo[20];                      // per play-area row: its all-water cells (bits: 0-31)
static u8 wet_hi[20];                       // (and 32-39)
static u16 rise[16][3];                     // each bubble's height, 1/256 pixels
static u16 wob_fish, wob_bubble;            // the wobbles' angles, 1/256 of 1/1024 turn
// (running counters: per-frame divisions and 32-bit modulos cost the 68000 most of a frame)

// (water_draw: the sprites kept between the frames that work them out)
#define FISH_MAX 24                         // (the most on a screen: 19)
#define BUB_MAX 32                          // (30)
typedef struct { s16 x, y; u16 size, attr; } WaterSprite;
static WaterSprite fish_spr[FISH_MAX], bub_spr[BUB_MAX];
static u16 fish_n, bub_n;
static bool fresh;                          // a new screen: work out both at once

// the wobbles: (isin(a) * 5) >> 7 and (isin(a) * 3) >> 7 by isin's index (no multiply a fish)
static const s8 WOB5[256] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -3, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
static const s8 WOB3[256] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
// worked out when the screen is drawn: per fish (school member, in order), the columns where
// it is in the water at any height its wobble takes it to; per bubble, the cell rows where
// it is in the water at any of its wobble's places (a test a frame instead of a cell walk)
static u32 fish_lo[FISH_MAX];
static u8 fish_hi[FISH_MAX];
static u32 bub_rows[16];
static const u32 ROW_BIT[20] = {0x1, 0x2, 0x4, 0x8, 0x10, 0x20, 0x40, 0x80, 0x100, 0x200, 0x400, 0x800, 0x1000, 0x2000, 0x4000, 0x8000, 0x10000, 0x20000, 0x40000, 0x80000};

static const u8 WIDTH[3] = {7, 10, 22}, HEIGHT[3] = {3, 5, 5}, TILES[3] = {1, 2, 3}, TILE_AT[3] = {0, 1, 3};

static void water_masks(void);

void water_screen(u16 screen)
{
    now = NULL;
    for (u16 i = 0; i < *lv->water_count; i++)
        if (lv->water[i].screen == screen)
            now = &lv->water[i];
    if (!now)
        return;
    fresh = TRUE;
    fish_n = bub_n = 0;
    base = display_alloc_tiles(now->tile_count);
    if (!base)
    {
        now = NULL;
        return;
    }
    VDP_loadTileData(now->tiles, base, now->tile_count, DMA);
    for (u16 cy = 0; cy < 20; cy++)
    {
        wet_lo[cy] = now->cells[cy][0];
        wet_hi[cy] = now->cells[cy][1];
    }
    for (u16 i = 0; i < now->fish_count && i < 8; i++)
        run[i] = (u32)now->fish[i].start << 8;
    for (u16 i = 0; i < now->bubble_count && i < 16; i++)
    {
        const WaterBubble *b = &now->bubbles[i];
        u16 r = b->bottom - b->top;
        for (u16 k = 0; k < 3; k++)
            rise[i][k] = ((k * r / 3 + b->phase / 8) % (r ? r : 1)) << 8;
    }
    water_masks();
}

// the cells cx0..cx1 as row bits: LO_FROM[cx0] & LO_TO[cx1], HI_FROM[cx0] & HI_TO[cx1]
// (tables: a shift by a variable count costs the 68000 up to 70 cycles)
static const u32 LO_FROM[40] = {0xFFFFFFFF, 0xFFFFFFFE, 0xFFFFFFFC, 0xFFFFFFF8, 0xFFFFFFF0, 0xFFFFFFE0, 0xFFFFFFC0, 0xFFFFFF80, 0xFFFFFF00, 0xFFFFFE00, 0xFFFFFC00, 0xFFFFF800, 0xFFFFF000, 0xFFFFE000, 0xFFFFC000, 0xFFFF8000, 0xFFFF0000, 0xFFFE0000, 0xFFFC0000, 0xFFF80000, 0xFFF00000, 0xFFE00000, 0xFFC00000, 0xFF800000, 0xFF000000, 0xFE000000, 0xFC000000, 0xF8000000, 0xF0000000, 0xE0000000, 0xC0000000, 0x80000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000};
static const u32 LO_TO[40] = {0x00000001, 0x00000003, 0x00000007, 0x0000000F, 0x0000001F, 0x0000003F, 0x0000007F, 0x000000FF, 0x000001FF, 0x000003FF, 0x000007FF, 0x00000FFF, 0x00001FFF, 0x00003FFF, 0x00007FFF, 0x0000FFFF, 0x0001FFFF, 0x0003FFFF, 0x0007FFFF, 0x000FFFFF, 0x001FFFFF, 0x003FFFFF, 0x007FFFFF, 0x00FFFFFF, 0x01FFFFFF, 0x03FFFFFF, 0x07FFFFFF, 0x0FFFFFFF, 0x1FFFFFFF, 0x3FFFFFFF, 0x7FFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF};
static const u8 HI_FROM[40] = {0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE, 0xFC, 0xF8, 0xF0, 0xE0, 0xC0, 0x80};
static const u8 HI_TO[40] = {0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x03, 0x07, 0x0F, 0x1F, 0x3F, 0x7F, 0xFF};

// every cell under (x, y)-(x + w, y + h) is water (a row's cells tested together)
static bool wet(s16 x, s16 y, s16 w, s16 h)
{
    if (x < 0 || x + w > 320 || y < 40 || y + h > 200)
        return FALSE;
    u16 cx0 = x >> 3, cx1 = (x + w - 1) >> 3;
    u32 lo = LO_FROM[cx0] & LO_TO[cx1];
    u8 hi = HI_FROM[cx0] & HI_TO[cx1];
    for (u16 cy = (y - 40) >> 3; cy <= (u16)(y + h - 1 - 40) >> 3; cy++)
        if ((wet_lo[cy] & lo) != lo || (wet_hi[cy] & hi) != hi)
            return FALSE;
    return TRUE;
}

volatile u8 test_no_water;
volatile u8 test_water_rep;            // test: work the fish (1) or bubbles (2) out 10 more times a frame              // test: no fish or bubbles

// The fish and bubbles are worked out on alternate frames (fish on one, bubbles on the
// next), each moving two frames' worth, and their sprites kept in between: the 68000 spent
// a fifth of a frame on them (~1300 cycles each). They move under half a pixel a frame.

// (see fish_lo, bub_rows; the wobbles: WOB5 -3..2, WOB3 -2..1)
static void water_masks(void)
{
    u16 m = 0;
    for (u16 i = 0; i < now->fish_count && i < 8; i++)
    {
        const WaterFish *f = &now->fish[i];
        u16 h = HEIGHT[f->kind];
        for (u16 k = 0; k < f->school && m < FISH_MAX; k++, m++)
        {
            s16 y = f->y + (k & 1) * 4 - k;
            fish_lo[m] = 0;
            fish_hi[m] = 0;
            for (u16 cx = 0; cx < 40; cx++)
            {
                bool ok = TRUE;
                for (s16 dy = -3; dy <= 2 && ok; dy++)
                    ok = wet(cx * 8, y + dy, 1, h);      // (the column's cells at this height)
                if (ok)
                {
                    if (cx < 32)
                        fish_lo[m] |= 1UL << cx;
                    else
                        fish_hi[m] |= 1 << (cx - 32);
                }
            }
        }
    }
    for (u16 i = 0; i < now->bubble_count && i < 16; i++)
    {
        const WaterBubble *b = &now->bubbles[i];
        bub_rows[i] = 0;
        for (u16 cy = 0; cy < 20; cy++)
        {
            // its 3 x 3 dot at x - 1 .. x + 1, x = b->x - 2 .. b->x + 1
            s16 x0 = b->x - 3, x1 = b->x + 2;
            if (x0 >= 0 && x1 < 320 && wet(x0, 40 + cy * 8, x1 - x0 + 1, 8))
                bub_rows[i] |= 1UL << cy;
        }
    }
}

static void work_fish(void)
{
    fish_n = 0;
    u16 m = 0;
    u16 wob = wob_fish >> 8;
    for (u16 i = 0; i < now->fish_count && i < 8; i++)
    {
        const WaterFish *f = &now->fish[i];
        u16 w = WIDTH[f->kind], span = 320 + w * 2 + 40;
        u16 step = f->speed < 0 ? -f->speed : f->speed;
        for (u16 t = 0; t < 2; t++)
        {
            run[i] += step;
            if ((run[i] >> 8) >= span)
                run[i] -= (u32)span << 8;
        }
        bool left = f->speed < 0;
        u16 sw = TILES[f->kind] * 8;
        u16 size = SPRITE_SIZE(TILES[f->kind], 1) << 8;
        u16 attr = TILE_ATTR_FULL(now->line, TRUE, FALSE, left, base + f->colour * 6 + TILE_AT[f->kind]);
        s16 x = (run[i] >> 8);
        u16 ph = wob + f->phase;
        for (u16 k = 0; k < f->school && m < FISH_MAX; k++, m++, x += 9, ph += 163)
        {
            s16 fx = x >= span ? x - span : x;
            fx -= w + 20;
            if (left)
                fx = 320 - fx - w;
            if (fx < 0 || fx + w > 320)
                continue;
            u16 cx0 = fx >> 3, cx1 = (fx + w - 1) >> 3;
            u32 lo = LO_FROM[cx0] & LO_TO[cx1];
            u8 hi = HI_FROM[cx0] & HI_TO[cx1];
            if ((fish_lo[m] & lo) != lo || (fish_hi[m] & hi) != hi)
                continue;
            s16 y = f->y + WOB5[(ph >> 2) & 255] + (k & 1) * 4 - k;
            WaterSprite *o = &fish_spr[fish_n++];
            o->x = (left ? fx - (sw - w) : fx) + 0x80;
            o->y = y + TOP_BORDER + 0x80;
            o->size = size;
            o->attr = attr;
        }
    }
}

static void work_bubbles(void)
{
    bub_n = 0;
    u16 wob = wob_bubble >> 8;
    u16 attr0 = TILE_ATTR_FULL(now->bubble_line, TRUE, FALSE, FALSE, base + 24);
    for (u16 i = 0; i < now->bubble_count && i < 16; i++)
    {
        const WaterBubble *b = &now->bubbles[i];
        u16 r = (b->bottom - b->top) << 8;
        if (!r)
            continue;
        u16 sp = b->speed;
        u32 rows = bub_rows[i];
        u16 ring = (b->phase >> 8 & 1) + (b->phase >> 9 & 1);  // (one of the three: a ring)
        u16 ph = wob + b->phase;
        u16 *rs = rise[i];
        for (u16 k = 0; k < 3; k++, ph += 163)
        {
            u16 v = rs[k] + sp;
            if (v >= r)
                v -= r;
            v += sp;
            if (v >= r)
                v -= r;
            rs[k] = v;
            s16 y = b->bottom - (v >> 8);
            if (y - 1 < 40 || y + 1 >= 200)
                continue;
            u32 need = ROW_BIT[(y - 41) >> 3] | ROW_BIT[(y - 39) >> 3];
            if ((rows & need) != need || bub_n == BUB_MAX)
                continue;
            WaterSprite *o = &bub_spr[bub_n++];
            o->x = b->x + WOB3[(ph >> 2) & 255] - 1 + 0x80;
            o->y = y - 1 + TOP_BORDER + 0x80;
            o->size = SPRITE_SIZE(1, 1) << 8;
            o->attr = attr0 + (k == ring);
        }
    }
}

static u16 put(u16 n, u16 max, const WaterSprite *o, u16 count)
{
    VDPSprite *d = &vdpSpriteCache[n];
    for (u16 i = 0; i < count && n < max; i++, o++, d++)
    {
        n++;
        d->y = o->y;
        d->size_link = o->size | n;
        d->attribut = o->attr;
        d->x = o->x;
    }
    return n;
}

u16 water_draw(u16 n, u16 max)
{
    if (test_no_water)
        return n;

    clock++;
    if (!now)
        return n;
    wob_fish += 668;                        // t * 0.8 radians: 2.608 units a frame
    wob_bubble += 2504;                     // t * 3: 9.78
    if (fresh || (clock & 1))
        work_fish();
    if (fresh || !(clock & 1))
        work_bubbles();
    fresh = FALSE;
    for (u16 r = 0; r < 3 && test_water_rep; r++)
        if (test_water_rep == 1) work_fish(); else work_bubbles();
    n = put(n, max, fish_spr, fish_n);
    return put(n, max, bub_spr, bub_n);
}
