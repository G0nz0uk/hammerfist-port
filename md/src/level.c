// A level's memory image and live state: level_state.gd's gameplay, function by function
// (level 1 addresses in comments). What is drawn is kept as characters (cell_char /
// cell_colour) for display.c; changed cells are marked dirty.
#include "level.h"
#include "actors.h"
#include "sound.h"
#include "status.h"
#include "player.h"

const LevelData *level;
u16 screen;
WallList walls[4];
u16 state_clock;
u8 entrance;
u8 ending;
static u8 first_door, end_door;           // $99, $9A
u8 level_first_door(void) { return first_door; }
static u16 door_clock;
static u16 lift_clock;                    // $13BA
#define SPEED_DOORS 5

u16 map_tiles[50];
u8 cell_char[1000], cell_colour[1000];
u8 cell_over[1000];
u8 cell_dirty[1000];
u16 dirty_count;
bool screen_new;

// --- the level's 64 KB memory image ---
// The image is in ROM. The game writes to a few parts of it (switches, doors, object
// records, ...); a page (256 bytes) that is written to is copied into RAM first, and from
// then on read from there. 24 pages (6 KB): level 1 writes to 19 in all.
// (mem_byte and mem_word are in level.h, inline: called as functions they cost the
// 68000 more than the reads)
const u8 *mem_image;
const u8 *level_image(void) { return mem_image; }   // the level's memory as loaded (no changes)
u8 mem_page_slot[256];                    // 0xFF = still in ROM
u8 mem_pages[RAM_PAGES][256];
static u16 pages_used;
#define image mem_image
#define page_slot mem_page_slot
#define pages mem_pages

static u16 ls_screen = 0xFFFF, ls_start[4], ls_lo, ls_hi;   // list_start's
static u8 group_ver[64];                    // goes up when its group byte ($02C0-$02FF) is written

void mem_put(u16 a, u8 v)
{
    if ((u16)(a - 0x02C0) < 0x40)
        group_ver[a - 0x02C0]++;
    if (a >= ls_lo && a <= ls_hi && (v == 0xFF || mem_byte(a) == 0xFF))
        ls_screen = 0xFFFF;                     // (list_start: look again)
    u8 s = page_slot[a >> 8];
    if (s == 0xFF)
    {
        if (pages_used >= RAM_PAGES)
            SYS_die("level memory: out of RAM pages");
        s = pages_used++;
        memcpy(pages[s], image + (a & 0xFF00), 256);
        page_slot[a >> 8] = s;
    }
    pages[s][a & 0xFF] = v;
}

// --- switches, walls, destroyed groups ---

static u16 lookup(const u16 *from, const u16 *to, u16 n, u16 a)
{
    s16 lo = 0, hi = (s16)n - 1;
    while (lo <= hi)
    {
        s16 mid = (lo + hi) >> 1;
        if (from[mid] == a)
            return to[mid];
        if (from[mid] < a)
            lo = mid + 1;
        else
            hi = mid - 1;
    }
    return a;
}
u16 AT(u16 a) { return lookup(level->at_from, level->at_to, level->at_count, a); }
u16 l1_routine(u16 a) { return lookup(level->rt_from, level->rt_to, level->rt_count, a); }

bool level_switch_on(u8 i)
{
    return mem_byte(0x1200 + i) != 0;
}

bool level_solid(u8 flags)
{
    return (flags & 0x3F) == 0 || !level_switch_on(flags & 0x3F);
}

// (each kind's list for this screen found by walking the lists of every screen before it:
// on screen 6, done each frame a door moves, it cost half a frame; so kept, and forgotten
// when a byte from the first list up to the end of this screen's becomes or stops being an
// end marker ($FF, the only value the walk looks for): mem_put)

static u16 list_walk(u16 kind, u16 n)
{
    u16 a = level->walls[kind];
    for (u16 s = 0; s < n; s++)
    {
        while (mem_byte(a) != 0xFF)
            a += 4;
        a++;
    }
    return a;
}

static u16 list_start(u16 kind, u16 n)
{
    if (n != screen)
        return list_walk(kind, n);
    if (ls_screen != screen)
    {
        ls_lo = 0xFFFF;
        ls_hi = 0;
        for (u16 k = 0; k < 4; k++)
        {
            u16 a = ls_start[k] = list_walk(k, screen);
            while (mem_byte(a) != 0xFF)
                a += 4;
            if (level->walls[k] < ls_lo)
                ls_lo = level->walls[k];
            if (a > ls_hi)
                ls_hi = a;                       // (this screen's last end marker)
        }
        ls_screen = screen;
    }
    return ls_start[kind];
}

u16 walls_version;

void level_refresh_walls(void)
{
    walls_version++;
    for (u16 k = 0; k < 4; k++)
    {
        u16 a = list_start(k, screen);
        WallList *l = &walls[k];
        l->n = 0;
        while (mem_byte(a) != 0xFF && l->n < MAX_WALLS)
        {
            Wall *w = &l->e[l->n++];
            w->a = mem_byte(a);
            w->b = mem_byte(a + 1);
            w->c = mem_byte(a + 2);
            w->flags = mem_byte(a + 3);
            w->addr = a;
            a += 4;
        }
    }
}

static u8 group(u8 i) { return mem_byte(0x02C0 + (i & 0x3F)); }
static void set_group(u8 i, u8 v) { mem_put(0x02C0 + (i & 0x3F), v); }
u8 level_group(u8 i) { return group(i); }
void level_set_group(u8 i, u8 v) { set_group(i, v); }

// --- the screen's characters ---

u16 dirty_list[800];

static void mark(u16 cell)
{
    if (!cell_dirty[cell] && dirty_count < 800)
    {
        cell_dirty[cell] = 1;
        dirty_list[dirty_count++] = cell;
    }
}

// A map tile changes: only its number is kept; display.c redraws the tile's 16 cells
// (cells with a door's or lift's character over them keep it).
u8 tile_dirty[50];
u8 tile_over[50];
u8 tile_list[50];
u16 tile_count;
// tiles changed by something being smashed (for the v2 look's pieces and fire): place, old tile
u8 broken_ti[50];
u16 broken_old[50];
u16 broken_count;
u8 broken_batch[50];
u8 broken_batches;
static bool breaking;

static void put_tile(u16 col, u16 row, u16 tile)
{
    u16 i = row * 10 + col;
    if (map_tiles[i] == tile)
        return;
    if (breaking && broken_count < 50)
    {
        broken_batch[broken_count] = broken_batches;
        broken_ti[broken_count] = i;
        broken_old[broken_count++] = map_tiles[i];
    }
    map_tiles[i] = tile;
    if (!tile_dirty[i])
    {
        tile_dirty[i] = 1;
        tile_list[tile_count++] = i;
    }
}

// _char_at: a door's or lift's character, or the map's
void state_get_char(u16 cell, u8 *ch, u8 *col)
{
    if (cell < 200)
    {
        *ch = 0;
        *col = 0;
        return;
    }
    if (cell_over[cell])
    {
        *ch = cell_char[cell];
        *col = cell_colour[cell];
        return;
    }
    u16 row = cell_row[cell] - 5, c = cell_col[cell];   // (tables: a division costs ~1000 cycles)
    u16 tile = map_tiles[(row >> 2) * 10 + (c >> 2)];
    u16 at = tile * 16 + (row & 3) * 4 + (c & 3);
    *ch = level->tile_chars[at];
    *col = level->tile_colours[at];
}

static void set_char(u16 cell, u8 ch, u8 col)
{
    if (cell >= 1000)
        return;
    if (cell_over[cell] && cell_char[cell] == ch && cell_colour[cell] == col)
        return;
    if (cell >= 200)
        tile_over[((cell_row[cell] - 5) >> 2) * 10 + (cell_col[cell] >> 2)] = 1;
    cell_over[cell] = 1;
    cell_char[cell] = ch;
    cell_colour[cell] = col;
    mark(cell);
}

// $6D0A and the like: 9 cells of a row given colours from a table (keeping each cell's
// multicolour bit), as level_state.gd paint_row (level 2's tank)
void state_paint_row(u16 row, u16 col, u16 src)
{
    for (u16 k = 0; k < 9; k++)
    {
        u16 cell = row * 40 + col + k;
        u8 ch, co;
        state_get_char(cell, &ch, &co);
        set_char(cell, ch, (co & 8) | mem_byte(src + k));
    }
}

static u8 group_of(const Override *o)
{
    return o->flag - mem_byte(level->ovl_flagbase + screen);
}

// Map tiles of destroyed groups (the screen draw at $C68A does the same).
static void draw_overrides(void)
{
    const ScreenInfo *s = &level->screen_info[screen];
    for (u16 i = 0; i < s->ovl_count; i++)
    {
        const Override *o = &level->overrides[s->ovl_first + i];
        if (mem_byte(0x0100 + o->flag))
            put_tile(o->col, o->row, o->tile);
    }
}

static u16 destroy_group(u8 g)
{
    const ScreenInfo *s = &level->screen_info[screen];
    u16 fresh = 0;
    set_group(g, 0);
    for (u16 i = 0; i < s->ovl_count; i++)
    {
        const Override *o = &level->overrides[s->ovl_first + i];
        if (group_of(o) == g)
        {
            if (mem_byte(0x0100 + o->flag) == 0)
                fresh++;
            mem_put(0x0100 + o->flag, 0xFF);
        }
    }
    breaking = TRUE;
    u16 before = broken_count;
    draw_overrides();
    if (broken_count != before && broken_batches < 255)
        broken_batches++;
    breaking = FALSE;
    return fresh;
}

// $A0AF
static void groups_enter(void)
{
    const ScreenInfo *s = &level->screen_info[screen];
    for (u16 i = 0; i < 64; i++)
        set_group(i, 0xE0);
    for (u16 i = 0; i < s->ovl_count; i++)
    {
        const Override *o = &level->overrides[s->ovl_first + i];
        if (mem_byte(0x0100 + o->flag))
            set_group(group_of(o) & 0x3F, 0);
    }
}

// --- tile animations ---

#define MAX_ANIMS 24
// (an animation the full checks below left waiting is passed over at once while its group
// byte hasn't been written (ver) and, if it waits out a step, its delay (hold) isn't up: the full
// checks for 19 of them cost a tenth of a frame)
enum { WAIT_NO, WAIT_GROUP, WAIT_DELAY };
typedef struct { const Anim *a; s16 cur; u16 timer; u8 hold, wait, ver; } AnimState;
static AnimState anims[MAX_ANIMS];
static u16 anim_n;

static void anims_enter(void)
{
    anim_n = 0;
    for (u16 i = 0; i < level->anim_count && anim_n < MAX_ANIMS; i++)
        if (level->anims[i].screen == screen)
        {
            anims[anim_n].a = &level->anims[i];
            anims[anim_n].cur = -1;
            anims[anim_n].timer = state_clock;
            anims[anim_n].wait = WAIT_NO;
            anim_n++;
        }
}

// $C5AA
static bool anim_next(AnimState *s)
{
    const AnimStep *st = level->anim_steps + s->a->first;
    if (st[s->cur].flags & STEP_LAST)
    {
        u8 link = s->a->link;
        if ((link & 0x80) && group(link & 0x3F) == 0)
        {
            s->cur = -1;
            return FALSE;
        }
        s->cur = 0;
        return TRUE;
    }
    s->cur++;
    return TRUE;
}

volatile u16 test_anim_full, test_anim_step;   // test: animations fully checked, stepped
static void anims_tick(void)
{
    for (u16 i = 0; i < anim_n; i++)
    {
        AnimState *s = &anims[i];
        u8 link = s->a->link;
        u8 ver = group_ver[link & 0x3F];
        if (s->wait && s->ver == ver
            && (s->wait == WAIT_GROUP || ((state_clock - s->timer) & 0xFF) < s->hold))
            continue;
        s->wait = WAIT_GROUP;
        s->ver = ver;
        test_anim_full++;
        const AnimStep *steps = level->anim_steps + s->a->first;
        if ((link & 0x40) && (group(link & 0x3F) & 0xC0) == 0)
            continue;
        u16 hold;
        if (s->cur < 0)
        {
            if ((link & 0x80) && group(link & 0x3F) == 0)
                continue;
            s->cur = 0;
            hold = (state_clock - s->timer) & 0xFF;
        }
        else
        {
            hold = steps[s->cur].delay;
            if (((state_clock - s->timer) & 0xFF) < hold)
            {
                s->wait = WAIT_DELAY;
                s->hold = hold;
                continue;
            }
            if (!anim_next(s))
            {
                s->wait = WAIT_NO;              // (anim_next read a group: look again)
                continue;
            }
        }
        s->wait = WAIT_NO;
        while (steps[s->cur].delay == 0)
        {
            if (steps[s->cur].flags & STEP_LAST)
                break;
            if (!anim_next(s))
                break;
        }
        const AnimStep *st = &steps[s->cur];
        if (st->delay == 0)
            continue;
        u8 cell = s->a->cell;
        put_tile(cell / 5, cell % 5, st->tile);
        test_anim_step++;
        s->timer = s->timer + hold;
        if ((st->flags & STEP_FLAG40) && link)
            set_group(link & 0x3F, (s->cur + 1) | (group(link & 0x3F) & 0xE0));
    }
}

// --- doors ---

static u8 door_state_rw(u8 i, s16 v)
{
    u16 a = 0x1240 + first_door + i;
    if (v >= 0)
        mem_put(a, v);
    return mem_byte(a);
}

u8 state_door_state(u8 i) { return door_state_rw(i, -1); }

bool state_door_open(u8 i)
{
    return (door_state_rw(i, -1) & 0x1F) == mem_byte(0x1260 + first_door + i);
}

void state_door_timer(u8 i)
{
    mem_put(0x1280 + first_door + i, (state_clock & 0xFF) ? (state_clock & 0xFF) : 0xFF);
}

// $87A2
void state_open_door(u8 i)
{
    u8 s = door_state_rw(i, -1);
    if ((s & 0x1F) == 0 && (s & 0x40) == 0)
        sound_effect(SFX_DOOR);
    door_state_rw(i, (s & 0x1F) | 0x60);
}

// $87B6
void state_close_door(u8 i)
{
    u8 s = door_state_rw(i, -1);
    u8 f = s & 0x1F;
    if (f != 0 && f == mem_byte(0x1260 + first_door + i))
    {
        if (f >= 4)
            sound_effect(SFX_DOOR);
        door_state_rw(i, f | 0xA0);
    }
}

// $BFE1
static void doors_enter(void)
{
    const Tables *t = &level->t;
    u16 x = 0;
    while (x < t->door_count && mem_byte(t->doors + x * 8) < screen)
        x++;
    first_door = x;
    while (x < t->door_count && mem_byte(t->doors + x * 8) == screen)
    {
        u8 type = mem_byte(t->doors + x * 8 + 1);
        mem_put(0x1260 + x, mem_byte(t->door_frames + type));
        mem_put(0x1240 + x, mem_byte(0x1240 + x) | 0x20);
        x++;
    }
    end_door = x;
}

static bool doorway_busy(u16 x)
{
    u16 e = level->t.doors + x * 8;
    u8 off = mem_byte(e + 6);
    if (off == 0xFF)
        return FALSE;
    u16 w = list_start(1, screen) + off;
    s16 x0 = mem_byte(w);
    s16 x1 = x0 + 2;
    s16 y0 = mem_byte(w + 1);
    s16 y1 = (mem_byte(w + 2) + 8) & 0xFF;
    Rect p = player_probe_box(player_current_probe());
    s16 px0 = (p.x0 - 256) >> 1;
    s16 px1 = (p.x1 - 256) >> 1;
    if (px1 >= x0 && px0 < x1 && p.y1 >= y0 && p.y0 < y1)
        return TRUE;
    for (u16 i = 0; i < MAX_ACTORS; i++)        // (an enemy in the doorway too)
    {
        const Actor *a = &actors[i];
        if (a->used && a->bottom >= y0 && a->top < y1 && a->left < x1 * 2 + 256 && a->right >= x0 * 2 + 256)
            return TRUE;
    }
    return FALSE;
}

// $B5E4
static void doors_move(void)
{
    for (u16 x = first_door; x < end_door; x++)
    {
        u8 s = mem_byte(0x1240 + x);
        u8 mode = s & 0xC0;
        if (mode == 0x80)
        {
            if (doorway_busy(x))
            {
                u8 timer = (mem_byte(0x1280 + x) + 0x32) & 0xFF;
                mem_put(0x1280 + x, timer ? timer : 0xFF);
                mem_put(0x1240 + x, (s & 0x1F) | 0x60);
                continue;
            }
            u8 f = s & 0x1F;
            if (f == 0)
                mem_put(0x1240 + x, 0);
            else
            {
                f--;
                if (f == 0)
                    mem_put(0x1280 + x, 0);
                mem_put(0x1240 + x, f | 0xA0);
            }
        }
        else if (mode == 0x40)
        {
            u8 f = s & 0x1F;
            if (f != mem_byte(0x1260 + x))
                mem_put(0x1240 + x, (f + 1) | 0x60);
        }
    }
}

// $B899
static void doors_auto_close(void)
{
    for (u16 x = first_door; x < end_door; x++)
    {
        u8 timer = mem_byte(0x1280 + x);
        if (timer && (mem_byte(0x1240 + x) & 0xC0) == 0x40 && ((state_clock - timer) & 0xFF) >= 0x96)
            state_close_door(x - first_door);
    }
}

// $B707
static void doors_redraw(void)
{
    const Tables *t = &level->t;
    bool changed = FALSE;
    for (u16 x = first_door; x < end_door; x++)
    {
        u8 s = mem_byte(0x1240 + x);
        if ((s & 0x20) == 0)
            continue;
        mem_put(0x1240 + x, s & 0xDF);
        u16 e = t->doors + x * 8;
        u8 type = mem_byte(e + 1);
        u8 ch = mem_byte(e + 2);
        u8 colour = mem_byte(e + 3);
        s16 cell = mem_word(e + 4) - 0x0400 - 1;
        u8 rows = mem_byte(0x1260 + x);
        u8 frame = s & 0x1F;
        u8 v = ((6 - frame) * 8) & 0xFF;
        u8 offs[2] = {mem_byte(e + 6), mem_byte(e + 7)};
        u8 kinds[2] = {1, 0};
        for (u16 k = 0; k < 2; k++)
            if (offs[k] != 0xFF)
            {
                u16 w = list_start(kinds[k], screen) + offs[k];
                u8 nv = mem_byte(w + 1) + v;
                mem_put(w + 2, nv);
                // (the live wall list: just this entry, if it's where it should be; reading
                // all the screen's walls again each frame a door moves cost ~55 lines)
                WallList *l = &walls[kinds[k]];
                u16 i = offs[k] >> 2;
                if (!(offs[k] & 3) && i < l->n && l->e[i].addr == w)
                    l->e[i].c = nv;
                else
                    changed = TRUE;
            }
        walls_version++;
        u8 width = mem_byte(t->door_widths + type);
        s16 src = -1;
        if (type == 3 || type == 6 || type == 8 || type == 11)
            src = ch + width * frame;
        for (u16 r = 0; r < rows; r++)
        {
            u16 remaining = rows - r;
            if (frame >= remaining)
            {
                if (type < 2)
                {
                    u8 c0, col0;
                    state_get_char(cell, &c0, &col0);
                    set_char(cell + 1, c0, col0);
                }
                else
                    for (u16 k = 0; k < width; k++)
                    {
                        u8 c0, col0;
                        state_get_char(cell + 1 + k, &c0, &col0);
                        set_char(cell + 1 + k, 0, col0);
                    }
            }
            else
                for (u16 k = 0; k < width; k++)
                {
                    u8 code = ch;
                    if (src >= 0)
                    {
                        code = mem_byte(t->door_chars + src);
                        src++;
                    }
                    set_char(cell + 1 + k, code, colour);
                }
            cell += 40;
        }
    }
    if (changed)
        level_refresh_walls();
}

// --- lifts ($6BAA, 17 bytes each) ---

static u16 lift_list[16];
static u16 lift_n;

static void lifts_of_screen(void)
{
    lift_n = 0;
    for (u16 x = 0; x < level->t.lifts_end && lift_n < 16; x += 0x11)
        if (mem_byte(level->t.lifts + x) == screen)
            lift_list[lift_n++] = level->t.lifts + x;
}

// $B2BD: the lift's 4 rows; returns the cell under it
static u16 lift_draw(u16 e)
{
    const Tables *t = &level->t;
    u16 w = t->lift_width;
    u8 pos = mem_byte(e + 6);
    s16 cell = (pos >> 1) * 40 + mem_word(e + 8) - 0x0400;
    u16 src = (pos & 1) ? 4 * w : 0;
    for (u16 r = 0; r < 4; r++)
    {
        if (cell >= 1000)
            break;
        if (cell >= 200)
            for (u16 k = 0; k < w; k++)
                set_char(cell + k, mem_byte(t->lift_chars + src + k), mem_byte(t->lift_colours + src + k));
        src += w;
        cell += 40;
    }
    return cell;
}

// $B24B
static void lifts_enter(void)
{
    const Tables *t = &level->t;
    lift_clock = state_clock;
    lifts_of_screen();
    for (u16 i = 0; i < lift_n; i++)
    {
        u16 e = lift_list[i];
        u16 cell = lift_draw(e);
        u16 p = mem_byte(e + 6) & 0xFE;
        while (p + 2 < mem_byte(e + 2) && cell < 0x400)
        {
            p += 2;
            for (u16 k = 0; k < t->lift_width; k++)
                set_char(cell + k, mem_byte(t->shaft_chars + k), mem_byte(t->shaft_colours + k));
            cell += 40;
        }
    }
}

// $7FFE: bit 0 when the player stands on the lift's floor, bit 1 on another floor
static u8 on_lift(u16 e)
{
    u16 addrs[MAX_WALLS];
    u16 n = player_floors_under(addrs, MAX_WALLS);
    u8 on = 0;
    for (u16 i = 0; i < n; i++)
    {
        if (addrs[i] == mem_word(e + 10))
            on |= 1;
        else if (addrs[i] != level->t.lift_floor_skip)
            on |= 2;
    }
    return on;
}

// $9A31
void state_lifts_flip_start(void)
{
    for (u16 i = 0; i < lift_n; i++)
        if (on_lift(lift_list[i]) & 1)
            mem_put(lift_list[i] + 16, 0xFF);
}

static bool under_lift(u16 e)
{
    u16 f = mem_word(e + 10);
    Rect b = player_body_box();
    return b.x1 >= mem_byte(f) && b.x0 < mem_byte(f + 2) && b.y1 >= mem_byte(f + 1) && b.y0 < mem_byte(f + 1);
}

// $B349
static void lifts_tick(void)
{
    if (((state_clock - lift_clock) & 0xFF) < 4)
        return;
    lift_clock = state_clock;
    bool moved = FALSE;
    for (u16 i = 0; i < lift_n; i++)
    {
        u16 e = lift_list[i];
        u8 on = on_lift(e);
        u8 dir = mem_byte(e + 7);
        bool flipping = player.action == ACT_FLIP;
        if (flipping && ((on & 1) || mem_byte(e + 16)))
        {
            mem_put(e + 16, 0xFF);
            dir |= 0x80;
        }
        else
        {
            if (!flipping)
                mem_put(e + 16, 0);
            if (on == 3)
                dir |= 0x80;
            else if (on == 1)
                dir = player.morph >= 1 ? 0x80 : player.character;
            else
                dir &= 0x7F;
        }
        mem_put(e + 7, dir);
        if (dir & 0x80)
            continue;
        u8 pos = mem_byte(e + 6);
        bool down = dir == 0;
        if (dir != 0)
        {
            if (pos <= mem_byte(e + 1))
                dir = 0;
            else if (on == 1)
            {
                if (!player_ceiling_above(4))
                    pos--;
            }
            else if (under_lift(e))
            {
                dir = 0;
                down = TRUE;
            }
            else
                pos--;
        }
        if (down)
        {
            if (pos < mem_byte(e + 2))
                pos++;
            else
                dir = 1;
        }
        mem_put(e + 6, pos);
        mem_put(e + 7, dir);
        // $B442: the lift's lines follow it, and so does the player standing on it
        u8 y = (pos * 4 + 0x3A) & 0xFF;
        mem_put(mem_word(e + 10) + 1, y);
        mem_put(mem_word(e + 12) + 1, y);
        mem_put(mem_word(e + 14) + 1, y);
        if (on == 1)
            player.y = (y - 0x2A) & 0xFF;
        lift_draw(e);
        moved = TRUE;
    }
    if (moved)
        level_refresh_walls();
}

// --- screens ---

// $69C1: what the level resets when it starts.
void level_start(const LevelData *data, const u8 *memory)
{
    const Tables *t = &data->t;
    level = data;
    image = memory;
    memset(page_slot, 0xFF, sizeof(page_slot));
    pages_used = 0;
    for (u16 i = 0; i < 64; i++)
        group_ver[i]++;
    ls_screen = 0xFFFF;
    state_clock = 0;
    door_clock = 0;
    ending = 0;
    level_final = 0;
    for (u16 i = 0; i < 0x70; i++)
        mem_put(0x0100 + i, 0);              // destroyed groups
    for (u16 i = 0; i < 0x20; i++)
    {
        mem_put(0x1240 + i, 0);              // doors
        mem_put(0x1260 + i, 0);
        mem_put(0x1280 + i, 0);
    }
    for (u16 x = 0; x < t->lifts_end; x += 0x11)
    {
        mem_put(t->lifts + 6 + x, mem_byte(t->lifts + 4 + x));
        mem_put(t->lifts + 7 + x, mem_byte(t->lifts + 5 + x));
    }
    for (u16 i = 0; i < 0x40; i++)
        mem_put(0x1200 + i, 0);              // switches
    for (u16 i = 0; i < 4; i++)
        mem_put(AT(0xBC30) + i, 0);          // level flags ($BC30 in level 1)
    for (u16 x = 0; x < t->breakables_end; x += 4)
        mem_put(t->breakables + 1 + x, mem_byte(t->breakables + x) & 0x3F);
    for (u16 x = 0; x < mem_byte(t->object_count); x += 3)
    {
        u16 rec = mem_word(t->objects + x);
        for (u16 k = 0; k < 3; k++)
            mem_put(rec + 11 + k, mem_byte(rec + 7 + k));
        mem_put(rec + 14, mem_byte(rec + 10) & 3);
        u8 flags = mem_byte(rec);
        mem_put(rec, (flags & 0xC7) | ((flags & 0x04) ? 0x08 : 0));
        mem_put(rec + 0x1C, 0);
    }
    for (u16 x = 0; x < t->triggers_end; x += 7)
        mem_put(mem_word(t->triggers + 2 + x), mem_byte(t->triggers + 4 + x));
    for (u16 i = 0; i < 8; i++)
        mem_put(0x0194 + i, 0);              // progress counters
}

// Level 3's $79F8: arriving by some entrances, a lift is waiting there for the player
// (table $7A3A: entrance, direction, position, lift entry)
static void lifts_at_entrance(void)
{
    for (u16 x = 0; x < 0x28; x += 5)
    {
        u16 e = 0x7A3A + x;
        if (entrance != mem_byte(e))
            continue;
        u16 lift = mem_word(e + 3);
        mem_put(lift + 7, mem_byte(e + 1));
        mem_put(lift + 6, mem_byte(e + 2));
        mem_put(mem_word(lift + 10) + 1, (mem_byte(e + 2) * 4 + 0x3A) & 0xFF);
    }
}

// $B170: a jet whose tile animation has just fired (its group's low bits) burns a player
// standing under it (table $B1B6: group, then half-x from and to), throwing them away from
// its middle
static void jet(u16 x)
{
    u8 g = mem_byte(0xB1B6 + x);
    if ((group(g) & 0x1F) == 0)
        return;
    set_group(g, group(g) & 0xE0);
    u8 lo = mem_byte(0xB1BA + x), hi = mem_byte(0xB1BE + x);
    u8 px = ((player.x - 256) >> 1) & 0xFF;
    if (px < lo || px >= hi || player.hit_steps)
        return;
    player_scorched(((lo + hi) >> 1) < px ? 1 : 0, 8);
}

// $7AC9: screen 7's jets (table $7B11: group, half-x from, to, and the line the player
// must be above); crouching ducks them; Metalisis is changed into Hammerfist
static void jet_screen7(u16 x)
{
    u8 g = mem_byte(0x7B11 + x);
    if ((group(g) & 0x1F) == 0)
        return;
    set_group(g, group(g) & 0xE0);
    u8 px = ((player.x - 256) >> 1) & 0xFF;
    if (px < mem_byte(0x7B15 + x) || px >= mem_byte(0x7B19 + x))
        return;
    if (player.y >= mem_byte(0x7B1D + x) || player.hit_steps || player.action == ACT_CROUCH)
        return;
    player_scorched((player.hit_dir ^ 1) & 1, 8);
    if (player.character == METALISIS)
        player_force_morph();
}

static void level3_update(void)
{
    switch (level->screen_info[screen].on_update)
    {
    case 0x7A72:
        jet(0);
        break;
    case 0x7A77:
        jet(1);
        jet(2);
        break;
    case 0x7A81:
        jet(3);
        break;
    case 0x7A86:
    {
        // screen 7: lift 6 is held at its top while group 0 stands; lifts 7 and 8 reach
        // higher as switches $20, $21 and $1F come on
        u16 l6 = level->t.lifts + 6 * 0x11;
        if (group(0) & 0xE0)
        {
            mem_put(l6 + 7, 0x81);
            mem_put(l6 + 2, mem_byte(l6 + 1));
        }
        else
            mem_put(l6 + 2, 0x2C);
        mem_put(level->t.lifts + 7 * 0x11 + 1, level_switch_on(0x20) ? 0x12 : 0x22);
        u8 top = 0x2A;
        if (level_switch_on(0x21))
            top = level_switch_on(0x1F) ? 0x04 : 0x1A;
        mem_put(level->t.lifts + 8 * 0x11 + 1, top);
        for (s16 x = 3; x >= 0; x--)
            jet_screen7(x);
        break;
    }
    }
}

// level 4: screen 3's lift, the end

static void start_ending(void);
static void level4_update(void)
{
    switch (level->screen_info[screen].on_update)
    {
    case 0x7D0E:
        // screen 3: left of $226 the lift waits at the top for a player above line $78,
        // at the bottom otherwise
        if (player.x < 0x226)
        {
            u16 l = level->t.lifts;
            bool up = player.y < 0x78;
            u8 pos = mem_byte(l + (up ? 1 : 2));
            mem_put(l + 7, up ? 0x81 : 0x80);
            if (mem_byte(l + 6) != pos)
            {
                mem_put(l + 6, pos);
                u8 y = (pos * 4 + 0x3A) & 0xFF;
                mem_put(0x6EE2, y);
                mem_put(0x6E22, y);
                level_refresh_walls();
            }
        }
        break;
    case 0x7D3F:
        // screen 7: the four switches $23-$26 together set $28; switch $27 finishes the
        // boss ($A158), and then the energy machine takes the player away
        if (level_switch_on(0x23) && level_switch_on(0x24) && level_switch_on(0x25) && level_switch_on(0x26))
            mem_put(0x1228, 0xFF);
        if (level_switch_on(0x27) && ending == 0)
        {
            start_ending();
            mem_put(0x7301, 0x40);
            level_refresh_walls();
        }
        // the closing explosions start over until the player is at the energy machine;
        // there the game is won ($13DD) and the explosions run out
        if (ending >= 0x10 && level_final == 0)
        {
            if (player.charging)
                level_final = 1;
            else
                ending = 1;
        }
        break;
    }
    if (level_final)
        // $887C: the player stands still at the machine while the explosions run out
        // (then main.c: Hammerfist and Metalisis part, $A0DD, and the closing text)
        player.visible = ((state_clock >> 2) & 1) == 0;
}

static void on_enter(void)
{
    const ScreenInfo *s = &level->screen_info[screen];
    if (level->number == 2 && s->on_enter == 0x76BF)
    {
        // screen 3's tank: swimming up into it (entrance 11) it fills behind the player,
        // otherwise it is full
        if (entrance == 0x0B)
        {
            mem_put(L2_TANK, 0);
            mem_put(L2_TANK_MODE, 1);
        }
        else
        {
            mem_put(L2_TANK, 0x4B);
            mem_put(L2_TANK_MODE, 0);
            for (u16 r = 0; r < 11; r++)
                for (u16 k = 0; k < 9; k++)
                {
                    u16 cell = (14 + r) * 40 + 2 + k;
                    u8 ch, co;
                    state_get_char(cell, &ch, &co);
                    set_char(cell, ch, 0x0E);
                }
        }
        return;
    }
    if (level->number == 3)
    {
        if (s->on_enter == 0x7A62)
        {
            if (mem_byte(0x013D) == 0)
                door_state_rw(0, door_state_rw(0, -1) & 0xDF);
        }
        else if (s->on_enter == 0x79F3)
        {
            mem_put(level->t.lifts + 6 * 0x11 + 2, 0x2C);
            lifts_at_entrance();
        }
        else if (s->on_enter == 0x79F8)
            lifts_at_entrance();
        return;
    }
    if (level->number != 1)
        return;
    if (s->on_enter == 0x7F40)
    {
        if ((mem_byte(0x0140) & mem_byte(0x0141)) == 0)
            door_state_rw(1, door_state_rw(1, -1) & 0xDF);
    }
    else if (s->on_enter == 0x7F53)
        set_group(1, (state_door_open(4) && !level_switch_on(8)) ? 0xE0 : 0);
}

void level_enter_screen(u16 n)
{
    screen = n;
    memset(cell_over, 0, sizeof(cell_over));
    memset(tile_over, 0, sizeof(tile_over));
    memset(cell_dirty, 0, sizeof(cell_dirty));
    dirty_count = 0;
    memset(tile_dirty, 0, sizeof(tile_dirty));
    tile_count = 0;
    const ScreenInfo *s = &level->screen_info[screen];
    memcpy(map_tiles, s->tiles, sizeof(map_tiles));
    level_refresh_walls();
    draw_overrides();
    groups_enter();
    anims_enter();
    doors_enter();
    on_enter();
    lifts_enter();
    level_refresh_walls();
    // the whole screen is drawn anew
    memset(cell_dirty, 0, sizeof(cell_dirty));
    dirty_count = 0;
    memset(tile_dirty, 0, sizeof(tile_dirty));
    tile_count = 0;
    screen_new = TRUE;
}

static void start_ending(void)
{
    // $A19A: the actors go, the music stops and the sound is switched to effects ($13B3 =
    // $80) for the closing explosions (actors.c blast) and their siren
    for (u16 i = 0; i < MAX_ACTORS; i++)
        if (actors[i].used)
            actors[i].state = 0xFF;
    ending = 1;
    sound_music(0xFFFF);
    sound_forced_effects = TRUE;
}

void level_start_ending(void) { if (!ending) start_ending(); }   // (tests)

// $8852: the last explosion has gone off, or ($AFF5) the player left by an exit while the
// level was ending (main.c then shows the level's end)
bool level_over;                  // $13DB / $3E
u8 level_final;                   // level 4's $13DD: the game is won, the player beams away
void level_finish(void)
{
    level_over = TRUE;
}

// $7F70 etc.: level 1's screen update routines
static void on_update(void)
{
    if (level->number == 2)
    {
        // screen 7: the end monster is done for once switch $22 is set ($9809)
        if (level->screen_info[screen].on_update == 0x76FC && level_switch_on(0x22) && ending == 0)
            start_ending();
        return;
    }
    if (level->number == 3)
    {
        level3_update();
        return;
    }
    if (level->number == 4)
    {
        level4_update();
        return;
    }
    if (level->number != 1)
        return;
    s16 hx = (player.x - 256) >> 1;
    bool busy = player.action == ACT_ENTER || player.action == ACT_LEAVE;
    switch (level->screen_info[screen].on_update)
    {
    case 0x7F70:
        // screen 0: the door on the right opens once the capsules are gone ($BC30)
        if (hx >= 0x87)
        {
            if (mem_byte(0xBC30))
            {
                state_open_door(0);
                mem_put(0x1280 + first_door, 0);
            }
        }
        else
            state_close_door(0);
        break;
    case 0x7F89:
        if (busy || mem_byte(0x1280 + first_door))
            return;
        if (player.y >= 0xA0 && hx >= 0x32 && hx < 0x47)
        {
            if (mem_byte(0xBC31))
                state_open_door(0);
        }
        else
            state_close_door(0);
        break;
    case 0x7FB6:
        if (busy)
            return;
        if (player.y < 0x70 && hx < 0x44)
            state_open_door(0);
        else
            state_close_door(0);
        break;
    case 0x7FD5:
        // screen 7: the last door stays open; switch 8 ends the level ($A19A)
        if (state_door_open(4) && !level_switch_on(8))
        {
            mem_put(0x1280 + first_door + 4, 0);
            set_group(1, 0xE0);
        }
        if (level_switch_on(8) && ending == 0)
            start_ending();
        break;
    }
}

void level_tick(void)
{
    extern void prof(u16 k);
    prof(1);
    state_clock++;
    anims_tick();
    prof(24);
    door_clock++;
    if (door_clock >= SPEED_DOORS)
    {
        door_clock = 0;
        doors_move();
    }
    lifts_tick();
    prof(25);
    on_update();
    prof(26);
    doors_auto_close();
    doors_redraw();
    prof(27);
}

// $9925
bool level_behind(s16 hx, s16 y)
{
    for (u16 i = level->box_first[screen]; i < level->box_first[screen + 1]; i++)
    {
        const ScreenBox *b = &level->boxes[i];
        if (hx >= b->x0 && hx < b->x1 && y >= b->y0 && y < b->y1)
            return TRUE;
    }
    return FALSE;
}

const Zone *level_zone_at(s16 px, s16 py, bool doors, bool leave)
{
    s16 hx = px < 256 ? 0 : (px - 256) >> 1;
    for (u16 i = level->zone_first[screen]; i < level->zone_first[screen + 1]; i++)
    {
        const Zone *z = &level->zones[i];
        bool door = (z->type & 0x80) != 0;
        if (door != (doors || leave))
            continue;
        if (hx >= z->x0 && hx < z->x1 && py >= z->y0 && py < z->y1)
            return z;
    }
    return NULL;
}

// --- breakable objects and progress ---

// $B0FA
static void add_progress(u8 amount)
{
    const Tables *t = &level->t;
    u8 old = mem_byte(0x0194 + screen);
    u16 now16 = old + amount;
    u8 now = now16 > 0xFF ? 0xFF : now16;
    mem_put(0x0194 + screen, now);
    for (u16 x = 0; x < t->triggers_end; x += 7)
    {
        u16 e = t->triggers + x;
        if (mem_byte(e) != screen)
            continue;
        u8 at = mem_byte(e + 1);
        if (now >= at && old < at)
        {
            mem_put(mem_word(e + 2), mem_byte(e + 5));
            if (mem_byte(e + 6) < 0x80)
                status_message(MSG_SECURITY_BREACHED, 0x29);     // $B145
        }
    }
    level_refresh_walls();
}

// $B1C2
static bool breakable(u8 x, u8 code)
{
    const Tables *t = &level->t;
    u16 b = t->breakables + x;
    u16 info = t->break_info + x;
    if ((code & mem_byte(b) & 0xC0) == 0)
        return FALSE;
    u8 needs = mem_byte(b + 2);
    if (needs < 0x80 && !level_switch_on(needs))
    {
        player_show_effect(0x0A, mem_byte(info + 2) * 2 + 256, mem_byte(info + 3));
        return TRUE;
    }
    s16 at_x = mem_byte(info + 2) * 2 + 256;
    s16 at_y = mem_byte(info + 3);
    s16 hp = mem_byte(b + 1) - (code & 0x3F);
    if (hp > 0)
    {
        mem_put(b + 1, hp);
        player_show_effect(0x0A, at_x, at_y);
        sound_effect(SFX_HURT);
        return TRUE;
    }
    mem_put(b + 1, 0);
    player_show_effect(1, at_x, at_y);
    sound_effect(SFX_BREAK);
    mem_put(0x1200 + mem_byte(info + 1), 0xFF);
    destroy_group(mem_byte(info));
    player_add_score((mem_byte(b + 3) >> 4) * 100);
    add_progress((mem_byte(b + 3) & 0x0F) * 2);
    level_refresh_walls();
    return TRUE;
}

// $9771 (level 3's $93E1 too): blows add up until the door bursts open
static bool strong_door(u16 a, u8 arg, u8 code)
{
    u16 counter = mem_word(a + 1);
    s16 at_x = mem_byte(a + 0x1F) | (mem_byte(a + 0x23) << 8);
    s16 at_y = mem_byte(a + 0x27);
    u8 hits = mem_byte(counter);
    if (hits < mem_byte(a + 4))
    {
        if (code & 0x80)
            return FALSE;
        mem_put(counter, hits + (code & 0x3F));
        player_show_effect(0x0E, at_x, at_y);
        return TRUE;
    }
    u16 x = first_door + arg;
    mem_put(0x1240 + x, mem_byte(0x1260 + x) | 0x20);
    player_show_effect(1, at_x, at_y);
    sound_effect(SFX_SIREN);
    return TRUE;
}

// $803F..$804B: an attack probe hit wall entry `addr`: run the screen's handler for it.
bool state_hit_entry(u16 addr, u8 code)
{
    const ScreenInfo *s = &level->screen_info[screen];
    for (u16 i = 0; i < s->hnd_count; i++)
    {
        const Handler *h = &level->handlers[s->hnd_first + i];
        if (h->key0 != addr && h->key1 != addr)
            continue;
        switch (h->kind)
        {
        case HK_BREAKABLE:
            return breakable(h->arg, code);
        case HK_KICK_DOOR:
            if ((code & 0x80) == 0)
            {
                state_open_door(h->arg);
                state_door_timer(h->arg);
            }
            return FALSE;
        case HK_OPEN_DOOR:
            state_open_door(h->arg);
            state_door_timer(h->arg);
            return FALSE;
        case HK_STRONG_DOOR:
            return strong_door(h->addr, h->arg, code);
        case HK_TANK:
            // level 2 $8E5A: full, it opens the screen's second door; otherwise it starts
            // filling
            if (mem_byte(L2_TANK) >= 0x4B)
            {
                state_open_door(1);
                state_door_timer(1);
            }
            else
                mem_put(L2_TANK_MODE, 1);
            return FALSE;
        default:
            return FALSE;
        }
    }
    return FALSE;
}

// $A8B1: a panel under the player
bool state_use_panel(s16 px, s16 py)
{
    s16 hx = (px - 256) >> 1;
    for (u16 i = 0; i < level->panel_count; i++)
    {
        const Panel *p = &level->panels[i];
        if (p->screen != screen || hx < p->x0 || hx >= p->x1 || py < p->y0 || py >= p->y1)
            continue;
        if (p->action & 0x80)
        {
            player.charging = TRUE;           // $A904: the energy machine
            return FALSE;
        }
        if (destroy_group(p->action))
        {
            sound_effect(SFX_BREAK);
            add_progress(p->param);
            if (screen == 0)
                mem_put(0x1240, mem_byte(0x1240) | 0x20);
            return TRUE;
        }
        sound_effect(SFX_THUD);
        return FALSE;
    }
    return FALSE;
}

// $90C2: a terminal opens its door
bool state_terminal_door(u8 param)
{
    u8 d = param & 0x3F;
    if (level->number == 1 && first_door + d == 0x13 && (mem_byte(0x0140) & mem_byte(0x0141)) == 0)
        return TRUE;
    if (level->number == 3 && first_door + d == 3 && mem_byte(0x013D) == 0)
        return FALSE;
    if (level->number == 2 && first_door + d == 1)
    {
        // $8751: screen 3's terminal drains the tank; its door opens once it is empty.
        // With no water surface about, every actor blows up instead.
        mem_put(L2_TANK_MODE, 2);
        if (!actors_slot_busy(1))
        {
            actors_blow_up_all();
            return TRUE;
        }
        if (mem_byte(L2_TANK))
            return TRUE;
    }
    state_door_timer(d);
    state_open_door(d);
    return TRUE;
}

#ifdef BENCH
void level_bench(u16 *out)
{
    u32 f0 = vtimer;
    for (u16 i = 0; i < 100; i++) { state_clock++; anims_tick(); }
    u32 f1 = vtimer;
    for (u16 i = 0; i < 100; i++) doors_move();
    u32 f2 = vtimer;
    for (u16 i = 0; i < 100; i++) { lifts_tick(); on_update(); }
    u32 f3 = vtimer;
    for (u16 i = 0; i < 100; i++) { doors_auto_close(); doors_redraw(); }
    u32 f4 = vtimer;
    for (u16 i = 0; i < 100; i++) put_tile(i % 10, 2, 66 + (i & 3));
    u32 f5 = vtimer;
    out[0] = f1 - f0; out[1] = f2 - f1; out[2] = f3 - f2; out[3] = f4 - f3; out[4] = f5 - f4;
}
#endif

// test (main.c test_wreck, as Godot's --wreck-all): every group on the screen smashed
void level_smash(u8 x)
{
    breakable(x, 0xFF);                 // one blow of 63 (Godot's --smash hits 8 times; past
                                        // the first, each bursts it again)
}

void level_wreck_all(void)
{
    for (u8 g = 0; g < 8; g++)
        destroy_group(g);
}

// for actors.c
void level_add_progress(u8 amount) { add_progress(amount); }
