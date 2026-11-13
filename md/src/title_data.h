// The title's pages (tools/md/make_title.py -> gen/title.c).
#ifndef TITLE_DATA_H
#define TITLE_DATA_H
#include <genesis.h>

typedef struct
{
    const u32 *tiles;           // 8x8, pixels: C64 colour numbers (0 black)
    u16 tile_count;
    const u16 *map;             // rows 5-24: tile | flips << 11, 0xFFFF black
    const u8 (*rows)[3];        // the text rows typed: row, first column, last
    u16 row_count;
} TitlePage;

extern const TitlePage title_pages[2];

#endif
