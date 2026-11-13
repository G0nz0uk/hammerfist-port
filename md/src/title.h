// The title and the high scores (title.c).
#ifndef TITLE_H
#define TITLE_H
#include <genesis.h>

extern bool title_on, scores_on;
void title_start(void);
bool title_tick(u16 pad, u16 last);   // TRUE: a button pressed, the game starts
void scores_start(void);              // (the title at once if the score doesn't go in)
bool scores_tick(u8 joy);             // TRUE: done, the title next

#endif
