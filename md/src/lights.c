// v2 look: the player's shadow (lights.gd _shadow): on the nearest floor at or below his
// feet (within 90 pixels), three rows (60%, 100%, 70% of its width), smaller the higher
// he is. Drawn with the Mega Drive's shadow/highlight mode (display.c turns it on in the
// v2 look): a sprite pixel in palette line 3 colour 15 darkens what is under it to half,
// so the floor shows through (Godot: 38% black).
#include "lights.h"
#include "display.h"
#include "level.h"
#include "player.h"

#define SHADOW_TILES 1762              // 8 widths x 3 tiles (24x8 sprites)
#define WIDTHS 8                       // 4, 6, ... 18 pixels

void lights_load(void)
{
    u32 t[WIDTHS * 3 * 8];
    memset(t, 0, sizeof(t));
    for (u16 s = 0; s < WIDTHS; s++)
    {
        u16 w = 4 + s * 2;
        static const u8 ROW[3] = {6, 10, 7};      // tenths of the width
        for (u16 r = 0; r < 3; r++)
        {
            u16 rw = (w * ROW[r] + 5) / 10;
            for (u16 x = 12 - rw / 2; x < 12 - rw / 2 + rw; x++)
                t[(s * 3 + x / 8) * 8 + r] |= 15UL << (28 - 4 * (x & 7));
        }
    }
    VDP_loadTileData(t, SHADOW_TILES, WIDTHS * 3, DMA);
}

u16 lights_draw(u16 n, u16 max)
{
    Player *p = &player;
    if (!p->visible || p->riding || n >= max)
        return n;
    s16 cx = p->x - 280 + 12, feet = p->y - 51 + 42;
    s16 best = -1;
    WallList *list = &walls[WALL_FLOOR];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *f = &list->e[i];
        s16 fy = f->b - 51, x0 = f->a * 2 - 24, x1 = f->c * 2 - 24;
        if (fy >= feet - 3 && fy - feet < 90 && cx >= x0 && cx < x1 && (best < 0 || fy < best))
            best = fy;
    }
    if (best < 0)
        return n;
    s16 up = best - feet;
    if (up < 0) up = 0;
    if (up > 72) up = 72;                          // k = 1 - up / 90, at least 0.2
    s16 w = 18 - (18 * up) / 90;                   // its width
    s16 s = (w - 4 + 1) / 2;
    if (s < 0) s = 0;
    if (s >= WIDTHS) s = WIDTHS - 1;
    VDP_setSpriteFull(n, cx - 12, best - 1 + TOP_BORDER, SPRITE_SIZE(3, 1),
                      TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, SHADOW_TILES + s * 3), n + 1);
    return n + 1;
}
