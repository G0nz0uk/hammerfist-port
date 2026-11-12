// The cartridge's bank registers (SEGA's mapper, as Super Street Fighter II's): the current
// level's data is mapped into the level window, 0x280000-0x3FFFFF (md.ld).
#ifndef CART_H
#define CART_H
#include <genesis.h>

void cart_map_level(u16 n);         // level n's three 512 KB banks into the window

#endif
