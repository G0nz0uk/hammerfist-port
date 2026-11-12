// The level's end screen and GAME OVER (ending.c).
#ifndef ENDING_H
#define ENDING_H
#include <genesis.h>

extern bool ending_on;
void ending_start(bool game_over);
bool ending_tick(u8 joy);           // one frame (joy: the C64's joystick byte); TRUE once held long enough
bool ending_game_over(void);

#endif
