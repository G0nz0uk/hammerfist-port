// v2 look: dents and cracks on the walls, wires hanging from what broke (Godot's
// debris.gd). Display only.
#ifndef MARKS_H
#define MARKS_H
#include <genesis.h>

void marks_screen(u16 screen, const u16 *palette);  // a screen drawn (v2; 0xFFFF: C64 look)
void marks_wall(s16 x, s16 y, bool butt);            // a blow on a wall / a headbutt (game coordinates)
void marks_wire(s16 x, s16 y, s16 most);             // a wire left hanging from (x, y) (screen)
u16 marks_draw(u16 n, u16 max);

#endif
