// What is on screen: the scenery (both looks), the player and the glows.
#ifndef DISPLAY_H
#define DISPLAY_H
#include <genesis.h>
#include "arcs.h"

#define TOP_BORDER 12       // the C64's 320x200 sits 12 lines down the Mega Drive's 224

extern u16 look;            // 0 = C64, 1 = v2

void display_init(void);
void display_draw_screen(void);     // the whole screen anew (screen change, look change)
void display_update(void);          // changed cells, sprites: once a frame
void display_send_rows(void);       // right after the blank's transfers: the changed map rows
void display_check_plane(void);     // test: counts plane entries in VRAM unlike RAM's copy
void display_status_base(void);     // the status bar as the captured pictures show it
void display_player_show(void);     // a pose shown (v2: glide, in-betweens)
void display_effect(u8 kind, s16 ex, s16 ey);
extern bool display_hide_actors;    // (the game's end: no enemies drawn)
extern bool display_end;            // the level's end screen: the play area cleared, no sprites
void display_end_begin(void);
void display_end_blank(u16 cell);                // an end screen cell black
#include "title_data.h"
void display_title_page(const TitlePage *pg);    // (after display_end_begin) the title page's tiles
void display_title_cell(u16 cell, u16 e);        // a cell of it as the page's map has it
void display_end_char(u16 cell, u8 code, u8 colour);   // a closing line's character (screen cell)   // something struck or broken (v2: a blast)

u8 display_v2_pixel(s16 x, s16 y, u8 *line);   // v2: a pixel as shown (0: none)
u16 display_alloc_tiles(u16 n);
void display_tiles(const u32 *src, u16 index, u16 n, TransferMethod tm);   // tiles to VRAM (a queued one that doesn't fit: now)
u32 *display_scratch(void);
void display_read_tile(u16 index, u32 *rows);         // a tile's pixels read back from VRAM                         // 40 tiles' scratch room (free between calls)
void display_entry_rows(u16 e, u32 *rows);         // v2: a picture cell's pixel rows
u8 display_entry_pixel(u16 e, u16 x, u16 y, u8 *line);
u16 display_picture_entry(u16 cell);                 // v2: VRAM of this screen's own (0: none left)
void display_set_picture_entry(u16 cell, u16 e);
void display_fx_tick(void);                    // v2: the effects' step (while waiting for the blank)
void display_wreck(const Engine *e);            // v2: a wrecked engine's tiles in place
#endif
