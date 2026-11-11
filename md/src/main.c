// Hammerfist for the Mega Drive ("md"). See md/PLAN.md.
// Test: level 1 screen 0 in both looks; pad C flips between the C64 look and v2.
// v2's lamp glows use shadow/highlight mode: sprites of palette line 3, colour 14
// brighten what is under them. The scenery's tiles are high priority, or that mode
// would draw them shadowed (darker).
#include <genesis.h>
#include "resources.h"
#include "glow.h"

// The C64 picture is 320x200; the Mega Drive shows 320x224: 12 lines of border top and bottom.
#define TOP_BORDER 12
// VRAM: scenery tiles from TILE_USER_INDEX (at most 40x25 = 1000), glow tiles after them
#define GLOW_TILES (TILE_USER_INDEX + 1000)

static const Image *const looks[2] = { &l1s0_c64, &l1s0_v2 };
static u16 look = 1;          // 0 = C64, 1 = v2 (v2 to start, as in the Godot v2 build)

static void show_glow(bool on)
{
    VDP_setHilightShadow(on);
    u16 n = on ? l1s0_glow_sprite_count : 0;
    for (u16 i = 0; i < n; i++)
    {
        const GlowSprite *s = &l1s0_glow_sprites[i];
        VDP_setSpriteFull(i, s->x, s->y + TOP_BORDER, SPRITE_SIZE(s->w, s->h),
                          TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, GLOW_TILES + s->tile),
                          (i + 1 < n) ? i + 1 : 0);
    }
    if (n == 0)   // one sprite off screen: the list must hold at least one
        VDP_setSpriteFull(0, -32, -32, SPRITE_SIZE(1, 1), 0, 0);
    VDP_updateSprites(n ? n : 1, DMA);
}

static void show_look(void)
{
    const Image *img = looks[look];
    // black first, so the tiles changing over a frame or two don't show
    PAL_setColors(0, palette_black, 64, DMA);
    SYS_doVBlankProcess();
    VDP_drawImageEx(BG_A, img, TILE_ATTR_FULL(PAL0, TRUE, FALSE, FALSE, TILE_USER_INDEX),
                    0, 0, FALSE, DMA);
    show_glow(look == 1);
    SYS_doVBlankProcess();
    PAL_setColors(0, img->palette->data, 64, DMA);
}

int main(bool hard)
{
    VDP_setScreenWidth320();
    VDP_setBackgroundColor(0);
    VDP_setVerticalScroll(BG_A, -TOP_BORDER);
    VDP_setVerticalScroll(BG_B, -TOP_BORDER);
    VDP_loadTileData(l1s0_glow_tiles, GLOW_TILES, l1s0_glow_tile_count, DMA);
    show_look();

    u16 last = 0;
    while (TRUE)
    {
        u16 pad = JOY_readJoypad(JOY_1);
        if ((pad & BUTTON_C) && !(last & BUTTON_C))
        {
            look ^= 1;
            show_look();
        }
        last = pad;
        SYS_doVBlankProcess();
    }
    return 0;
}
