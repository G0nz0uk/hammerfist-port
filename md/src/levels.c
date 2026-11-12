// The levels' tables (levels.h). Kept in the fixed part of the ROM.
#include "levels.h"
#include "cart.h"

extern const LevelData level1_data;
extern const u8 l1_mem[];
extern const ScreenLooks level1_screens[];
extern const ActorObject l1_objects[];
extern const u8 l1_object_first[];
extern const u16 l1_entrances_table;
extern const ArcData l1_arcs;
extern const ArcPipe l1_pipes[];
extern const u16 l1_pipe_count;
extern const Engine l1_engines[];
extern const u16 l1_engine_count;
extern const Displays l1_displays[];
extern const u16 l1_display_count, l1_display_samples, l1_display_step;
extern const Foreground l1_foreground[];
extern const u16 l1_foreground_count;
extern const Water l1_water[];
extern const u16 l1_water_count;

extern const LevelData level2_data;
extern const u8 l2_mem[];
extern const ScreenLooks level2_screens[];
extern const ActorObject l2_objects[];
extern const u8 l2_object_first[];
extern const u16 l2_entrances_table;
extern const ArcData l2_arcs;
extern const ArcPipe l2_pipes[];
extern const u16 l2_pipe_count;
extern const Engine l2_engines[];
extern const u16 l2_engine_count;
extern const Displays l2_displays[];
extern const u16 l2_display_count, l2_display_samples, l2_display_step;
extern const Foreground l2_foreground[];
extern const u16 l2_foreground_count;
extern const Water l2_water[];
extern const u16 l2_water_count;

extern const LevelData level3_data;
extern const u8 l3_mem[];
extern const ScreenLooks level3_screens[];
extern const ActorObject l3_objects[];
extern const u8 l3_object_first[];
extern const u16 l3_entrances_table;
extern const ArcData l3_arcs;
extern const ArcPipe l3_pipes[];
extern const u16 l3_pipe_count;
extern const Engine l3_engines[];
extern const u16 l3_engine_count;
extern const Displays l3_displays[];
extern const u16 l3_display_count, l3_display_samples, l3_display_step;
extern const Foreground l3_foreground[];
extern const u16 l3_foreground_count;
extern const Water l3_water[];
extern const u16 l3_water_count;

extern const LevelData level4_data;
extern const u8 l4_mem[];
extern const ScreenLooks level4_screens[];
extern const ActorObject l4_objects[];
extern const u8 l4_object_first[];
extern const u16 l4_entrances_table;
extern const ArcData l4_arcs;
extern const ArcPipe l4_pipes[];
extern const u16 l4_pipe_count;
extern const Engine l4_engines[];
extern const u16 l4_engine_count;
extern const Displays l4_displays[];
extern const u16 l4_display_count, l4_display_samples, l4_display_step;
extern const Foreground l4_foreground[];
extern const u16 l4_foreground_count;
extern const Water l4_water[];
extern const u16 l4_water_count;

static const LevelSet sets[LEVEL_COUNT] = {
    {&level1_data, l1_mem, level1_screens, l1_objects, l1_object_first, &l1_entrances_table,
     &l1_arcs, l1_pipes, &l1_pipe_count, l1_engines, &l1_engine_count,
     l1_displays, &l1_display_count, &l1_display_samples, &l1_display_step,
     l1_foreground, &l1_foreground_count, l1_water, &l1_water_count},
    {&level2_data, l2_mem, level2_screens, l2_objects, l2_object_first, &l2_entrances_table,
     &l2_arcs, l2_pipes, &l2_pipe_count, l2_engines, &l2_engine_count,
     l2_displays, &l2_display_count, &l2_display_samples, &l2_display_step,
     l2_foreground, &l2_foreground_count, l2_water, &l2_water_count},
    {&level3_data, l3_mem, level3_screens, l3_objects, l3_object_first, &l3_entrances_table,
     &l3_arcs, l3_pipes, &l3_pipe_count, l3_engines, &l3_engine_count,
     l3_displays, &l3_display_count, &l3_display_samples, &l3_display_step,
     l3_foreground, &l3_foreground_count, l3_water, &l3_water_count},
    {&level4_data, l4_mem, level4_screens, l4_objects, l4_object_first, &l4_entrances_table,
     &l4_arcs, l4_pipes, &l4_pipe_count, l4_engines, &l4_engine_count,
     l4_displays, &l4_display_count, &l4_display_samples, &l4_display_step,
     l4_foreground, &l4_foreground_count, l4_water, &l4_water_count},
};

const LevelSet *lv = &sets[0];

void levels_select(u16 n)
{
    if (n < 1 || n > LEVEL_COUNT)
        n = 1;
    cart_map_level(n);
    lv = &sets[n - 1];
}

// the level whose data is in the window now (the tag md.ld puts first in each), 0: none
u16 levels_mapped(void)
{
    u32 tag = *(const volatile u32 *)0x280000;
    return (tag & 0xFFFFFF00) == 0x4C564C00 && (tag & 0xFF) >= 1 && (tag & 0xFF) <= LEVEL_COUNT ? tag & 0xFF : 0;
}

// On to level n from the start: its banks mapped, then the whole program started again
// (a hard reset clears the work RAM; the cartridge's bank registers keep the level, which
// main() reads back with levels_mapped). n past the last: level 1 again.
void levels_restart(u16 n)
{
    if (n < 1 || n > LEVEL_COUNT)
        n = 1;
    cart_map_level(n);
    SYS_hardReset();
}
