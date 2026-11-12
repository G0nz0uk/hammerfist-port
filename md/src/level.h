// A level's data (export_level.py) and live state (level_state.gd, level 1 addresses).
#ifndef LEVEL_H
#define LEVEL_H
#include <genesis.h>

typedef struct { u16 x0, x1, y0, y1, type, param; } Zone;   // half-x units, raster lines
typedef struct { u16 x0, x1, y0, y1; } ScreenBox;
typedef struct { u8 screen; u16 x, y; } Entrance;
typedef struct
{
    u16 tiles[50];                  // 10 x 5 map tiles, row by row
    u8 colours[3];                  // $40-$42: background colours below the status bar
    u8 gfx_set;
    u16 on_enter, on_update;        // the screen's routines (level 1 addresses)
    u16 ovl_first, ovl_count;
    u16 hnd_first, hnd_count;
} ScreenInfo;
typedef struct { u8 flag, col, row; u16 tile; } Override;   // a destroyed group's map tile
enum { HK_NONE, HK_BREAKABLE, HK_KICK_DOOR, HK_OPEN_DOOR, HK_STRONG_DOOR, HK_TANK };
typedef struct { u16 key0, key1; u8 kind, arg; u16 addr; } Handler;
typedef struct { u8 screen, cell, link; u16 first, count; } Anim;
enum { STEP_FLAG40 = 1, STEP_LAST = 2 };
typedef struct { u16 tile; u8 delay, flags; } AnimStep;
typedef struct { u8 screen; u16 x0, x1, y0, y1; u8 action, param; } Panel;

// tables found in the level's code (level_state.gd _find_tables)
typedef struct
{
    u16 lifts, lifts_end, breakables, breakables_end, object_count, objects, triggers, triggers_end;
    u16 handler_breakable, break_info, door_count, doors, door_frames, door_widths, door_chars;
    u16 lift_width, lift_colours, lift_chars, shaft_chars, shaft_colours, lift_floor_skip;
} Tables;

typedef struct
{
    u16 number;
    u16 screens;
    const Zone *zones;
    const u16 *zone_first;          // per screen, +1 at the end
    const ScreenBox *boxes;
    const u16 *box_first;
    const Entrance *entrances;
    u16 entrance_count;
    u16 walls[4];                   // wall list tables: left, right, floors, ceilings
    u16 pose_count;
    const s8 *pose_dx, *pose_dy;
    const u8 *pose_top_colour, *pose_legs_colour;
    const u8 *pose_fx_frame;        // a pose's effect sprite (table B frame, 255: none), behind
    const s8 *pose_fx_dx, *pose_fx_dy;
    const u8 *pose_fx_colour;
    const u32 *pose_tiles;          // 18 tiles (2 sprites of 3x3) per pose
    u8 mc0, mc1;
    const u8 *tile_chars, *tile_colours;   // 16 each per map tile (4x4 chars)
    const u8 *charsets;                    // 2 KB per gfx set
    const ScreenInfo *screen_info;
    const Override *overrides;
    const Handler *handlers;
    const Anim *anims;
    u16 anim_count;
    const AnimStep *anim_steps;
    const Panel *panels;
    u16 panel_count;
    u16 ovl_flagbase;
    const u8 *effect_frames;        // 18: the sparkle's table A frames ($999A)
    const u32 *frames_b, *frames_a; // single sprite frames: 9 tiles (3x3 cells) each
    const u8 *frames_b_used, *frames_a_used;   // 0 = an empty frame
    const u8 *frames_a_slots, *frames_b_slots;   // the slots each draws with: bit 0 mc0 (2), 1 mc1 (3), 2 its own (6)
    const u32 *lettered;            // the pickup's first frame with each item's letter (8 x 72)
    const u8 *lettered_slots;
    u8 pickup_frame;                // (which table A frame that is)
    Tables t;
    // other levels run level 1's routines from other addresses (routines.json): level 1's
    // address -> this level's (AT), this level's routine -> level 1's (l1_routine); sorted
    const u16 *at_from, *at_to, *rt_from, *rt_to;
    u16 at_count, rt_count;
    u8 blast_count;                 // the closing explosions ($8801 in level 1)
    u16 blast_rec, blast_x, blast_y;
    u8 last_exit;                   // $AFF5: CMP #exit (level 1 $25)
} LevelData;

extern const LevelData level1_data;
extern const u16 c64_palette[16];

// wall kinds
enum { WALL_LEFT, WALL_RIGHT, WALL_FLOOR, WALL_CEILING };

// One wall entry as the game stores it: 4 bytes. Walls: x, y0, y1, flags;
// floors and ceilings: x0, y, x1, flags. `addr` is where it lives in memory.
typedef struct { u8 a, b, c, flags; u16 addr; } Wall;

#define MAX_WALLS 48
typedef struct { Wall e[MAX_WALLS]; u16 n; } WallList;

extern const LevelData *level;
extern u16 screen;
extern WallList walls[4];
extern const u8 cell_row[1000], cell_col[1000];   // a screen cell's row and column (display.c)
extern u16 walls_version;         // goes up each time the wall lists are made again
extern u16 state_clock;
extern u8 entrance;               // $79
extern u8 ending;                 // $13DC: the level's closing explosions so far (0: not ending)
extern u8 level_final;            // level 4's $13DD: the game is won
extern bool level_over;           // $13DB: on to the level's end screen
void level_finish(void);
u16 AT(u16 a);                    // level 1's address a in this level
u16 l1_routine(u16 a);            // the level 1 routine this level's routine a is (or a)
void level_start_ending(void);     // test only: as switch 8 on screen 7 ($A19A)

// The screen: the map's tiles (10 x 5, each 4 x 4 characters; changed ones listed in
// tile_list), and the characters doors and lifts draw over them (cell_over set: their
// cells in cell_char / cell_colour; changed ones listed in dirty_list).
// Cells are 40 x 25; rows 0-4 are the status bar.
extern u16 map_tiles[50];
extern u8 tile_dirty[50];
extern u8 tile_over[50];          // the tile has door or lift characters over it
extern u8 tile_list[50];
extern u16 tile_count;
extern u8 broken_ti[50];          // map tiles just smashed (destroy_group): place, tile before
extern u16 broken_old[50];
extern u16 broken_count;          // (display.c empties it)
extern u8 broken_batch[50];       // which smash (one per group destroyed)
extern u8 broken_batches;
extern u8 cell_char[1000], cell_colour[1000];
extern u8 cell_over[1000];        // 1 = a door's or lift's character is drawn over the map
extern u8 cell_dirty[1000];       // to be redrawn
extern u16 dirty_list[800];       // which, in the order they changed
extern u16 dirty_count;
extern bool screen_new;           // entered a new screen: draw it all

void level_start(const LevelData *data, const u8 *memory);
void level_enter_screen(u16 n);
void level_tick(void);
void level_wreck_all(void);       // test only
void level_smash(u8 x);           // test only: breakable x hit till it breaks
void level_refresh_walls(void);
// the level's 64 KB memory (level.c): pages written to are in RAM, the rest in ROM
#define RAM_PAGES 24                       // (level 1 writes 19 different pages in all: tools/md tests, 2026-11-12)
extern const u8 *mem_image;
extern u8 mem_page_slot[256];             // 0xFF = still in ROM
extern u8 mem_pages[RAM_PAGES][256];
static inline u8 mem_byte(u16 a)
{
    u8 s = mem_page_slot[a >> 8];
    return s == 0xFF ? mem_image[a] : mem_pages[s][a & 0xFF];
}
static inline u16 mem_word(u16 a)
{
    return mem_byte(a) | (mem_byte(a + 1) << 8);
}
const u8 *level_image(void);
void mem_put(u16 a, u8 v);
bool level_solid(u8 flags);
bool level_switch_on(u8 i);
bool level_behind(s16 hx, s16 y);
u8 level_first_door(void);
void level_add_progress(u8 amount);
const Zone *level_zone_at(s16 px, s16 py, bool doors, bool leave);

// for the player (player.gd's calls into LevelState)
bool state_hit_entry(u16 addr, u8 code);
bool state_door_open(u8 d);
u8 state_door_state(u8 d);
void state_open_door(u8 d);
void state_close_door(u8 d);
void state_door_timer(u8 d);
bool state_terminal_door(u8 param);
bool state_use_panel(s16 px, s16 py);
void state_lifts_flip_start(void);
void state_get_char(u16 cell, u8 *ch, u8 *col);
void state_paint_row(u16 row, u16 col, u16 src);
u8 level_group(u8 i);                       // $02C0: a tile animation group's state
void level_set_group(u8 i, u8 v);

#endif
