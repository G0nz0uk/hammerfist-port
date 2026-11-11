// Hammerfist for the Mega Drive ("md"). See md/PLAN.md.
// First test: level 1 screen 0 in both looks; pad C flips between the C64 look and v2.
#include <genesis.h>
#include "resources.h"

// The C64 picture is 320x200; the Mega Drive shows 320x224: 12 lines of border top and bottom.
#define TOP_BORDER 12

static const Image *const looks[2] = { &l1s0_c64, &l1s0_v2 };
static u16 look = 1;          // 0 = C64, 1 = v2 (v2 to start, as in the Godot v2 build)

static void show_look(void)
{
    const Image *img = looks[look];
    // black first, so the tiles changing over a frame or two don't show
    PAL_setColors(0, palette_black, 64, DMA);
    SYS_doVBlankProcess();
    VDP_drawImageEx(BG_A, img, TILE_ATTR_FULL(PAL0, FALSE, FALSE, FALSE, TILE_USER_INDEX),
                    0, 0, FALSE, DMA);
    SYS_doVBlankProcess();
    PAL_setColors(0, img->palette->data, 64, DMA);
}

int main(bool hard)
{
    VDP_setScreenWidth320();
    VDP_setBackgroundColor(0);
    VDP_setVerticalScroll(BG_A, -TOP_BORDER);
    VDP_setVerticalScroll(BG_B, -TOP_BORDER);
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
