// A quick sine for the effects: angle 0-1023 a turn, result x64 (as SGDK's fix16).
// (SGDK's sinFix16 goes through degrees, normalising and branches: far too slow to run
// per sprite per frame on the 68000.)
#ifndef TRIG_H
#define TRIG_H
#include <genesis.h>

extern const s8 sin256[256];
static inline s16 isin(u16 a) { return sin256[(a >> 2) & 255]; }
static inline s16 icos(u16 a) { return sin256[((a >> 2) + 64) & 255]; }

#endif
