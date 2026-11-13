// The status bar's state (Godot's status_bar.gd, C64 routines): its character cells,
// updated each frame. display.c draws them.
#ifndef STATUS_H
#define STATUS_H
#include <genesis.h>

#define STATUS_CELLS 200
enum { MSG_SECURITY_BREACHED = 0x19, MSG_SECURITY_ACTIVE = 0x32, MSG_MASTER_ACTIVE = 0x4B };

extern u8 status_code[STATUS_CELLS], status_colour[STATUS_CELLS];
extern u8 status_dirty[STATUS_CELLS];
extern u16 status_list[STATUS_CELLS], status_count;   // changed cells (display.c empties it)

void status_init(void);             // after the level and the player are set up
void status_tick(void);
void status_catch_up(void);
void status_counters(void);         // the ammo and power counters now (before display_status_base)
bool status_caught_up(void);
void status_message(u8 which, u8 count);

#endif
