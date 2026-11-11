// What is on screen: the scenery (both looks), the player and the glows.
#ifndef DISPLAY_H
#define DISPLAY_H
#include <genesis.h>

#define TOP_BORDER 12       // the C64's 320x200 sits 12 lines down the Mega Drive's 224

extern u16 look;            // 0 = C64, 1 = v2

void display_init(void);
void display_draw_screen(void);     // the whole screen anew (screen change, look change)
void display_update(void);
void display_effect(u8 kind, s16 ex, s16 ey);   // something struck or broken (v2: a blast)          // changed cells, sprites: once a frame

#endif
