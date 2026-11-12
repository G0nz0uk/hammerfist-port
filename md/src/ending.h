// The level's end screen and GAME OVER (ending.c).
#ifndef ENDING_H
#define ENDING_H
#include <genesis.h>

extern bool ending_on;
void ending_start(bool game_over);
bool ending_tick(void);
bool ending_game_over(void);             // one frame; TRUE once it has been held long enough

#endif
