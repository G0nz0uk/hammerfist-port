// v2 look: explosions, sparks, flying pieces, smoke and fires, as Godot's v2 draws them
// (blasts.gd, debris.gd), out of hardware sprites. Display only: nothing here touches the
// game, and it uses its own random numbers (SGDK's random(), not rng.c).
#ifndef FX_H
#define FX_H
#include <genesis.h>

void fx_init(void);                 // tiles into VRAM (once)
void fx_clear(void);                // a new screen or the C64 look: all gone
void fx_screen(u16 screen);         // entering a screen: its own fires (they burn only while shown, as Godot's)
// the player's struck/broken sparkle (player.gd show_effect): kind 1 = something bursts
void fx_effect(u8 kind, s16 ex, s16 ey);
// something broke (screen pixels of the box that changed)
void fx_wreck(s16 x0, s16 y0, s16 x1, s16 y1);
// a piece of what broke: screen pixel, palette line and colour index (from the picture)
void fx_shard(s16 x, s16 y, s16 mx, s16 my, u8 line, u8 colour);
// a fire or a crackle of sparks left burning at a screen pixel
void fx_smoulder(s16 x, s16 y);
void fx_tick(void);
// the sprites, from sprite number `n` on; returns the next free number
u16 fx_draw(u16 n, u16 max);

extern const u16 fx_palette[9];     // palette line 3 slots 7-15

#endif
