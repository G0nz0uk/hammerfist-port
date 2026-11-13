// What is on screen.
//
// C64 look: the play area (rows 5-24) is built from the level's own characters, as the C64
// draws it: each (character, colour) pair's 8x8 tile is made from the charset once per
// screen and kept in VRAM (the tile cache), so a changed cell only needs its map entry.
// Pixels are C64 colour numbers; palette line 0 is the C64 palette. Rows 0-4 (the status
// bar) come from the captured picture for now.
// v2 look: the captured v2 picture (make_screens.py). Cells the game changes (doors,
// lifts, animations, broken things) get a character tile in the nearest of the picture's
// colours (cached the same way), and go back to the picture's tile when they are as the
// picture shows them.
//
// v2 animations: each map tile an animation shows in a place was captured from Godot's v2
// drawing (capture_v2_tiles.py); those variants' tiles are loaded after the picture's.
// The lamps' glows are part of the picture (owner's choice; no shadow/highlight).
#include "display.h"
#include "levels.h"
#include "level.h"
#include "player.h"
#include "screens.h"
#include "fx.h"
#include "arcs.h"
#include "lights.h"
#include "displays.h"
#include "foreground.h"
#include "water.h"
#include "marks.h"
#include "status.h"
#include "actors.h"

u16 look = 1;

// VRAM tiles
#define IMG_TILES TILE_USER_INDEX            // the captured picture (v2: up to ~700)
#define C64_CACHE 260                        // C64 look: cached character tiles
#define C64_CACHE_SIZE 760
// v2 look: the picture's tiles, then its variants', then cached character tiles up to:
#define V2_END 1500
#define PLAYER_TILES 1504                     // (where SGDK's font was; it is not used)
#define SHOT_TILES 1524                       // the shot or the sparkle (one at a time)
// 1536-1711: the v2 effects' sprites (fx.c), where plane B's and the window's maps were:
// display_init puts both on plane A's map (plane B then shows what A shows, under it)

#define PAL3_BASE 48                         // palette line 3: the player's slots
enum { SLOT_OUTLINE = 1, SLOT_MC0, SLOT_MC1, SLOT_TOP, SLOT_LEGS, SLOT_SPRITE };
// the shot's frames (table B) by its direction ($BA28)
static const u8 SHOT_FRAMES[] = {0x65, 0x65, 0x3A, 0x3A, 0x64, 0x64};
static const u32 *shown_shot;

#define screens (lv->screens)              // (the current level's: levels.h)
static u16 v2_var_base, v2_cache_base;          // VRAM: the variants', the cached characters'
static u16 shown_top = 0xFFFF, shown_legs = 0xFFFF;   // the player's halves' tiles loaded

// v2: smoother animation (Godot's smooth.gd, player.gd _present), drawn over the C64's
// timing (nothing in the game changes): the sprite glides to the player's new position
// over the pose's delay, and for the first half of it an upright pose's in-between (the
// old pose's top on the new pose's legs, half-way) shows.
static s16 glide_x, glide_y, drawn_x, drawn_y, last_x, last_y;
static u16 since, glide_delay;
static s16 prev_pose = -1, cur_pose = -1;
static bool cur_left, showed;
static const u8 UPRIGHT[] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0x0A, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x39};

static bool upright(s16 pose)
{
    for (u16 i = 0; i < sizeof(UPRIGHT); i++)
        if (UPRIGHT[i] == pose)
            return TRUE;
    return FALSE;
}

// (player.c show(): a pose and its delay)
void display_player_show(void)
{
    Player *p = &player;
    prev_pose = (p->pose != cur_pose && p->facing_left == cur_left) ? cur_pose : -1;
    cur_pose = p->pose;
    cur_left = p->facing_left;
    glide_x = drawn_x;
    glide_y = drawn_y;
    glide_delay = p->delay;
    since = 0;
    showed = TRUE;
}

static void smooth_place(s16 *x, s16 *y)
{
    s16 px = *x, py = *y;
    if (!showed && (px != last_x || py != last_y))
    {
        glide_x += px - last_x;            // moved without a new pose (a lift): carried along
        glide_y += py - last_y;
    }
    showed = FALSE;
    last_x = px;
    last_y = py;
    s16 ddx = px - glide_x, ddy = py - glide_y;
    if (glide_delay && (s32)ddx * ddx + (s32)ddy * ddy <= 40 * 40)
    {
        u16 t = since + 1 < glide_delay ? since + 1 : glide_delay;
        *x = glide_x + ddx * t / glide_delay;
        *y = glide_y + ddy * t / glide_delay;
    }
    drawn_x = *x;
    drawn_y = *y;
}

static bool differ(const u32 *a, const u32 *b, u16 n)   // (SGDK has no memcmp)
{
    while (n--)
        if (*a++ != *b++)
            return TRUE;
    return FALSE;
}

// the in-between shows now: the first half of the delay, both halves changing
static bool tween_now(void)
{
    bool on = prev_pose >= 0 && since < (glide_delay >> 1) && upright(prev_pose) && upright(cur_pose)
              && differ(level->pose_tiles + prev_pose * 18 * 8, level->pose_tiles + cur_pose * 18 * 8, 9 * 8)
              && differ(level->pose_tiles + (prev_pose * 18 + 9) * 8, level->pose_tiles + (cur_pose * 18 + 9) * 8, 9 * 8);
    since++;
    return on;
}
static u16 plane[25][40];                    // a copy of the scenery plane's map
// (no divisions in the hot loop; in the cartridge, not the work RAM)
const u8 cell_row[1000] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 12, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 19, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 21, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 22, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 23, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24};
const u8 cell_col[1000] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39};
static u16 v2_map[40 * 25];                  // the v2 picture's tilemap
static u16 cache[256 * 16];                  // (char, colour) -> tile map entry (0 = none)
static u16 cache_used;
static u8 v2_index[3][16];                   // v2: per palette line, the nearest colour to each C64 colour

static u32 tile_buf[40 * 8];
static u16 fx_screen_shown = 0xFFFF;
static void build_foreground(void);
static void actors_tiles_reset(u16 base, u16 n);
#define AC_MAX 24                             // actors: (frame, colour) tiles kept (at most)
static void masks_reset(u16 base);
// the status bar's cells (draw_status)
#define ST_TILES 64
static u8 st_base_code[STATUS_CELLS], st_base_colour[STATUS_CELLS];
static u16 st_key[ST_TILES], st_used, st_vram;
static u8 st_lines[ST_TILES];
static bool st_full;
static void draw_status(bool all);
#define MASKS 64                             // behind the scenery: cells' foreground masks (at most)
static u16 end_base, end_room;                // v2: the enemies' and masks' tiles (the level's end screen's room)
static u16 mask_n = 32;                       // (as many as the screen's VRAM allows)
static u16 test_vram_free_now(void);
typedef struct { s16 x, y; u16 h, tile, line; } FgSprite;   // v2: a pillar in front (foreground)
#define MAX_FG 12
static FgSprite fg[MAX_FG];
static u16 fg_count;
volatile u8 test_no_fx;                      // test (fx_speed.py): the v2 look without its effects
static TransferMethod new_tiles = DMA_QUEUE_COPY;   // DMA while a whole screen is drawn

static void make_cell_tile(u32 *out, u8 ch, u8 colour, const u8 *map)
{
    const ScreenInfo *s = &level->screen_info[screen];
    const u8 *cs = level->charsets + s->gfx_set * 2048 + ch * 8;
    u8 c[4] = {map[s->colours[0] & 15], map[s->colours[1] & 15], map[s->colours[2] & 15], map[colour & 7]};
    for (u16 y = 0; y < 8; y++)
    {
        u8 bits = cs[y];
        u32 row = 0;
        if (colour & 8)
            for (u16 k = 0; k < 4; k++)
            {
                u8 v = c[(bits >> (6 - 2 * k)) & 3];
                row = (row << 8) | (v << 4) | v;
            }
        else
            for (u16 k = 0; k < 8; k++)
                row = (row << 4) | (((bits >> (7 - k)) & 1) ? map[colour & 15] : c[0]);
        out[y] = row;
    }
}

static const u8 identity[16] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15};

static u16 dist(u16 a, u16 b)
{
    s16 dr = ((a >> 1) & 7) - ((b >> 1) & 7);
    s16 dg = ((a >> 5) & 7) - ((b >> 5) & 7);
    s16 db = ((a >> 9) & 7) - ((b >> 9) & 7);
    return 2 * dr * dr + 4 * dg * dg + 3 * db * db;
}

// v2: the nearest colour of each palette line to each C64 colour
static void v2_colour_maps(const Image *img)
{
    const u16 *pal = img->palette->data;
    for (u16 c = 0; c < 16; c++)
        for (u16 l = 0; l < 3; l++)
        {
            u16 bi = 0, be = 0xFFFF;
            for (u16 i = 0; i < 16; i++)
            {
                u16 e = dist(c64_palette[c], pal[l * 16 + i]);
                if (e < be)
                {
                    be = e;
                    bi = i;
                }
            }
            v2_index[l][c] = bi;
        }
}

// v2: the palette line that draws a cell's colours best
static u16 v2_cell_line(u8 colour)
{
    const ScreenInfo *s = &level->screen_info[screen];
    u8 used[4] = {s->colours[0] & 15, s->colours[1] & 15, s->colours[2] & 15,
                  (colour & 8) ? colour & 7 : colour & 15};
    u16 best = 0, best_err = 0xFFFF;
    const u16 *pal = screens[screen].v2->palette->data;
    for (u16 l = 0; l < 3; l++)
    {
        u16 e = 0;
        for (u16 k = 0; k < 4; k++)
            e += dist(c64_palette[used[k]], pal[l * 16 + v2_index[l][used[k]]]);
        if (e < best_err)
        {
            best_err = e;
            best = l;
        }
    }
    return best;
}

// The tile map entry for a character in a colour: made and loaded on first use.
volatile u16 test_cache_full;                  // test: cells drawn black, no room for their tile
static u16 cell_entry(u8 ch, u8 colour, TransferMethod tm)
{
    u16 key = (ch << 4) | (colour & 15);
    if (cache[key])
        return cache[key];
    u16 base = look ? v2_cache_base : C64_CACHE;
    u16 size = look ? V2_END - v2_cache_base : C64_CACHE_SIZE;
    if (cache_used >= size)
    {
        test_cache_full++;                       // (shows as a black square)
        return TILE_ATTR_FULL(PAL0, TRUE, FALSE, FALSE, 0);
    }
    u16 t = base + cache_used++;
    u16 line = 1;                            // C64 look: the C64 palette is line 1
    if (look)
    {
        line = v2_cell_line(colour);
        make_cell_tile(tile_buf, ch, colour, v2_index[line]);
    }
    else
        make_cell_tile(tile_buf, ch, colour, identity);
    display_tiles(tile_buf, t, 1, tm);
    return cache[key] = TILE_ATTR_FULL(line, TRUE, FALSE, FALSE, t);
}

// v2: the captured v2 drawing of `tile` in place `ti`, or NULL
// (each place's variants chained: searching all of a screen's, up to 48, for every tile an
// animation redrew cost the 68000 more than drawing it)
#define VAR_MAX 64
static u8 var_first[50], var_next[VAR_MAX];       // variant index + 1 (0: no more)

static void v2_variants_index(void)
{
    const V2Tiles *vt = screens[screen].v2tiles;
    memset(var_first, 0, sizeof(var_first));
    for (u16 i = vt->variant_count < VAR_MAX ? vt->variant_count : VAR_MAX; i--; )
    {
        u8 ti = vt->variants[i].ti;
        var_next[i] = var_first[ti];
        var_first[ti] = i + 1;
    }
}

static const V2Variant *v2_variant(u16 ti, u16 tile)
{
    const V2Variant *all = screens[screen].v2tiles->variants;
    for (u16 k = var_first[ti]; k; k = var_next[k - 1])
        if (all[k - 1].tile == tile)
            return &all[k - 1];
    return NULL;
}

// v2: a variant's map entries are line << 13 | flips << 11 | tile from the picture's first
// (its own tiles follow the picture's: tools/md/pack_v2tiles.py shares the picture's)
#define VAR_ADD TILE_ATTR_FULL(0, TRUE, FALSE, FALSE, IMG_TILES)   // (high priority, as all the scenery)

// The map entry a cell shows now: a door's or lift's character, or its map tile's; in the
// v2 look the picture's own entry where the cell is as the picture shows it.
static u16 entry_at(u16 cell, u16 ti)
{
    const ScreenInfo *si = &level->screen_info[screen];
    u16 k = ((cell_row[cell] - 5) & 3) * 4 + (cell_col[cell] & 3);
    u8 ch, co;
    if (cell_over[cell])
    {
        ch = cell_char[cell];
        co = cell_colour[cell];
        if (look == 1)
        {
            u16 orig = screens[screen].v2tiles->base[ti] << 4;
            if (ch == level->tile_chars[orig + k] && co == level->tile_colours[orig + k])
                return v2_map[cell];
        }
    }
    else
    {
        u16 tile = map_tiles[ti];
        if (look == 1)
        {
            const V2Tiles *vt = screens[screen].v2tiles;
            if (tile == vt->base[ti])
                return v2_map[cell];
            const V2Variant *v = v2_variant(ti, tile);
            if (v)
                return v->e[k] + VAR_ADD;
        }
        ch = level->tile_chars[(tile << 4) + k];
        co = level->tile_colours[(tile << 4) + k];
    }
    u16 e = cache[(ch << 4) | (co & 15)];
    return e ? e : cell_entry(ch, co, new_tiles);
}

// Map entries go into `plane` and their rows are sent whole by DMA in the next blank
// (display_send_rows): written to the VDP during the picture, each waited for a free slot
// (a fifth of a frame on screen 0's animations).
static u32 rows_dirty;                       // bit n: plane row n changed

static inline void put_entry(u16 cell, u16 e)
{
    u16 *p = &plane[0][0] + cell;
    if (*p == e)
        return;
    *p = e;
    rows_dirty |= 1UL << cell_row[cell];
}

// Right after the blank's own transfers (main.c), each changed row by DMA, the VDP's
// registers set here (as SGDK's DMA_doDmaFast, the command's last word written from RAM;
// queued through SGDK, the rows cost heavy frames ~12 lines)
volatile u8 test_rows_cpu;                   // test: 7 = rows not sent (display_check_plane's own check)
void display_send_rows(void)
{
    u32 d = rows_dirty;
    if (!d || test_rows_cpu == 7)
        return;
    rows_dirty = 0;
    vu16 *pw = (vu16 *)VDP_CTRL_PORT;
    vu32 cmd[1];
    const u16 *cw = (const u16 *)cmd;
    Z80_enableBusProtection();
    VDP_setAutoInc(2);
    for (u16 row = 0; d; row++, d >>= 1)
    {
        if (!(d & 1))
            continue;
        u32 from = (u32)plane[row] >> 1;
        *pw = 0x9300 + 40;                   // (the length counts down: set for each)
        *pw = 0x9400;
        *pw = 0x9500 + (from & 0xFF);
        *pw = 0x9600 + ((from >> 8) & 0xFF);
        *pw = 0x9700 + ((from >> 16) & 0x7F);
        cmd[0] = VDP_DMA_VRAM_ADDR((u32)(VDP_BG_A + (row << planeWidthSft) * 2));
        *pw = cw[0];
        *pw = cw[1];
    }
    Z80_disableBusProtection();
}

// Tiles to VRAM: queued for the blank (DMA_QUEUE, DMA_QUEUE_COPY) or now. SGDK drops a
// queued transfer without a word when its queue (80) or copy buffer (5 KB) is full: the
// cells then show an empty tile, a black square. Then they are sent at once instead.
volatile u16 test_dma_drop, test_dma_qmax, test_dma_bmax;   // test: queued transfers that didn't fit; the most queued, bytes
void display_tiles(const u32 *src, u16 index, u16 n, TransferMethod tm)
{
    // (ints off: the blank's interrupt sends the queue while the game logic runs, main.c)
    SYS_disableInts();
    if (tm == DMA_QUEUE || tm == DMA_QUEUE_COPY)
    {
        if (DMA_transfer(tm, DMA_VRAM, (void *)src, index * 32, n * 16, 2))
        {
            SYS_enableInts();
            return;
        }
        test_dma_drop++;
        tm = DMA;
    }
    VDP_loadTileData(src, index, n, tm);
    SYS_enableInts();
}

// Each map tile's 16 map entries, made once per screen (and look): redrawing a tile that
// an animation changed is then 16 copies.
#define MAX_TILES 512
#define TSLOTS 160                           // (a screen uses far fewer map tiles than the level)
static u16 tentry[TSLOTS][16];
static u8 tslot[MAX_TILES];                  // map tile -> its slot + 1 (0: not made yet)
static u16 tslots_used;

volatile u16 test_tiles_made, test_tile_kind[3];   // test: map tiles' entries made; tiles drawn from the picture, a variant, entries
static const u16 *tile_entries(u16 tile)
{
    u16 k = tslot[tile];
    if (k)
        return tentry[k - 1];
    u16 *e;
    if (tslots_used < TSLOTS)
    {
        tslot[tile] = ++tslots_used;
        e = tentry[tslots_used - 1];
    }
    else
        e = tentry[TSLOTS - 1];              // all in use: made again each time (in the last)
    const u8 *ch = level->tile_chars + (tile << 4);
    const u8 *co = level->tile_colours + (tile << 4);
    test_tiles_made++;
    for (u16 i = 0; i < 16; i++)
    {
        u16 v = cache[(ch[i] << 4) | (co[i] & 15)];
        e[i] = v ? v : cell_entry(ch[i], co[i], new_tiles);
    }
    return e;
}

// A map tile's 16 cells, a row of 4 at a time straight into the plane.
static void draw_tile(u16 ti)
{
    u16 tile = map_tiles[ti];
    u16 row = 5 + (ti / 10) * 4, col = (ti % 10) * 4;
    const u16 *src;
    u16 stride;
    u16 add = 0;
    const V2Variant *v;
    if (look == 1 && tile == screens[screen].v2tiles->base[ti])
    {
        src = v2_map + row * 40 + col;           // the picture's own
        stride = 40;
        test_tile_kind[0]++;
    }
    else if (look == 1 && (v = v2_variant(ti, tile)) != NULL)
    {
        src = v->e;                              // captured from Godot's v2
        stride = 4;
        test_tile_kind[1]++;
        add = VAR_ADD;
    }
    else
    {
        src = tile_entries(tile);
        stride = 4;
        test_tile_kind[2]++;
    }
    bool over = tile_over[ti];
    rows_dirty |= 0xFUL << row;
    for (u16 r = 0; r < 4; r++, row++, src += stride)
    {
        u16 *p = &plane[row][col];
        const u8 *o = &cell_over[row * 40 + col];
        if (over && (o[0] | o[1] | o[2] | o[3]))
        {
            // cells with a door's or lift's character over them keep their entry (it depends
            // only on that character: set_char marks the cell when it changes)
            for (u16 c = 0; c < 4; c++)
                if (!o[c])
                    p[c] = src[c] + add;
            continue;
        }
        p[0] = src[0] + add;
        p[1] = src[1] + add;
        p[2] = src[2] + add;
        p[3] = src[3] + add;
    }
}

static u16 tile_of_cell(u16 cell)
{
    return ((cell_row[cell] - 5) >> 2) * 10 + (cell_col[cell] >> 2);
}

void display_draw_screen(void)
{
    const ScreenLooks *s = &screens[screen];
    // v2: shadow/highlight mode (the player's shadow: lights.c); the C64 look as it was.
    // (All the scenery is high priority, so the mode leaves it as it is.)
    VDP_setHilightShadow(look == 1);
    PAL_setColors(0, palette_black, 48, DMA);
    // (and no sprites while it is drawn: their palette line stays lit, so the last screen's
    // sparks, fires and the like showed on the black)
    VDP_setSpriteFull(0, -32, -32, SPRITE_SIZE(1, 1), 0, 0);
    VDP_updateSprites(1, DMA);
    SYS_doVBlankProcess();
    memset(cache, 0, sizeof(cache));
    memset(tslot, 0, sizeof(tslot));
    tslots_used = 0;
    cache_used = 0;
    v2_variants_index();
    new_tiles = DMA;
    if (look == 0)
    {
        fg_count = 0;
        mask_n = 64;
        masks_reset(C64_CACHE + C64_CACHE_SIZE);          // (just past the C64 look's cache)
        actors_tiles_reset(C64_CACHE + C64_CACHE_SIZE + MASKS + ST_TILES, AC_MAX);   // (then the actors')
        st_vram = C64_CACHE + C64_CACHE_SIZE + MASKS;      // (and the status bar's after them)
        st_used = 0;
        arcs_screen(0xFFFF, NULL);
        displays_screen(0xFFFF);
        water_screen(0xFFFF);
        marks_screen(0xFFFF, NULL);
        // the status bar from the captured C64 picture, the play area from the characters
        VDP_drawImageEx(BG_A, s->c64, TILE_ATTR_FULL(PAL0, TRUE, FALSE, FALSE, IMG_TILES), 0, 0, FALSE, DMA);
        for (u16 row = 5; row < 25; row++)
        {
            for (u16 col = 0; col < 40; col++)
            {
                u16 cell = row * 40 + col;
                plane[row][col] = entry_at(cell, tile_of_cell(cell));
            }
            VDP_setTileMapDataRow(BG_A, plane[row], row, 0, 40, CPU);
        }
        for (u16 i = 0; i < STATUS_CELLS; i++)          // (the bar's cells as drawn)
            (&plane[0][0])[i] = s->c64->tilemap->tilemap[i] + TILE_ATTR_FULL(PAL0, TRUE, FALSE, FALSE, IMG_TILES);
        draw_status(TRUE);
        SYS_doVBlankProcess();
        PAL_setColors(0, s->c64->palette->data, 16, DMA);      // the status bar's
        PAL_setColors(16, c64_palette, 16, DMA);
        PAL_setColors(32, s->c64->palette->data + 32, 16, DMA);
    }
    else
    {
        VDP_drawImageEx(BG_A, s->v2, TILE_ATTR_FULL(PAL0, TRUE, FALSE, FALSE, IMG_TILES), 0, 0, FALSE, DMA);
        // (stored uncompressed: read from the cartridge, no memory borrowed to unpack it)
        const u16 *tm = s->v2->tilemap->tilemap;
        for (u16 i = 0; i < 40 * 25; i++)
        {
            v2_map[i] = tm[i] + TILE_ATTR_FULL(0, TRUE, FALSE, FALSE, IMG_TILES);
            plane[i / 40][i % 40] = v2_map[i];
        }
        v2_colour_maps(s->v2);
        v2_var_base = IMG_TILES + s->v2->tileset->numTile;
        v2_cache_base = v2_var_base + s->v2tiles->tile_count;
        if (s->v2tiles->tile_count)
            VDP_loadTileData(s->v2tiles->tiles, v2_var_base, s->v2tiles->tile_count, DMA);
        arcs_screen(screen, s->v2->palette->data);
        if (arcs_wrecked(screen))
            display_wreck(arcs_engine(screen));   // (its tiles into v2_map; drawn below)
        displays_screen(screen);                  // (the computer screens: likewise)
        water_screen(screen);                     // (fish and bubbles' tiles)
        marks_screen(screen, s->v2->palette->data);   // (dents, cracks, wires kept)
        // what differs from the picture (captured fresh): broken things, lifts, doors
        for (u16 i = 200; i < 1000; i++)
            put_entry(i, entry_at(i, tile_of_cell(i)));
        build_foreground();
        {
            // as many as leave the masks their 64 (fewer thrash) and room for 120 changed
            // cells; at least 3 (up to AC_MAX)
            u16 f = test_vram_free_now();
            u16 an = f > 120 + 64 + 9 * 3 ? (f - 120 - 64) / 9 : 3;
            end_base = display_alloc_tiles(an * 9);
            end_room = end_base ? an * 9 : 0;
            actors_tiles_reset(end_base, an);
        }
        mask_n = test_vram_free_now() >= 64 + 80 ? 64 : 32;   // (leaving room for the characters)
        {
            // (none if the screen has no boxes to be behind: level 1's plant screen needs
            // their room for its smashed cells)
            bool boxes = level->box_first[screen + 1] > level->box_first[screen];
            u16 mb = boxes ? display_alloc_tiles(mask_n) : 0;
            masks_reset(mb);
            if (mb && mb == end_base + end_room)
                end_room += mask_n;               // (the level's end screen's room: both)
        }
        st_vram = display_alloc_tiles(ST_TILES);
        st_used = 0;
        if (st_vram)
            draw_status(TRUE);
        SYS_doVBlankProcess();
        PAL_setColors(0, s->v2->palette->data, 48, DMA);
    }
    memset(cell_dirty, 0, sizeof(cell_dirty));
    dirty_count = 0;
    memset(tile_dirty, 0, sizeof(tile_dirty));
    tile_count = 0;
    broken_count = 0;
    broken_batches = 0;
    if (screen != fx_screen_shown)
        fx_screen(screen);
    else
        fx_clear();
    fx_screen_shown = screen;
    screen_new = FALSE;
    new_tiles = DMA_QUEUE_COPY;
}

// One pixel (x, y) of what a v2 map entry shows: the picture's or a variant's tile, or a
// cached character's (`ch`, `co`: the character it shows, from the charset). 0 = none.
static u8 entry_pixel(u16 e, u8 ch, u8 co, u16 x, u16 y)
{
    const ScreenLooks *s = &screens[screen];
    u16 idx = e & 0x7FF;
    if (e & 0x0800) x = 7 - x;
    if (e & 0x1000) y = 7 - y;
    const u32 *px = NULL;
    if (idx >= IMG_TILES && idx < v2_var_base)
        px = s->v2->tileset->tiles + (idx - IMG_TILES) * 8;
    else if (idx >= v2_var_base && idx < v2_cache_base)
        px = s->v2tiles->tiles + (idx - v2_var_base) * 8;
    if (px)
        return (px[y] >> (28 - 4 * x)) & 15;
    if (idx < v2_cache_base || idx >= v2_cache_base + cache_used)
        return 0;
    const ScreenInfo *si = &level->screen_info[screen];
    u8 bits = level->charsets[si->gfx_set * 2048 + ch * 8 + y];
    const u8 *map = v2_index[(e >> 13) & 3];
    if (co & 8)
    {
        u8 pair = (bits >> (6 - (x & 6))) & 3;
        return map[pair == 3 ? co & 7 : si->colours[pair] & 15];
    }
    return (bits >> (7 - x)) & 1 ? map[co & 15] : map[si->colours[0] & 15];
}

// the character a cell of a smashed tile showed (`old`: the map tile before)
static void old_char(u16 cell, u16 old, u8 *ch, u8 *co)
{
    if (cell_over[cell])
    {
        *ch = cell_char[cell];
        *co = cell_colour[cell];
        return;
    }
    u16 k = ((cell_row[cell] - 5) & 3) * 4 + (cell_col[cell] & 3);
    *ch = level->tile_chars[(old << 4) + k];
    *co = level->tile_colours[(old << 4) + k];
}

static void v2_smashed_one(u8 batch, u16 pieces)
{
    u16 cells[64], olds[64];
    u16 n = 0;
    s16 x0 = 320, y0 = 200, x1 = 0, y1 = 0;
    for (u16 k = 0; k < broken_count; k++)
    {
        if (broken_batch[k] != batch)
            continue;
        u16 ti = broken_ti[k], old = broken_old[k] << 4, now = map_tiles[ti] << 4;
        u16 row = 5 + (ti / 10) * 4, col = (ti % 10) * 4;
        for (u16 c = 0; c < 16 && n < 64; c++)
        {
            u16 cell = (row + (c >> 2)) * 40 + col + (c & 3);
            // (a door's or lift's character over it: not what broke)
            if (cell_over[cell] || (level->tile_chars[old + c] == level->tile_chars[now + c]
                                    && level->tile_colours[old + c] == level->tile_colours[now + c]))
                continue;
            olds[n] = broken_old[k];
            cells[n++] = cell;
            s16 x = cell_col[cell] * 8, y = cell_row[cell] * 8;
            if (x < x0) x0 = x;
            if (y < y0) y0 = y;
            if (x + 8 > x1) x1 = x + 8;
            if (y + 8 > y1) y1 = y + 8;
        }
    }
    if (!n)
        return;
    s16 mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
    for (u16 p = 0; p < pieces; p++)         // pieces from random cells of it
    {
        u16 i = random() % n;
        u16 cell = cells[i];
        u16 e = (&plane[0][0])[cell];
        u8 ch, co;
        old_char(cell, olds[i], &ch, &co);
        for (u16 tries = 0; tries < 4; tries++)
        {
            u16 r = random();
            u16 bx = (r & 3) * 2, by = ((r >> 2) & 3) * 2;
            u8 c = entry_pixel(e, ch, co, bx, by);
            if (c)
            {
                fx_shard(cell_col[cell] * 8 + bx, cell_row[cell] * 8 + by, mx, my, (e >> 13) & 3, c);
                break;
            }
        }
    }
    u16 fires = 1 + (random() & 3);
    for (u16 k = 0; k < fires && k < n; k++)
    {
        u16 cell = cells[random() % n];
        fx_smoulder(cell_col[cell] * 8 + (random() & 7), cell_row[cell] * 8 + (random() & 7));
    }
    if (x1 - x0 >= 16 && y1 - y0 >= 16)
        fx_wreck(x0, y0, x1, y1);

}

static void v2_smashed(void)
{
    u8 b0 = broken_batch[0], b1 = broken_batch[broken_count - 1];
    u16 pieces = 16 / (b1 - b0 + 1);
    for (u16 b = b0; b <= b1; b++)
        v2_smashed_one(b, pieces);
}

// The status bar (status.c): cells as the captured picture shows them keep its tile;
// others are the C64's character (status charset at $2000, multicolour registers 0, 9, 8),
// in the v2 look in the picture's nearest colours. Their tiles: a small cache, emptied
// (and every changed cell drawn again) when full.

static u16 st_line_entry(u16 k) { return TILE_ATTR_FULL(st_lines[k], TRUE, FALSE, FALSE, st_vram + k); }

void display_status_base(void)
{
    for (u16 i = 0; i < STATUS_CELLS; i++)
    {
        st_base_code[i] = status_code[i];
        st_base_colour[i] = status_colour[i];
    }
}

static u16 status_entry(u8 code, u8 colour)
{
    u16 key = code | ((colour & 15) << 8);
    for (u16 k = 0; k < st_used; k++)
        if (st_key[k] == key)
            return st_line_entry(k);
    if (st_used >= ST_TILES)
    {
        st_full = TRUE;                          // (all drawn again with a fresh cache)
        return 0;
    }
    u16 k = st_used++;
    st_key[k] = key;
    static const u8 BG[3] = {0, 9, 8};
    const u8 *cs = level_image() + 0x2000 + code * 8;
    u8 used[4] = {0, 9, 8, (colour & 8) ? colour & 7 : colour & 15};
    u16 line = 1;
    const u8 *map = identity;
    if (look == 1)
    {
        const u16 *pal = screens[screen].v2->palette->data;
        u16 best = 0xFFFF;
        for (u16 l = 0; l < 3; l++)
        {
            u16 e = 0;
            for (u16 j = 0; j < 4; j++)
                e += dist(c64_palette[used[j]], pal[l * 16 + v2_index[l][used[j]]]);
            if (e < best)
            {
                best = e;
                line = l;
            }
        }
        map = v2_index[line];
    }
    for (u16 y = 0; y < 8; y++)
    {
        u32 row = 0;
        for (u16 x = 0; x < 8; x++)
        {
            u8 c;
            if (colour & 8)
            {
                u8 pair = (cs[y] >> (6 - (x & 6))) & 3;
                c = pair == 3 ? colour & 7 : BG[pair];
            }
            else
                c = (cs[y] >> (7 - x)) & 1 ? colour & 15 : BG[0];
            row = (row << 4) | map[c];
        }
        tile_buf[y] = row;
    }
    display_tiles(tile_buf, st_vram + k, 1, new_tiles == DMA ? DMA : DMA_QUEUE_COPY);
    st_lines[k] = line;
    return st_line_entry(k);
}

static void status_put(u16 cell)
{
    u16 e;
    // (v2: a colour change alone shows as Godot's v2 bar draws it: captured, displays.c)
    if (status_code[cell] == st_base_code[cell] && (look == 1 || status_colour[cell] == st_base_colour[cell]))
        e = look == 1 ? v2_map[cell]
                      : screens[screen].c64->tilemap->tilemap[cell] + TILE_ATTR_FULL(PAL0, TRUE, FALSE, FALSE, IMG_TILES);
    else if (!(e = status_entry(status_code[cell], status_colour[cell])))
        return;
    put_entry(cell, e);
}

static void draw_status(bool all)
{
    if (all)
    {
        for (u16 i = 0; i < STATUS_CELLS; i++)
            status_put(i);
    }
    else
        for (u16 i = 0; i < status_count; i++)
            status_put(status_list[i]);
    for (u16 i = 0; i < status_count; i++)
        status_dirty[status_list[i]] = 0;
    status_count = 0;
    if (st_full)
    {
        st_full = FALSE;
        st_used = 0;
        for (u16 i = 0; i < STATUS_CELLS; i++)
            status_put(i);
    }
}

// What the game changed since last frame: map tiles (the animations change several a
// frame), and cells under doors and lifts. Map entries are written straight into the
// plane through the VDP's ports.
volatile u16 test_n_tiles, test_n_cells, test_n_status;   // test: map tiles, cells, status cells redrawn
static void draw_dirty(void)
{
    test_n_tiles += tile_count;
    test_n_cells += dirty_count;
    test_n_status += status_count;
    if (st_vram)
        draw_status(FALSE);
    for (u16 i = 0; i < tile_count; i++)
    {
        u16 ti = tile_list[i];
        tile_dirty[ti] = 0;
        draw_tile(ti);
    }
    tile_count = 0;
    for (u16 i = 0; i < dirty_count; i++)
    {
        u16 cell = dirty_list[i];
        cell_dirty[cell] = 0;
        put_entry(cell, entry_at(cell, tile_of_cell(cell)));
    }
    dirty_count = 0;
}

// v2: the pillars in front of the sprites (Godot's foreground.gd): each piece's column of
// cells copied into sprite tiles of its own when the screen is drawn, and drawn first
// (on top of all other sprites)

static void build_foreground(void)
{
    fg_count = 0;
    if (look != 1)
        return;
    for (u16 ti = 0; ti < 50; ti++)
        for (u16 i = 0; i < *lv->foreground_count; i++)
        {
            const Foreground *f = &lv->foreground[i];
            if (map_tiles[ti] != f->tile)
                continue;
            for (u16 cx = f->cx0; cx < f->cx1 && fg_count < MAX_FG; cx++)
            {
                u16 h = f->cy1 - f->cy0;
                u16 base = display_alloc_tiles(h);
                if (!base)
                    return;
                u16 col = (ti % 10) * 4 + cx, row0 = 5 + (ti / 10) * 4 + f->cy0;
                u16 line = 0;
                for (u16 r = 0; r < h; r++)
                {
                    u16 cell = (row0 + r) * 40 + col;
                    u16 e = (&plane[0][0])[cell];
                    u8 ch, co;
                    state_get_char(cell, &ch, &co);
                    if (r == 0)
                        line = (e >> 13) & 3;
                    for (u16 y = 0; y < 8; y++)
                    {
                        u32 v = 0;
                        for (u16 x = 0; x < 8; x++)
                            v = (v << 4) | entry_pixel(e, ch, co, x, y);
                        tile_buf[r * 8 + y] = v;
                    }
                }
                VDP_loadTileData(tile_buf, base, h, DMA);
                fg[fg_count++] = (FgSprite){col * 8, row0 * 8, h, base, line};
            }
        }
}

// Behind the scenery ($9925: the player in one of the screen's boxes). On the C64 the
// sprite then shows only over background pixels (pairs 00 and 01, hires 0s); here he
// stays in front, and the scenery's foreground pixels round him are drawn over him again
// as 8x8 sprites (Godot's v2 does the same with its copy of the C64's foreground). Each
// cell's mask is made once and kept (MASKS of them, in VRAM of their own).
static u16 mask_base;                        // VRAM (0: none)
static u16 mask_cell[MASKS], mask_entry[MASKS];
static u8 mask_used[MASKS];                  // 0 free, 1 made (empty: no sprite), 2 made
static u16 mask_next;

volatile u8 test_mask_budget;
volatile u8 test_no_masks;
static u8 mask_of[1000];
static u16 mask_stamp[MASKS], mask_clock;
static u8 mask_ch[MASKS], mask_co[MASKS];
static u8 mask_hash[256];                    // a look -> its mask's slot + 1
static u8 mask_alt[1000];                    // a cell's other look's mask + 1 (mask_of: its last)

static void masks_reset(u16 base)
{
    mask_base = base;
    memset(mask_used, 0, sizeof(mask_used));
    memset(mask_of, 0, sizeof(mask_of));
    memset(mask_stamp, 0, sizeof(mask_stamp));
    memset(mask_hash, 0, sizeof(mask_hash));
    memset(mask_alt, 0, sizeof(mask_alt));
    mask_next = 0;
}

// the mask of a cell: its slot, or -1 (none could be made this frame)
static s16 cell_mask(u16 cell, u16 *budget)
{
    u16 e = (&plane[0][0])[cell];
    // (two remembered a cell: an animated one flips between two looks)
    for (u16 w = 0; w < 2; w++)
    {
        u16 i = w ? mask_alt[cell] : mask_of[cell];
        if (i && mask_used[i - 1] && mask_entry[i - 1] == e && mask_cell[i - 1] == cell)
        {
            mask_stamp[i - 1] = mask_clock;
            return i - 1;
        }
    }
    if (!mask_base)
        return -1;
    // the same look elsewhere (animated cells cycle through a few): shared, not made again
    u8 ch0, co0;
    state_get_char(cell, &ch0, &co0);
    u8 h = (e ^ (e >> 8) ^ (ch0 << 3) ^ co0) & 255;
    u16 j = mask_hash[h];
    if (j && mask_used[j - 1] && mask_entry[j - 1] == e && mask_ch[j - 1] == ch0 && mask_co[j - 1] == co0)
    {
        mask_alt[cell] = mask_of[cell];
        mask_of[cell] = j;
        mask_stamp[j - 1] = mask_clock;
        return j - 1;
    }
    if (!*budget)
        return -1;
    (*budget)--;
    u16 k = 0;                                   // the slot unused the longest
    for (u16 j = 1; j < mask_n; j++)
        if ((u16)(mask_clock - mask_stamp[j]) > (u16)(mask_clock - mask_stamp[k]))
            k = j;
    mask_stamp[k] = mask_clock;
    mask_alt[cell] = mask_of[cell];
    mask_of[cell] = k + 1;                       // (other cells pointing here see the new key: theirs is gone)
    const ScreenInfo *si = &level->screen_info[screen];
    u8 ch, co;
    state_get_char(cell, &ch, &co);
    const u8 *cs = level->charsets + si->gfx_set * 2048 + ch * 8;
    // the cell's pixels a row at a time (not pixel by pixel: that cost a frame's quarter)
    u32 rows[8];
    const u32 *src = NULL;
    u16 idx = e & 0x7FF;
    if (look == 1 && idx >= IMG_TILES && idx < v2_var_base)
        src = screens[screen].v2->tileset->tiles + (idx - IMG_TILES) * 8;
    else if (look == 1 && idx >= v2_var_base && idx < v2_cache_base)
        src = screens[screen].v2tiles->tiles + (idx - v2_var_base) * 8;
    if (src)
        for (u16 y = 0; y < 8; y++)
        {
            u32 v = src[(e & 0x1000) ? 7 - y : y];
            if (e & 0x0800)                          // flipped: the row's nibbles reversed
            {
                u32 r = 0;
                for (u16 x = 0; x < 8; x++, v >>= 4)
                    r = (r << 4) | (v & 15);
                v = r;
            }
            rows[y] = v;
        }
    else
        make_cell_tile(rows, ch, co, look == 1 ? v2_index[(e >> 13) & 3] : identity);
    bool any = FALSE;
    for (u16 y = 0; y < 8; y++)
    {
        // the C64's foreground: multicolour pairs 10 and 11, hires 1s
        u8 b = cs[y], fg;
        if (co & 8)
        {
            fg = 0;
            for (u16 k = 0; k < 4; k++)
                if ((b >> (6 - 2 * k)) & 2)
                    fg |= 0xC0 >> (2 * k);
        }
        else
            fg = b;
        u32 keep = 0;
        for (u16 x = 0; x < 8; x++)
            if (fg & (0x80 >> x))
                keep |= 0xF0000000UL >> (4 * x);
        tile_buf[y] = rows[y] & keep;
        any |= tile_buf[y] != 0;
    }
    mask_cell[k] = cell;
    mask_entry[k] = e;
    mask_ch[k] = ch;
    mask_co[k] = co;
    mask_hash[(e ^ (e >> 8) ^ (ch << 3) ^ co) & 255] = k + 1;
    mask_used[k] = any ? 2 : 1;
    if (any)
        display_tiles(tile_buf, mask_base + k, 1, DMA_QUEUE_COPY);
    return k;
}

// The actors' pieces (actors.c): each a 24x21 sprite (3x3 tiles) of the level's table A
// frames, in the piece's colour (and the sprite multicolours). Their tiles: a cache of
// (frame, colour, letter) made when first needed. C64 look: exact colours in palette line 3
// (ac_slot); v2 (or no slot free): the palette line with the nearest colours.

static u16 ac_vram, ac_n, ac_used, ac_next;
static u16 ac_key[AC_MAX];
static u8 ac_line[AC_MAX];

// C64 look: palette line 3's slots 7-13 (the v2 fire colours, unused in this look) hold the
// actors' own colours, one slot per C64 colour as needed (mc0, mc1: slots 2, 3, as the
// player's); kept till the screen is drawn again
#define AC_SLOT0 7
#define AC_SLOTS 7
static u8 ac_slot_of[16], ac_slot_n;
// an actor's masks, kept (actor_masks)
// (the last one the player's: looking up his 4 x 7 cells every frame he is behind the
// scenery cost screen 6 a third of a frame)
#define AM_MAX 16
#define PM_MAX 28
#define AM_PLAYER MAX_ACTORS
typedef struct { s16 x0, y0; u8 w, h, n, cap; bool ok; u16 *cell, *e; u8 *k; } ActorMasks;
static ActorMasks am[MAX_ACTORS + 1];
static u16 am_cell[MAX_ACTORS * AM_MAX + PM_MAX], am_e[MAX_ACTORS * AM_MAX + PM_MAX];
static u8 am_k[MAX_ACTORS * AM_MAX + PM_MAX];

static void am_reset(void)
{
    memset(am, 0, sizeof(am));
    for (u16 i = 0, at = 0; i <= MAX_ACTORS; i++)
    {
        am[i].cap = i < MAX_ACTORS ? AM_MAX : PM_MAX;
        am[i].cell = am_cell + at;
        am[i].e = am_e + at;
        am[i].k = am_k + at;
        at += am[i].cap;
    }
}

// per palette line 0-2 and C64 colour: the nearest of the line's own colours (slots 1-15)
// and how far it is (0xFFFF: not worked out yet this screen)
static u8 ac_near[3][16];
static u16 ac_err[3][16];
volatile u16 test_ac_miss, test_ac_n;          // test: actor tile conversions, cache size

static void actors_tiles_reset(u16 base, u16 n)
{
    ac_vram = base;
    ac_n = n > AC_MAX ? AC_MAX : n;
    test_ac_n = ac_n;
    ac_used = 0;
    ac_next = 0;
    memset(ac_slot_of, 0, sizeof(ac_slot_of));
    ac_slot_n = 0;
    memset(ac_err, 0xFF, sizeof(ac_err));
    am_reset();                                      // (the masks are made again too)
    if (look == 1)
        PAL_setColors(PAL3_BASE + AC_SLOT0, fx_palette, AC_SLOTS, DMA);   // (the fires' again)
}

// the line 3 slot showing C64 colour c (0: none free)
static u8 ac_slot(u8 c)
{
    if (c == level->mc0)
        return SLOT_MC0;
    if (c == level->mc1)
        return SLOT_MC1;
    if (!ac_slot_of[c])
    {
        if (ac_slot_n == AC_SLOTS)
            return 0;
        ac_slot_of[c] = AC_SLOT0 + ac_slot_n++;
        PAL_setColor(PAL3_BASE + ac_slot_of[c], c64_palette[c]);
    }
    return ac_slot_of[c];
}

// the palette line li's nearest own colour to C64 colour c (ac_near / ac_err)
static void ac_nearest(u16 li, u8 c)
{
    if (ac_err[li][c] != 0xFFFF)
        return;
    // C64 look: line 1 is the C64's 16 colours (its black is slot 0, see-through: a black
    // piece takes the picture's line 0 or 2, with a black of its own); v2: the picture's
    const u16 *pal = look == 1 ? screens[screen].v2->palette->data + li * 16
                   : li == 1 ? c64_palette : screens[screen].c64->palette->data + li * 16;
    u16 want = c64_palette[c], bd = 0xFFFE;
    u8 bj = 1;
    for (u16 j = 1; j < 16; j++)
    {
        u16 d = dist(want, pal[j]);
        if (d < bd)
        {
            bd = d;
            bj = j;
        }
    }
    ac_near[li][c] = bj;
    ac_err[li][c] = bd;
}

// the tiles of table A frame `frame` in `colour`: their first tile number (0: none);
// letter: an item's letter drawn in (1-8), or AC_TABLE_B: a table B frame instead
#define AC_TABLE_B 15
static u16 actor_tiles(u8 frame, u8 colour, u8 letter, u16 *line)
{
    u16 key = frame | ((colour & 15) << 8) | (letter << 12);
    for (u16 k = 0; k < ac_used; k++)
        if (ac_key[k] == key)
        {
            *line = ac_line[k];
            return ac_vram + k * 9;
        }
    bool tab_b = letter == AC_TABLE_B;               // (the player's effect sprites)
    if (!ac_vram || !ac_n || !(tab_b ? level->frames_b_used : level->frames_a_used)[frame])
        return 0;
    test_ac_miss++;
    u16 k;
    if (ac_used < ac_n)
        k = ac_used++;
    else
    {
        k = ac_next;                             // (full: the oldest goes)
        ac_next = ac_next + 1 == ac_n ? 0 : ac_next + 1;
    }
    const u32 *src = tab_b ? level->frames_b + frame * 72
                   : letter ? level->lettered + (letter - 1) * 72 : level->frames_a + frame * 72;
    u8 uses = tab_b ? level->frames_b_slots[frame]
            : letter ? level->lettered_slots[letter - 1] : level->frames_a_slots[frame];
    // the slots it draws with (2 mc0, 3 mc1, 6 its own) -> C64 colours -> slots of a line
    static const u8 SLOT[3] = {2, 3, 6};
    u8 c64[3] = {level->mc0, level->mc1, colour & 15};
    u8 to[16] = {0};
    u16 l = 1;
    if (look == 0 && (to[6] = ac_slot(c64[2])))
    {
        to[2] = SLOT_MC0;                        // (exact: line 3, as the player)
        to[3] = SLOT_MC1;
        l = 3;
    }
    else
    {
        static const u8 order[3] = {1, 0, 2};   // (a tie: the C64's own line first)
        u32 best = 0xFFFFFFFF;
        for (u16 o = 0; o < 3; o++)
        {
            u16 li = order[o];
            u32 e = 0;
            for (u16 i = 0; i < 3; i++)
                if (uses & (1 << i))
                {
                    ac_nearest(li, c64[i]);
                    e += ac_err[li][c64[i]];
                }
            if (e < best)
            {
                best = e;
                l = li;
            }
        }
        for (u16 i = 0; i < 3; i++)
        {
            ac_nearest(l, c64[i]);
            to[SLOT[i]] = ac_near[l][c64[i]];
        }
    }
    // two pixels a byte, through a table (only slots 0, 2, 3 and 6 are drawn: 16 bytes)
    u8 tab[256];                                 // (on the stack: the work RAM is tight)
    static const u8 SL[4] = {0, 2, 3, 6};
    for (u16 hi = 0; hi < 4; hi++)
        for (u16 lo = 0; lo < 4; lo++)
            tab[(SL[hi] << 4) | SL[lo]] = (to[SL[hi]] << 4) | to[SL[lo]];
    u8 *buf = (u8 *)tile_buf;                    // (sent with a copy: free again at once)
    const u8 *in = (const u8 *)src;
    for (u16 i = 0; i < 72 * 4; i++)
        buf[i] = tab[in[i]];
    display_tiles(tile_buf, ac_vram + k * 9, 9, DMA_QUEUE_COPY);
    ac_key[k] = key;
    ac_line[k] = l;
    *line = l;
    return ac_vram + k * 9;
}

// An actor's masks, kept: looking each cell up every frame cost the 68000 ~1400 cycles a
// cell (screen 6's soldiers: half a frame). Looked up again only when its area moves to
// other cells, or a kept one is no longer good (its slot reused, the cell changed), or not
// all could be made yet.

static u16 actor_masks(u16 n, u16 i, s16 x0, s16 y0, s16 x1, s16 y1, u16 *budget)
{
    if (!am[0].cap)
        am_reset();
    ActorMasks *m = &am[i];
    u8 w = (x1 - x0 + 7) >> 3, h = (y1 - y0 + 7) >> 3;
    if (!m->ok || m->x0 != x0 || m->y0 != y0 || m->w != w || m->h != h)
    {
        m->x0 = x0;
        m->y0 = y0;
        m->w = w;
        m->h = h;
        m->n = 0;
        m->ok = TRUE;
        s16 cx0 = x0 >> 3, cy0 = y0 >> 3;
        for (s16 cy = cy0; cy < cy0 + h; cy++)
            for (s16 cx = cx0; cx < cx0 + w; cx++)
            {
                if (cy < 5 || cy > 24 || cx < 0 || cx > 39)
                    continue;
                u16 cell = cy * 40 + cx;
                s16 k = cell_mask(cell, budget);
                if (k < 0)
                {
                    m->ok = !mask_base;                  // (none made yet: try again)
                    continue;
                }
                if (mask_used[k] != 2)
                    continue;
                if (m->n == m->cap)
                {
                    m->ok = FALSE;
                    continue;
                }
                m->cell[m->n] = cell;
                m->e[m->n] = (&plane[0][0])[cell];
                m->k[m->n++] = k;
            }
    }
    for (u16 j = 0; j < m->n && n < 70; j++)
    {
        u16 cell = m->cell[j], k = m->k[j], e = m->e[j];
        if ((&plane[0][0])[cell] != e || mask_entry[k] != e || mask_used[k] != 2)
        {
            m->ok = FALSE;                               // (look again next frame)
            continue;
        }
        mask_stamp[k] = mask_clock;
        u16 line = look == 1 ? (e >> 13) & 3 : 1;
        VDP_setSpriteFull(n, cell_col[cell] * 8, cell_row[cell] * 8 + TOP_BORDER, SPRITE_SIZE(1, 1),
                          TILE_ATTR_FULL(line, TRUE, FALSE, FALSE, mask_base + k), n + 1);
        n++;
    }
    return n;
}

extern void prof(u16 k);
#define PROF(k) prof(k)
bool display_hide_actors;                 // the game's end: Hammerfist and Metalisis alone

// v2: each enemy's body as last drawn (its sprites' tiles in VRAM), for its death: Godot's
// _v2_death works from a picture of how it looked as it died (a.picture())
typedef struct { s16 x, y; u16 t; u8 line; bool mirror; } BodyPart;
typedef struct { s16 x0, y0, x1, y1; u8 n; BodyPart p[3]; } Body;
static Body bodies[MAX_ACTORS];
#define MACHINE_PIECES 4                  // (8 cost up to 3% of the speed in a fight with drones)
#define FLESH_PIECES 8

// a pixel of the body (screen x, y; palette line, colour), or FALSE if the try hit nothing
static bool body_pixel(const Body *b, s16 *x, s16 *y, u8 *line, u8 *colour)
{
    const BodyPart *p = &b->p[b->n > 1 ? random() % b->n : 0];
    u16 px = random() % 24, py = random() % 21;
    u32 rows[8];
    display_read_tile(p->t + (px >> 3) * 3 + (py >> 3), rows);
    u8 c = (rows[py & 7] >> (28 - 4 * (px & 7))) & 15;
    if (!c)
        return FALSE;
    *x = p->x + (p->mirror ? 23 - px : px);
    *y = p->y + py;
    *line = p->line;
    *colour = c;
    return TRUE;
}

// v2: an enemy dying (Godot's _v2_death, blasts.gd): `x0`-`y1` its explosion's box
static void v2_death(Actor *a, Body *b, s16 x0, s16 y0, s16 x1, s16 y1)
{
    u8 kind = actors_v2_death(a);
    if (b->n)
        x0 = b->x0, y0 = b->y0, x1 = b->x1, y1 = b->y1;
    s16 mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
    if (kind == DIES_PEOPLE)
    {
        // blood and flesh: the body torn into chunks of its own pixels, soaked red (gore())
        fx_gore(x0, y0, x1, y1);
        for (u16 k = 0, tries = 0; b->n && k < FLESH_PIECES && tries < 20; tries++)
        {
            s16 x, y;
            u8 line, colour;
            if (!body_pixel(b, &x, &y, &line, &colour))
                continue;
            if (random() & 1)
                line = 3, colour = (random() & 3) ? 11 : 10;    // (fx.c DARK, RED)
            fx_shard(x, y, mx, my, line, colour);
            k++;
        }
        return;
    }
    fx_blast(x0, y0, x1, y1);
    if (kind == DIES_MACHINE)
        // and it breaks up: pieces of it flying (debris.body)
        for (u16 k = 0, tries = 0; b->n && k < MACHINE_PIECES && tries < 20; tries++)
        {
            s16 x, y;
            u8 line, colour;
            if (body_pixel(b, &x, &y, &line, &colour))
            {
                fx_shard(x, y, mx, my, line, colour);
                k++;
            }
        }
    // (creatures' bubbles and gunge: to come; till then they blow up as before)
}
static u16 draw_actors(u16 n, u16 max)
{
    if (display_hide_actors)
        return n;
    u16 budget = 3;                              // (masks made a frame, all the actors together)
    for (u16 o = 0; o < actor_order_n; o++)
    {
        Actor *a = &actors[actor_order[o]];
        if (!a->used)
            continue;
        ActorPiece pc[6];
        PROF(18);
        u16 np = actors_pieces(a, pc, 6);
        PROF(16);
        // v2: an explosion is Godot's fireball (fx.c), not the C64's sprites
        if (look == 1 && a->state >= 0xF4 && a->state <= 0xF7)
        {
            if (!a->blasted && np)
            {
                a->blasted = TRUE;
                s16 x0 = 999, y0 = 999, x1 = -999, y1 = -999;
                for (u16 i = 0; i < np; i++)
                {
                    if (pc[i].x < x0) x0 = pc[i].x;
                    if (pc[i].y < y0) y0 = pc[i].y;
                    if (pc[i].x + 24 > x1) x1 = pc[i].x + 24;
                    if (pc[i].y + 21 > y1) y1 = pc[i].y + 21;
                }
                v2_death(a, &bodies[actor_order[o]], x0, y0, x1, y1);
            }
            bodies[actor_order[o]].n = 0;
            continue;
        }
        // behind the scenery ($9925): its foreground pixels over the pieces in a box, as the
        // player's (one area round them all)
        if (!test_no_masks)
        {
            s16 x0 = 999, y0 = 999, x1 = -999, y1 = -999;
            for (u16 i = 0; i < np; i++)
                if (pc[i].behind)
                {
                    s16 b = pc[i].y + (pc[i].below >= 0 ? 42 : 21);
                    if (pc[i].x < x0) x0 = pc[i].x;
                    if (pc[i].y < y0) y0 = pc[i].y;
                    if (pc[i].x + 24 > x1) x1 = pc[i].x + 24;
                    if (b > y1) y1 = b;
                }
            if (x1 > x0)
                n = actor_masks(n, actor_order[o], x0 & ~7, y0 & ~7, x1, y1, &budget);
            else
                am[actor_order[o]].ok = FALSE;
        }
        PROF(17);
        Body *body = &bodies[actor_order[o]];
        body->n = 0;
        body->x0 = body->y0 = 999;
        body->x1 = body->y1 = -999;
        for (u16 i = 0; i < np && n < max; i++)
        {
            for (u16 h = 0; h < 2 && n < max; h++)
            {
                s16 fr = h ? pc[i].below : pc[i].frame;
                if (fr < 0)
                    continue;
                u16 line;
                u16 t = actor_tiles(fr, pc[i].colour, h ? 0 : pc[i].letter, &line);
                if (!t)
                    continue;
                VDP_setSpriteFull(n, pc[i].x, pc[i].y + h * 21 + TOP_BORDER, SPRITE_SIZE(3, 3),
                                  TILE_ATTR_FULL(line, TRUE, FALSE, pc[i].mirror, t), n + 1);
                n++;
                if (body->n < 3)
                {
                    BodyPart *bp = &body->p[body->n++];
                    bp->x = pc[i].x;
                    bp->y = pc[i].y + h * 21;
                    bp->t = t;
                    bp->line = line;
                    bp->mirror = pc[i].mirror;
                    if (bp->x < body->x0) body->x0 = bp->x;
                    if (bp->y < body->y0) body->y0 = bp->y;
                    if (bp->x + 24 > body->x1) body->x1 = bp->x + 24;
                    if (bp->y + 21 > body->y1) body->y1 = bp->y + 21;
                }
            }
        }
    }
    return n;
}

static void draw_sprites(void)
{
    Player *p = &player;
    u16 n = 0;
    mask_clock++;                                // (the masks' age: once a frame)
    if (look == 1)
        for (u16 i = 0; i < fg_count; i++, n++)
            VDP_setSpriteFull(n, fg[i].x, fg[i].y + TOP_BORDER, SPRITE_SIZE(1, fg[i].h),
                              TILE_ATTR_FULL(fg[i].line, TRUE, FALSE, FALSE, fg[i].tile), n + 1);
    { extern void prof(u16 k); prof(12); }
    n = draw_actors(n, 60);                      // (the C64's actors are in front of the player)
    { extern void prof(u16 k); prof(13); }
    if (p->visible)
    {
        // v2 (Godot's smooth.gd): glide and the in-between
        s16 ax = p->x - 280, ay = p->y - 51;
        u16 top = p->pose, legs = p->pose;
        s16 dx = level->pose_dx[p->pose], dy = level->pose_dy[p->pose];
        if (look == 1)
        {
            smooth_place(&ax, &ay);
            if (tween_now())
            {
                top = prev_pose;
                dx = (level->pose_dx[prev_pose] + dx) >> 1;
                dy = (level->pose_dy[prev_pose] + dy) >> 1;
            }
        }
        if (p->cut < 42)
        {
            // dying ($8167): the figure's rows from `cut` down wiped (rows 0-23 the top
            // sprite's, 24-47 the legs'; tiles column by column)
            top = legs = p->pose;
            memcpy(tile_buf, level->pose_tiles + top * 18 * 8, 18 * 32);
            for (u16 y = p->cut; y < 48; y++)
                for (u16 c = 0; c < 3; c++)
                    tile_buf[((y / 24) * 9 + c * 3 + (y % 24) / 8) * 8 + (y & 7)] = 0;
            display_tiles(tile_buf, PLAYER_TILES, 18, DMA_QUEUE_COPY);
            shown_top = shown_legs = 0xFFFF;
        }
        else
        {
            if (top != shown_top)
            {
                display_tiles(level->pose_tiles + top * 18 * 8, PLAYER_TILES, 9, DMA_QUEUE);
                shown_top = top;
            }
            if (legs != shown_legs)
            {
                display_tiles(level->pose_tiles + (legs * 18 + 9) * 8, PLAYER_TILES + 9, 9, DMA_QUEUE);
                shown_legs = legs;
            }
        }
        PAL_setColor(PAL3_BASE + SLOT_OUTLINE, c64_palette[p->outline_colour]);
        PAL_setColor(PAL3_BASE + SLOT_TOP, c64_palette[p->flash_fill ? 7 : level->pose_top_colour[top]]);
        PAL_setColor(PAL3_BASE + SLOT_LEGS, c64_palette[p->flash_fill ? 7 : level->pose_legs_colour[legs]]);
        s16 sx = ax + (p->facing_left ? -dx : dx);
        s16 sy = ay + dy + TOP_BORDER;
        // behind the scenery ($9925): the scenery's foreground pixels over him (draw_masks)
        bool front = TRUE;
        if (p->behind && !test_no_masks)
        {
            // the 4 x 7 cells from his sprite's top left, kept as the enemies' (actor_masks)
            u16 budget = test_mask_budget ? test_mask_budget : 4;   // (cells made a frame: each costs)
            s16 x0 = (sx >> 3) << 3, y0 = ((sy - TOP_BORDER) >> 3) << 3;
            n = actor_masks(n, AM_PLAYER, x0, y0, x0 + 32, y0 + 56, &budget);
        }
        else
            am[AM_PLAYER].ok = FALSE;
        for (u16 half = 0; half < 2; half++)
        {
            VDP_setSpriteFull(n, sx, sy + half * 24, SPRITE_SIZE(3, 3),
                              TILE_ATTR_FULL(PAL3, front, FALSE, p->facing_left, PLAYER_TILES + half * 9), n + 1);
            n++;
        }
        // the pose's effect sprite (the fist's flash, the uppercut's fist ...), behind him
        // (player_sprite.gd: the in-between shows the top's)
        u8 fxf = level->pose_fx_frame[top];
        if (fxf != 255 && p->cut >= 42)
        {
            u16 line;
            u16 t = actor_tiles(fxf, level->pose_fx_colour[top], AC_TABLE_B, &line);
            s16 fdx = level->pose_fx_dx[top];
            if (t)
            {
                VDP_setSpriteFull(n, sx + (p->facing_left ? -fdx : fdx), sy + level->pose_fx_dy[top],
                                  SPRITE_SIZE(3, 3), TILE_ATTR_FULL(line, TRUE, FALSE, p->facing_left, t), n + 1);
                n++;
            }
        }
    }
    // the shot ($B8C2) or the sparkle where something was struck ($9923)
    // (v2: a shot up into the engine is hidden there, as Godot's stops at its underside)
    if (p->shot_y && !(look == 1 && !p->shot_effect && arcs_hides(p->shot_x - 280 + 12, p->shot_y - 51 + 10)))
    {
        const u32 *tiles = NULL;
        u8 colour = 7;
        bool flip = FALSE;
        if (p->shot_effect)
        {
            // (v2: Godot draws its own blasts and stars instead, fx.c; not a panel's glint)
            if (look == 1 && p->shot_effect != 7)
                ;
            else if (player_effect_frame && level->frames_a_used[player_effect_frame])
            {
                tiles = level->frames_a + player_effect_frame * 72;
                colour = player_effect_colour;
            }
        }
        else
        {
            u8 f = SHOT_FRAMES[p->shot_dir < 6 ? p->shot_dir : 0];
            if (level->frames_b_used[f])
                tiles = level->frames_b + f * 72;
            flip = (p->shot_dir & 1) == 0;
        }
        if (tiles)
        {
            if (tiles != shown_shot)
            {
                display_tiles(tiles, SHOT_TILES, 9, DMA_QUEUE);
                shown_shot = tiles;
            }
            PAL_setColor(PAL3_BASE + SLOT_SPRITE, c64_palette[colour & 15]);
            VDP_setSpriteFull(n, p->shot_x - 280, p->shot_y - 51 + TOP_BORDER, SPRITE_SIZE(3, 3),
                              TILE_ATTR_FULL(PAL3, TRUE, FALSE, flip, SHOT_TILES), n + 1);
            n++;
        }
    }
    if (look == 1 && !test_no_fx)
    {
        PROF(12);
        n = lights_draw(n, 80);                 // (after the player's: under him)
        PROF(19);
        n = water_draw(n, 80);
        PROF(20);
        n = marks_draw(n, 80);
        PROF(21);
        n = arcs_draw(n, 80);
        PROF(22);
        n = fx_draw(n, 80);
        PROF(23);
    }
    if (n == 0)   // the list must hold at least one sprite: one off screen
        VDP_setSpriteFull(n++, -32, -32, SPRITE_SIZE(1, 1), 0, 1);
    VDP_setSpriteLink(n - 1, 0);
    VDP_updateSprites(n, DMA_QUEUE);
    if (DMA_getQueueSize() > test_dma_qmax)
        test_dma_qmax = DMA_getQueueSize();
    if (DMA_getQueueTransferSize() > test_dma_bmax)
        test_dma_bmax = DMA_getQueueTransferSize();
}

void display_init(void)
{
    VDP_setScreenWidth320();
    VDP_setBackgroundColor(0);
    // plane B and the window (neither used) onto plane A's map: frees VRAM for the
    // effects' sprites (SGDK moves its font up, over which they go too)
    VDP_setBGBAddress(VDP_BG_A);
    VDP_setWindowAddress(VDP_BG_A);
    fx_init();
    arcs_init();
    arcs_load();
    lights_load();
    VDP_setVerticalScroll(BG_A, -TOP_BORDER);
    VDP_setVerticalScroll(BG_B, -TOP_BORDER);
}

// test: the scenery plane in VRAM against its copy in RAM (after the blank: the rows sent)
volatile u16 test_plane_bad;
void display_check_plane(void)
{
    for (u16 row = 0; row < 25; row++)
    {
        *(vu32 *)VDP_CTRL_PORT = VDP_READ_VRAM_ADDR((u32)(VDP_BG_A + (row << planeWidthSft) * 2));
        for (u16 c = 0; c < 40; c++)
            if (*(vu16 *)VDP_DATA_PORT != plane[row][c])
                test_plane_bad++;
    }
}

// The level's end screen ($1FDC): sprites off, the play area black, the closing lines'
// characters (the status charset at $2000, hires) typed into it; the status bar stays.
// Their tiles take the cached characters' room (the status bar's tiles made again there
// first); palette line 3 (the player's and enemies', unused now) holds black and the
// lines' colours.
bool display_end;
#define END_TILES 256                       // (the high scores' lines in their colours)
static u16 end_vram, end_used, end_key[END_TILES], end_max;
static u8 end_slot[16], end_slots;

void display_end_begin(void)
{
    display_end = TRUE;
    // (C64 look: the cached characters' room. v2: the enemies' and the masks', unused now;
    // the cached characters' room also holds tiles the v2 status bar shows)
    end_vram = look ? end_base : C64_CACHE;
    end_max = look ? end_room : C64_CACHE_SIZE;
    if (end_max > END_TILES)
        end_max = END_TILES;
    if (look)
        cache_used = V2_END - v2_cache_base;      // (nothing else takes tiles now)
    else
    {
        memset(cache, 0, sizeof(cache));
        cache_used = C64_CACHE_SIZE;
    }
    end_used = 0;
    memset(end_slot, 0, sizeof(end_slot));
    end_slots = 2;
    PAL_setColor(PAL3_BASE + 1, 0x000);           // slot 1: black (0 shows through)
    for (u16 y = 0; y < 8; y++)
        tile_buf[y] = 0x11111111;
    display_tiles(tile_buf, end_vram, 1, DMA_QUEUE_COPY);
    end_key[end_used++] = 0xFFFF;
    for (u16 i = 200; i < 1000; i++)
        put_entry(i, TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, end_vram));
}

void display_end_char(u16 cell, u8 code, u8 colour)
{
    if (cell < 200 || cell >= 1000)
        return;
    u16 key = code | (colour & 15) << 8, k;
    for (k = 0; k < end_used && end_key[k] != key; k++)
        ;
    if (k == end_used)
    {
        if (end_used >= end_max)
            return;
        u8 c = colour & 15;
        if (!end_slot[c] && end_slots < 16)
        {
            end_slot[c] = end_slots++;
            PAL_setColor(PAL3_BASE + end_slot[c], c64_palette[c]);
        }
        u32 on = end_slot[c] ? end_slot[c] : 1;
        const u8 *cs = level_image() + 0x2000 + code * 8;
        for (u16 y = 0; y < 8; y++)
        {
            u32 row = 0;
            for (u16 x = 0; x < 8; x++)
                row = (row << 4) | ((cs[y] >> (7 - x)) & 1 ? on : 1);
            tile_buf[y] = row;
        }
        display_tiles(tile_buf, end_vram + k, 1, DMA_QUEUE_COPY);
        end_key[end_used++] = key;
    }
    put_entry(cell, TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, end_vram + k));
}

// a cell of the end screen black (a space, or a letter rubbed out)
void display_end_blank(u16 cell)
{
    if (cell >= 200 && cell < 1000)
        put_entry(cell, TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, end_vram));
}

// The title's page (title.c) after display_end_begin: its tiles' C64 colours turned into
// the end screen's palette slots (black: slot 1), loaded after its own tiles
static u16 page_base;
void display_title_page(const TitlePage *pg)
{
    u16 n = pg->tile_count;
    if (end_used + n > end_max)
        n = end_max - end_used;
    page_base = end_vram + end_used;
    for (u16 i = 0; i < n; i++)
    {
        const u32 *src = pg->tiles + i * 8;
        for (u16 y = 0; y < 8; y++)
        {
            u32 v = src[y], out = 0;
            for (u16 x = 0; x < 8; x++)
            {
                u8 c = (v >> (28 - 4 * x)) & 15;
                if (c && !end_slot[c] && end_slots < 16)
                {
                    end_slot[c] = end_slots++;
                    PAL_setColor(PAL3_BASE + end_slot[c], c64_palette[c]);
                }
                out = (out << 4) | (c ? (end_slot[c] ? end_slot[c] : 1) : 1);
            }
            tile_buf[(i % 40) * 8 + y] = out;
        }
        if (i % 40 == 39 || i == n - 1)
            display_tiles(tile_buf, page_base + i - i % 40, i % 40 + 1, DMA_QUEUE_COPY);
        end_key[end_used++] = 0xFFFE;            // (no character's)
    }
}

// a cell of the title's page as it shows (`e`: the page's map entry; 0xFFFF black)
void display_title_cell(u16 cell, u16 e)
{
    if (e == 0xFFFF)
        display_end_blank(cell);
    else if (cell >= 200 && cell < 1000)
        put_entry(cell, TILE_ATTR_FULL(PAL3, TRUE, (e >> 12) & 1, (e >> 11) & 1, page_base + (e & 0x7FF)));
}

void display_update(void)
{
    if (display_end)
    {
        draw_status(FALSE);
        VDP_setSpriteFull(0, -32, -32, SPRITE_SIZE(1, 1), 0, 0);
        VDP_updateSprites(1, DMA_QUEUE);
        return;
    }
    PAL_setColor(PAL3_BASE + SLOT_MC0, c64_palette[level->mc0]);
    PAL_setColor(PAL3_BASE + SLOT_MC1, c64_palette[level->mc1]);
    if (look == 1 && !test_no_fx)
    {
        extern void prof(u16 k);
        prof(15);
        if (broken_count)
            v2_smashed();
        arcs_tick();
        prof(8);
        displays_tick();
        prof(9);
    }
    broken_count = 0;
    broken_batches = 0;
    draw_dirty();
    { extern void prof(u16 k); prof(11); }
    draw_sprites();
    { extern void prof(u16 k); prof(12); }
}

// v2: the effects' sparks, smoke and fires moved on a step (fx.c). Only memory, nothing the
// blank sends: main.c runs it while the last picture waits to be sent, time the 68000
// otherwise sat idle (50-75 lines a frame), not in the drawing after. (What the drawing
// starts, a smash's or the wrecked engine's, so first moves the next frame: shown a frame
// later, the same path.)
void display_fx_tick(void)
{
    if (!display_end && look == 1 && !test_no_fx)
        fx_tick();
}

// v2: one pixel of the screen as shown (colour index, palette line), for pieces flying off
u8 display_v2_pixel(s16 x, s16 y, u8 *line)
{
    if (x < 0 || x >= 320 || y < 40 || y >= 200)
        return 0;
    u16 cell = (y >> 3) * 40 + (x >> 3);
    u16 e = (&plane[0][0])[cell];
    u8 ch, co;
    state_get_char(cell, &ch, &co);
    *line = (e >> 13) & 3;
    return entry_pixel(e, ch, co, x & 7, y & 7);
}

// v2: a pixel of a picture or animation tile's map entry (its palette line too)
// a scratch buffer of 40 tiles, free between calls (marks.c borrows it)
u32 *display_scratch(void) { return tile_buf; }

// a tile's pixels read back from VRAM (8 rows)
void display_read_tile(u16 index, u32 *rows)
{
    SYS_disableInts();                           // (nothing else may move the VDP's address)
    VDP_setAutoInc(2);
    *(vu32 *)VDP_CTRL_PORT = VDP_READ_VRAM_ADDR((u32)index * 32);
    for (u16 y = 0; y < 8; y++)
        rows[y] = *(vu32 *)VDP_DATA_PORT;
    SYS_enableInts();
}

// v2: a picture cell's 8 rows of pixels (an entry display_picture_entry gave), flips done
void display_entry_rows(u16 e, u32 *rows)
{
    const ScreenLooks *s = &screens[screen];
    u16 idx = e & 0x7FF;
    const u32 *src = NULL;
    if (idx >= IMG_TILES && idx < v2_var_base)
        src = s->v2->tileset->tiles + (idx - IMG_TILES) * 8;
    else if (idx >= v2_var_base && idx < v2_cache_base)
        src = s->v2tiles->tiles + (idx - v2_var_base) * 8;
    for (u16 y = 0; y < 8; y++)
    {
        u32 v = src ? src[(e & 0x1000) ? 7 - y : y] : 0;
        if (e & 0x0800)                              // flipped: the row's nibbles reversed
        {
            u32 r = 0;
            for (u16 x = 0; x < 8; x++, v >>= 4)
                r = (r << 4) | (v & 15);
            v = r;
        }
        rows[y] = v;
    }
}

u8 display_entry_pixel(u16 e, u16 x, u16 y, u8 *line)
{
    *line = (e >> 13) & 3;
    return entry_pixel(e, 0, 0, x, y);
}

// v2: the picture's map entry of a cell showing it now (its own tile there, nothing over
// it), or 0
u16 display_picture_entry(u16 cell)
{
    if (look != 1 || cell < 200)
        return 0;
    u16 ti = tile_of_cell(cell);
    if (cell_over[cell] || map_tiles[ti] != screens[screen].v2tiles->base[ti])
        return 0;
    u16 e = v2_map[cell], idx = e & 0x7FF;
    return idx >= IMG_TILES && idx < v2_cache_base ? e : 0;
}

// v2: n tiles of VRAM of this screen's own (from the cached characters' room), or 0
volatile u16 test_vram_free, test_vram_refused;
static u16 test_vram_free_now(void) { return V2_END - v2_cache_base - cache_used; }

u16 display_alloc_tiles(u16 n)
{
    test_vram_free = V2_END - v2_cache_base - cache_used;
    if (look != 1 || cache_used + n > V2_END - v2_cache_base)
    {
        test_vram_refused += n;
        return 0;
    }
    u16 t = v2_cache_base + cache_used;
    cache_used += n;
    return t;
}

// v2: a cell of the picture shows this map entry instead (while its map tile is the
// picture's own); while a whole screen is drawn, it is put on screen with the rest
void display_set_picture_entry(u16 cell, u16 e)
{
    v2_map[cell] = e;
    if (new_tiles != DMA)
        put_entry(cell, entry_at(cell, tile_of_cell(cell)));
}

// v2: a wrecked engine's cells (captured from Godot) in place of the picture's
void display_wreck(const Engine *e)
{
    if (!e || look != 1 || cache_used + e->tile_count > V2_END - v2_cache_base)
        return;
    u16 base = v2_cache_base + cache_used;
    cache_used += e->tile_count;
    display_tiles(e->tiles, base, e->tile_count, new_tiles == DMA ? DMA : DMA_QUEUE_COPY);
    for (u16 i = 0; i < e->cell_count; i++)
    {
        u16 cell = e->cells[i * 2];
        v2_map[cell] = 0x8000 | (e->cells[i * 2 + 1] + base);
        if (new_tiles != DMA)                  // (a whole screen being drawn puts them itself)
            put_entry(cell, entry_at(cell, tile_of_cell(cell)));
    }
}

// the player's sparkle (player.c's show_effect): v2 draws Godot's blasts instead
void display_effect(u8 kind, s16 ex, s16 ey)
{
    if (look == 1 && !(kind != 1 && arcs_hides(ex - 280 + 12, ey - 51 + 10)))
        fx_effect(kind, ex, ey);
}
