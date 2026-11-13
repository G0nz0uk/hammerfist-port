// Enemies and objects, as Godot's actors.gd rebuilds them from the C64's actor code (level
// 1 addresses in the comments and constants). Up to 4 actors at once ($12DE-$1340),
// spawned from the screen's object records in the level's memory image: each names an
// init routine (bytes 1-2), an AI routine run every frame (3-4), a hitbox (5-6) and an
// animation list ($16-$17). Coordinates are the player's.
#include "actors.h"
#include "levels.h"
#include "level.h"
#include "player.h"
#include "rng.h"
#include "sound.h"
#include "display.h"

Actor actors[MAX_ACTORS];
u8 actor_order[MAX_ACTORS], actor_order_n;
bool actors_last_hit_from_left;
bool actors_enabled = TRUE;            // tests can switch spawning off

#define MAX_SLOTS 8
#define SPRITE_BUDGET 5
typedef struct { s8 actor; u16 rec; u8 delay; u8 param; u16 time; } Slot;
static Slot slots[MAX_SLOTS + 1];         // (the last: the closing explosions')
static u8 slot_n;
static u16 clock;                       // $3A/$3B
static u16 here;

// level 1's tables ($AA3F pose, explosions, pickups), at their places in this level (AT)
static const u16 EXPLODE_L1[4] = {0xAAD3, 0xAB03, 0xAAC1, 0xAAB8};
#define EXPLODE(i) AT(EXPLODE_L1[i])
#define PICKUP_ANIM AT(0xAAF4)
#define PICKUP_BOX AT(0xA557)
static const u16 ITEM_COLOURS_L1[2] = {0xA547, 0xA54F};
#define ITEM_COLOURS(i) AT(ITEM_COLOURS_L1[i])
#define PICKUP_POSE AT(0xAA3F)

static u8 rnd8(void) { return rng_randi() & 0xFF; }        // $C0D3 (Godot: PlayRng)

// --- the actor's own ($ABA6 box, $1517, $A9C8) ---

static void update_box(Actor *a)
{
    // (the hitbox's 5 bytes kept with the actor: read again when it changes)
    u16 h = a->hitbox;
    if (a->hb_at != h)
    {
        for (u16 i = 0; i < 5; i++)
            a->hb[i] = mem_byte(h + i);
        a->hb_at = h;
    }
    s16 t = a->y + (s8)a->hb[0], b = a->y + (s8)a->hb[1];
    a->top = t < 0 ? 0 : (t > 255 ? 255 : t);
    a->bottom = b < 0 ? 0 : (b > 255 ? 255 : b);
    bool mirror = (a->facing & 1) && !(a->flags & 0x80);
    s16 l = (s8)a->hb[2], r = (s8)a->hb[3];
    if (mirror)
    {
        s16 w = a->hb[4];
        s16 nl = w - r;
        r = w - l;
        l = nl;
    }
    a->left = a->x + l;
    a->right = a->x + r;
}

static s16 half(s16 v)
{
    s16 h = (v - 256) >> 1;
    return h < 0 ? 0 : (h > 255 ? 255 : h);
}

static void reset_to_start(Actor *a)
{
    u16 r = a->rec;
    mem_put(r + 11, mem_byte(r + 7));
    mem_put(r + 12, mem_byte(r + 8));
    mem_put(r + 13, mem_byte(r + 9));
    mem_put(r + 14, mem_byte(r + 10) & 3);
    a->x = mem_word(r + 11);
    a->y = mem_byte(r + 13);
    a->facing = mem_byte(r + 14);
}

static void write_back(Actor *a)
{
    u16 r = a->rec;
    mem_put(r, a->flags & 0xCF);
    mem_put(r + 11, a->x & 0xFF);
    mem_put(r + 12, a->x >> 8);
    mem_put(r + 13, a->y);
    mem_put(r + 14, a->facing);
    mem_put(r + 28, a->deaths);
}

// mem_word is little-endian as the C64 (level.c)
static void actor_from_record(Actor *a, u8 i, u8 slot, u16 r)
{
    memset(a, 0, sizeof(*a));
    a->used = TRUE;
    a->index = i;
    a->slot = slot;
    a->rec = r;
    a->flags = mem_byte(r);
    if (a->flags & 0x40)
        reset_to_start(a);
    a->init_routine = mem_word(r + 1);
    a->ai_routine = mem_word(r + 3);
    a->hitbox = mem_word(r + 5);
    a->start_x = mem_word(r + 7);
    a->start_y = mem_byte(r + 9);
    a->x = mem_word(r + 11);
    a->y = mem_byte(r + 13);
    a->facing = mem_byte(r + 14);
    a->size = mem_byte(r + 15);
    a->xmin = mem_word(r + 16);
    a->xmax = mem_word(r + 18);
    a->ymin = mem_byte(r + 20);
    a->ymax = mem_byte(r + 21);
    a->hp = mem_byte(r + 24);
    a->item = mem_byte(r + 25);
    a->knock_length = mem_byte(r + 26);
    a->max_deaths = mem_byte(r + 27) & 0x7F;
    a->deaths = mem_byte(r + 28);
    a->anim = mem_word(r + 0x16);
    a->anim_time = clock;
}

// --- shared routines ---

// $AD9D: 0 not yet due, 1 moved on, 2 moved on and wrapped to the first entry
static u8 animate(Actor *a)
{
    u16 e = a->anim + a->anim_i;
    u8 length = mem_byte(e + 2) & 0x7F;
    u8 elapsed = (clock - a->anim_time) & 0xFF;
    if (elapsed < length)
        return 0;
    a->anim_time = clock - (elapsed - length);
    u8 next = a->anim_i + 3;
    if (mem_byte(e + 2) & 0x80)
        next = 0;
    a->anim_i = next;
    return next == 0 ? 2 : 1;
}

static void set_anim(Actor *a, u16 list)               // $A993
{
    a->anim = list;
    a->anim_i = 0;
    a->anim_time = clock;
}

static void reverse_x(Actor *a)                        // $AA0B
{
    a->vx = -a->vx;
    a->facing = a->vx < 0 ? 0 : 1;
}

static void reverse_y(Actor *a) { a->vy = -a->vy; }    // $A9FF

// $1431: a wall line inside the box's width
// (the screen's live wall lists, level.c's: as Godot's LevelState.refresh_walls)
static bool hits_wall(Actor *a, u16 kind)
{
    s16 l = half(a->left), r = half(a->right);
    const WallList *list = &walls[kind];
    for (u16 i = 0; i < list->n; i++)
    {
        const Wall *w = &list->e[i];
        if (l < w->a && w->a <= r && a->bottom >= w->b && a->top < w->c && level_solid(w->flags))
            return TRUE;
    }
    return FALSE;
}

// $1483: a floor or ceiling line inside the box (its address, or 0)
static u16 hits_line(Actor *a, u16 kind)
{
    s16 l = half(a->left), r = half(a->right);
    const WallList *list = &walls[kind];
    for (u16 i = 0; i < list->n; i++)
    {
        const Wall *f = &list->e[i];
        if (r >= f->a && l < f->c && a->bottom >= f->b && a->top < f->b && level_solid(f->flags))
            return f->addr;
    }
    return 0;
}

// $B05A: move by the velocity, bouncing off walls, floors and the record's limits
static void move(Actor *a)
{
    s16 ox = a->x, oy = a->y;
    a->y = (a->y + a->vy) & 0xFF;
    a->x += a->vx;
    update_box(a);
    if (a->vx > 0)
    {
        if (hits_wall(a, WALL_RIGHT) || a->x > a->xmax)
        {
            a->x = ox;
            update_box(a);
            reverse_x(a);
        }
    }
    else if (a->vx < 0)
    {
        if (hits_wall(a, WALL_LEFT) || a->x < a->xmin)
        {
            a->x = ox;
            update_box(a);
            reverse_x(a);
        }
    }
    if (a->vy > 0)
    {
        if (hits_line(a, WALL_FLOOR) || a->y >= a->ymax)
        {
            a->y = oy;
            update_box(a);
            reverse_y(a);
        }
    }
    else if (a->vy < 0)
    {
        if (hits_line(a, WALL_CEILING) || a->y < a->ymin)
        {
            a->y = oy;
            update_box(a);
            reverse_y(a);
        }
    }
}

static bool overlaps(Actor *a, Rect b)
{
    return b.y1 >= a->top && b.y0 < a->bottom && b.x1 >= a->left && b.x0 < a->right;
}

// the player's box (current probe): taken once a tick (nothing in it moves the player)
static Rect pbox;
static bool pbox_ok;
static Rect player_box(void)
{
    if (!pbox_ok)
        return player_probe_box(player_current_probe());
    return pbox;
}

static bool touches_player(Actor *a)                    // $9732
{
    update_box(a);
    return overlaps(a, player_box());
}

static s16 player_dx(Actor *a)                          // $7DC8 / $B5C7
{
    update_box(a);
    Rect b = player_box();
    return (a->left + a->right) - (b.x0 + b.x1);
}

static void draw_actor(Actor *a)
{
    update_box(a);
    a->flash = a->hit_time;                     // (drawn after this: the count before it goes down)
    if (a->hit_time > 0)
        a->hit_time--;
}

// --- spawning ($87D3, $A38F, $A920) ---

void actors_enter_screen(u16 n)                         // $A0F3
{
    here = n;
    memset(actors, 0, sizeof(actors));
    actor_order_n = 0;
    slot_n = 0;
    for (u16 i = lv->object_first[n]; i < lv->object_first[n + 1] && slot_n < MAX_SLOTS; i++)
    {
        Slot *s = &slots[slot_n++];
        s->actor = -1;
        s->rec = lv->objects[i].rec;
        s->delay = mem_byte(s->rec + 0x1D);
        s->param = lv->objects[i].param;
        s->time = clock;
        if ((mem_byte(s->rec) & 0x08) == 0)
            s->time -= 0x8000;                  // not a respawn: due at once
    }
}

static bool run_init(Actor *a);
static s8 level2_init(Actor *a), level3_init(Actor *a), level4_init(Actor *a);
typedef struct { bool ok, place, must; u8 vx, vy; } SpeedSetup;
static SpeedSetup speed_setup(u16 r);
static s16 player_column(void);
static bool shelf_full(s16 col);
static bool crate_init(Actor *a, s16 col);

static void order_add(u8 i) { actor_order[actor_order_n++] = i; }

static void order_remove(u8 i)
{
    for (u16 k = 0; k < actor_order_n; k++)
        if (actor_order[k] == i)
        {
            for (; k + 1 < actor_order_n; k++)
                actor_order[k] = actor_order[k + 1];
            actor_order_n--;
            return;
        }
}

// $8804: while the level ends, every 8 frames an explosion goes off at the next place in the
// level's table ($7CC1 / $7CCB in level 1: x / 2, y), with the siren ($9807: the screen's
// flash clock, not drawn); after the last one ($0B in level 1) the level is over
#define BLAST_COUNT level->blast_count
#define BLAST_REC level->blast_rec
#define BLAST_X level->blast_x
#define BLAST_Y level->blast_y
static u16 blast_time = (u16)-8;           // $13BE

static void blast(void)
{
    s16 free = -1;
    for (u16 i = 0; i < MAX_ACTORS; i++)
        if (!actors[i].used)
        {
            free = i;
            break;
        }
    if (free < 0)
        return;
    u8 n = ending;
    if (n >= BLAST_COUNT)
    {
        level_finish();
        return;
    }
    if ((u16)(clock - blast_time) < 8)
        return;
    blast_time = clock;
    sound_effect(SFX_SIREN);
    // (its own slot, past the screen objects')
    Slot *sl = &slots[MAX_SLOTS];
    sl->actor = free; sl->rec = BLAST_REC; sl->delay = 0xFF; sl->param = 0; sl->time = clock;
    Actor *a = &actors[free];
    actor_from_record(a, free, MAX_SLOTS, BLAST_REC);
    a->x = mem_byte(BLAST_X + n) * 2 + 256;
    a->y = mem_byte(BLAST_Y + n);
    a->deaths = 0;
    a->state = 0xF0;
    ending = n + 1;
    order_add(free);
}

static void spawn(void)
{
    if (!actors_enabled || level_over)
        return;
    if (ending)
    {
        blast();
        return;
    }
    u16 used = 0;
    for (u16 i = 0; i < MAX_ACTORS; i++)
        if (actors[i].used)
            used += actors[i].size & 0x0F;
    if (used >= 4)
        return;
    s16 free = -1;
    for (u16 i = 0; i < MAX_ACTORS; i++)
        if (!actors[i].used)
        {
            free = i;
            break;
        }
    if (free < 0)
        return;
    for (u16 k = 0; k < slot_n; k++)
    {
        Slot *s = &slots[k];
        if (s->actor >= 0 || s->delay == 0xFF)
            continue;
        if (s->delay != 0)
        {
            u16 waited = (u16)(clock - s->time) >> 3;
            if ((waited > 0xFF ? 0xFF : waited) < s->delay)
                continue;
        }
        u16 rec = s->rec;
        if ((mem_byte(rec + 15) & 0x0F) + used >= SPRITE_BUDGET)
            continue;
        if ((mem_byte(rec) & 9) == 9)
        {
            s->delay = 0xFF;
            continue;
        }
        if (mem_byte(rec + 28) >= mem_byte(rec + 27))   // (its deaths: as the record has them)
        {
            s->delay = 0xFF;
            continue;
        }
        // a crate whose shelf is empty: given up before the record is read (it was every
        // frame: a quarter of one), with the one thing reading it changes: its position
        // reset to its start ($40)
        u16 init = l1_routine(mem_word(rec + 1));
        s16 col = -2;
        if ((init == 0x8744 || init == 0x875C) && !speed_setup(mem_word(rec + 1)).ok)
        {
            col = init == 0x8744 ? player_column() : rnd8() & 7;
            if (!shelf_full(col))
            {
                if (mem_byte(rec) & 0x40)           // (what reading the record does)
                    for (u16 i = 0; i < 4; i++)
                        mem_put(rec + 11 + i, mem_byte(rec + 7 + i) & (i == 3 ? 3 : 0xFF));
                continue;
            }
        }
        Actor *a = &actors[free];
        actor_from_record(a, free, k, rec);
        s->actor = free;
        if (col != -2 ? !crate_init(a, col) : !run_init(a))
        {
            a->used = FALSE;
            s->actor = -1;
            continue;
        }
        a->flags &= ~0x08;
        order_add(free);
        return;
    }
}

static void remove_actor(Actor *a)
{
    write_back(a);
    slots[a->slot].actor = -1;
    a->used = FALSE;
    order_remove(a->index);
}

// --- init ---

// the speed setups ($94E3-$9539 ...): an optional JSR $80AC (place; BCS: give up if it
// fails), LDA #vx / PHA / LDA #vy, into the shared STA $1366,X
static SpeedSetup speed_setup(u16 r)
{
    SpeedSetup sp = {FALSE, FALSE, FALSE, 0, 0};
    u16 a = r;
    if (mem_byte(a) == 0x20 && mem_word(a + 1) == AT(0x80AC))
    {
        sp.place = TRUE;
        a += 3;
        if (mem_byte(a) == 0xB0)
        {
            sp.must = TRUE;
            a += 2;
        }
    }
    s16 acc = -1, pushed = -1;
    for (u16 i = 0; i < 12; i++)
    {
        u8 op = mem_byte(a);
        if (op == 0xA9)
        {
            acc = mem_byte(a + 1);
            a += 2;
        }
        else if (op == 0x48)
        {
            pushed = acc;
            a += 1;
        }
        else if (op == 0xD0)
            a += 2 + (s8)mem_byte(a + 1);
        else
        {
            if (op == 0x9D && mem_word(a + 1) == 0x1366 && pushed >= 0)
            {
                sp.ok = TRUE;
                sp.vx = pushed;
                sp.vy = acc;
            }
            break;
        }
    }
    return sp;
}

static bool speed(Actor *a, s16 vx, s16 vy)
{
    a->vy = vy;
    a->vx = (a->facing & 1) ? vx : -vx;
    update_box(a);
    return TRUE;
}

// $80AC: where a (re)spawning actor appears. First time: its start position, unless the
// player is standing on it. Respawns come in through the entrance in the slot's parameter
// (bits 0-5), from a door (modes 0-2) or dropping from the top (mode 3).
static bool place(Actor *a)
{
    if ((a->flags & 0x08) == 0)
    {
        if (!touches_player(a))
            return TRUE;
        if (a->x != a->start_x || a->y != a->start_y)
        {
            reset_to_start(a);
            if (!touches_player(a))
                return TRUE;
        }
    }
    Slot *s = &slots[a->slot];
    u8 param = s->param;
    if (param == 0)
    {
        s->delay = 0xFF;
        a->flags &= ~0x08;
        return FALSE;
    }
    const Entrance *e = &level->entrances[param & 0x3F];
    u8 adjust = mem_byte(*lv->entrances_table + 3 + (param & 0x3F) * 4);
    a->y = (e->y - adjust) & 0xFF;
    a->x = e->x;
    a->facing = a->x < 512 ? 1 : 0;
    if (touches_player(a))
        return FALSE;
    u8 mode = param >> 6;
    if (mode == 3)
    {
        if (a->y >= 0x31)
            return TRUE;
        a->state = 0xC4;
        return TRUE;
    }
    // $8141: open door `mode` of the screen and wait in it; it shuts again after a while
    u16 door = level_first_door() + mode;
    if (mem_byte(0x1240 + door))
        return FALSE;
    mem_put(0x1240 + door, 0x40);
    u8 t = (clock - 0x64) & 0xFF;
    mem_put(0x1280 + door, t ? t : 0xFF);
    a->state = 0xC0 | mode;
    return TRUE;
}

static s16 player_column(void)
{
    s16 hx = ((player.x - 256) >> 1) - 0x14;
    if (hx < 0 || (hx >> 4) >= 8)
        return -1;
    return hx >> 4;
}

// $875F: a crate drops from the shelf above column `col` if that shelf still has one.
// `shelves` / `xs`: per column, the shelf's offset in the lift table and the x (level 1
// $8792 / $879A; level 3 its own)
static bool shelf_full_at(s16 col, u16 shelves)
{
    return col >= 0 && mem_byte(level->t.lifts + mem_byte(shelves + col)) >= 0x1C;
}
static bool shelf_full(s16 col) { return shelf_full_at(col, 0x8792); }

static bool crate_init_at(Actor *a, s16 col, u16 shelves, u16 xs)
{
    if (!shelf_full_at(col, shelves))
        return FALSE;
    a->y = (rnd8() & 0x0F) + 0x36;
    a->x = mem_byte(xs + col) + 0x37 + 256;
    update_box(a);
    return TRUE;
}
static bool crate_init(Actor *a, s16 col) { return crate_init_at(a, col, 0x8792, 0x879A); }

// $97C2: now and then the actor in the screen's first slot throws something
static bool thrown_init(Actor *a)
{
    if (rnd8() >= 0x10)
        return FALSE;
    s16 thrower = slot_n ? slots[0].actor : -1;
    if (thrower < 0 || !actors[thrower].used || actors[thrower].y >= 0x90)
        return FALSE;
    Actor *t = &actors[thrower];
    a->facing = t->facing ^ 1;
    speed(a, 3, 2);
    a->x = t->x;
    a->y = t->y;
    update_box(a);
    return TRUE;
}

// $8435: the record's list holds alternatives (first whose switch is clear)
static bool path_init(Actor *a)
{
    u16 p = mem_word(a->rec + 0x16);
    while (mem_byte(p) != 0xFF)
    {
        if (!level_switch_on(mem_byte(p)))
        {
            a->x = mem_byte(p + 1) * 2 + 256;
            a->y = mem_byte(p + 2);
            a->path_vx = mem_byte(p + 3);
            a->path_vy = mem_byte(p + 4);
            a->path = mem_word(p + 5);
            if ((a->path & 0xFF00) == 0)
                return FALSE;
            set_anim(a, mem_word(p + 7));
            a->facing = mem_byte(a->rec + 10) & 3;
            a->path_i = 0;
            a->path_n = 0;
            update_box(a);
            return TRUE;
        }
        p += 9;
    }
    return FALSE;
}

static bool run_init(Actor *a)
{
    SpeedSetup sp = speed_setup(a->init_routine);
    if (sp.ok)
    {
        if (sp.place && !place(a) && sp.must)
            return FALSE;
        return speed(a, sp.vx, sp.vy);
    }
    s8 own = level->number == 2 ? level2_init(a) : level->number == 3 ? level3_init(a)
           : level->number == 4 ? level4_init(a) : -1;
    if (own >= 0)
        return own == 1;
    switch (l1_routine(a->init_routine))
    {
    case 0x7E50:
        if (!place(a))
            return FALSE;
        a->state = 0x81;                        // sparks first, then the drone / tank
        return TRUE;
    case 0x8435:
        return path_init(a);
    case 0x8744:
        return crate_init(a, player_column());
    case 0x875C:
        return crate_init(a, rnd8() & 7);
    case 0x94E3:
        speed(a, 3, 2);
        return TRUE;
    case 0x97C2:
        return thrown_init(a);
    case 0x9559:
        if (mem_byte(0x02C3) & mem_byte(0x02C4) & 0x80)
            return FALSE;
        return place(a) && speed(a, 2, 0);
    default:
        return FALSE;                           // (not ported)
    }
}

// --- AIs ---

static void die(Actor *a);

static void steer(Actor *a)                             // $7DFA
{
    a->counter++;
    if (a->counter < 20)
        return;
    a->counter = 0;
    s16 dy = player.y - a->y;
    if (dy >= 50 || dy < -50)
        return;
    s16 dx = player.x - a->x;
    if (dx >= 0x50 || dx < -0x50)
        return;
    if ((dx < 0) != (a->vx < 0))
        reverse_x(a);
    if (a->vy != 0 && (dy < 0) != (a->vy < 0))
        reverse_y(a);
}

static void chase(Actor *a)                             // $7DE1
{
    if (animate(a))
    {
        if (!player.riding && !(a->flags & 0x02))
            steer(a);
        move(a);
    }
    draw_actor(a);
}

static void spark_spawner(Actor *a, u16 body_anim)      // $7D4D
{
    if (a->state & 0x80)
    {
        if (animate(a) == 2)
        {
            a->state = 1;
            update_box(a);
            set_anim(a, body_anim);
            do
            {
                a->vx = (rnd8() & 1) + 1;
                a->vy = (rnd8() & 1) + 1;
            } while (a->vx + a->vy == 4);
            if (a->y >= player.y)
                reverse_y(a);
            if (a->x >= player.x)
                reverse_x(a);
            move(a);
        }
        draw_actor(a);
        return;
    }
    chase(a);
}

static void mover(Actor *a)                             // $7DBD
{
    if (animate(a))
        move(a);
    draw_actor(a);
}

// $A215: fall `speed` lines per animation step until a floor; then it is gone
static void faller(Actor *a, s16 sp)
{
    if (a->state == 0)
        a->state = 1;
    if (animate(a))
    {
        s16 oy = a->y;
        a->y += sp;
        update_box(a);
        u16 hit = hits_line(a, WALL_FLOOR);
        if (hit)
        {
            a->y = oy;
            for (u16 e = 0; e < level->t.lifts_end; e += 0x11)
            {
                u16 t = level->t.lifts + e;
                if (mem_word(t + 10) == hit)
                    mem_put(t + 7, mem_byte(t + 7) & 0xFE);
            }
            a->item = 0;
            die(a);
            return;
        }
    }
    draw_actor(a);
}

// $84AD: follow the path: pairs of (frames, direction bits); $FF ends, $FE loops
static void follow_path(Actor *a)
{
    if (animate(a))
    {
        while (TRUE)
        {
            u8 b = mem_byte(a->path + a->path_i);
            if (b == 0xFF)
            {
                a->item = 0xFF;
                die(a);
                return;
            }
            if (b == 0xFE)
            {
                // $8533: gone (no explosion); the slot brings it back later ($9810)
                a->state = 0xFF;
                a->flags |= 0x08;
                a->deaths = a->deaths + 1 < 0x7F ? a->deaths + 1 : 0x7F;
                slots[a->slot].time = clock;
                write_back(a);
                return;
            }
            if (a->path_n >= b)
            {
                a->path_i += 2;
                a->path_n = 0;
                continue;
            }
            break;
        }
        a->path_n++;
        u8 dirs = mem_byte(a->path + a->path_i + 1);
        if (dirs == 0)
        {
            draw_actor(a);
            return;
        }
        s16 vy = 0, vx = 0;
        if (dirs & 3)
            vy = (dirs & 3) >= 2 ? -a->path_vy : a->path_vy;
        if ((dirs >> 2) & 3)
            vx = ((dirs >> 2) & 3) >= 2 ? -a->path_vx : a->path_vx;
        a->vx = vx;
        a->vy = vy;
        s16 ox = a->x, oy = a->y;
        move(a);
        if (a->x == ox && a->y == oy)
            a->path_n = 0xFF;
    }
    draw_actor(a);
}

// $A485: an enemy's punch or kick: attack box (table $A4E7) against the player
static void enemy_attack(Actor *a, u16 which)
{
    u16 t = AT(0xA4E7) + which * 5;
    u16 saved = a->hitbox;
    a->hitbox = mem_word(t);
    update_box(a);
    bool hit = overlaps(a, player_box());
    a->hitbox = saved;
    update_box(a);
    if (hit)
        player_knocked((a->facing & 1) | mem_byte(t + 2), 12);
}

// $961E: a shot coming at the soldier across the floor makes him duck ($42) or jump ($43)
static bool sees_shot(Actor *a)
{
    if (player.shot_y == 0 || player.shot_effect || player.shot_dir >= 4)
        return FALSE;
    s16 d = player.shot_x - a->x;
    bool from_left = d < 0;
    d = d < 0 ? -d : d;
    if (d > 0xFF)
        d = 0xFF;
    if (((from_left ? 0 : 1) ^ (player.shot_dir & 1)) == 0)
        return FALSE;                           // flying away from him
    if (d < 0x18 || d >= 0x38)
        return FALSE;
    s16 dy = a->y + 0x15 - player.shot_y;
    if (dy < 0)
    {
        if (dy < -0x15)
            return FALSE;
        a->state = 0x43;
    }
    else if (dy < 0x23)
        a->state = 0x42;
    else
        return FALSE;
    a->counter = 0;
    return TRUE;
}

static void soldier_move(Actor *a)
{
    u8 step = a->counter++;
    switch (a->state & 0x3F)
    {
    case 0:
        if (step == 1)
            enemy_attack(a, 0);
        break;
    case 1:
        if (step == 1)
            enemy_attack(a, 1);
        break;
    case 2:
        a->hitbox = mem_word(AT(0x96BF) + step * 2);
        break;
    case 3:
        a->hitbox = mem_word(AT(0x96BF) + 8 + step * 2);
        break;
    }
}

// $9566: the soldier. Walks the floor; close to the player it punches or kicks, and it
// ducks or blocks when the player's shot comes at it.
static void soldier(Actor *a)
{
    if (animate(a) == 0)
    {
        draw_actor(a);
        return;
    }
    s16 dx = player_dx(a);
    s16 dist = (dx < 0 ? -dx : dx) >> 2;
    if (dist > 0xFF)
        dist = 0xFF;
    bool away = ((dx < 0 ? 1 : 0) ^ a->facing) != 0;
    if (a->state == 0 && sees_shot(a))
    {
        set_anim(a, mem_word(AT(0x960E) + (a->state & 0x3F) * 2));
        soldier_move(a);
        draw_actor(a);
        return;
    }
    if (a->state == 0)
    {
        s16 dyp = a->y - player.y;
        if (dist >= 0x64)
            move(a);
        else if (dist >= 0x0C || away || (dyp < 0 ? -dyp : dyp) >= 0x1E)
        {
            steer(a);
            move(a);
        }
        else
        {
            a->state = 0x40 | (rnd8() & 1);
            a->counter = 0;
            set_anim(a, mem_word(AT(0x960E) + (a->state & 0x3F) * 2));
            soldier_move(a);
        }
        draw_actor(a);
        return;
    }
    if (a->anim_i == 0)
    {
        a->state = 0;
        set_anim(a, AT(0x7B24));
        draw_actor(a);
        return;
    }
    soldier_move(a);
    draw_actor(a);
}

// --- level 2's own routines (level 2 addresses; actors.gd _level2_init / _level2_ai) ---

// (L2_TANK, L2_TANK_MODE, L2_CART: actors.h)
bool actors_slot_busy(u8 k) { return k < slot_n && slots[k].actor >= 0; }

static bool setup_speed(Actor *a, u16 r)
{
    SpeedSetup sp = speed_setup(r);
    if (sp.place && !place(a) && sp.must)
        return FALSE;
    return speed(a, sp.vx, sp.vy);
}

// 1 placed, 0 not now, -1 not one of level 2's
static s8 level2_init(Actor *a)
{
    bool ok = FALSE;
    switch (a->init_routine)
    {
    case 0x750C:
    {
        // a drip, when the tile animation of group 6 lets one go
        u8 g = level_group(6);
        if (g & 0x1F)
        {
            level_set_group(6, g & 0xE0);
            a->x = 0x138;
            update_box(a);
            ok = TRUE;
        }
        break;
    }
    case 0x8C1E:
        ok = level_switch_on(8) && setup_speed(a, 0x8BFE);
        break;
    case 0x8C28:
        ok = (level_group(4) & 0xE0) == 0 && setup_speed(a, 0x8BC2);
        break;
    case 0x8C34:
    case 0x8C49:
        // $8C3A: come in through the entrance if the player swam up into the tank
        if (entrance == 0x0B)
            a->flags |= 0x08;
        ok = setup_speed(a, a->init_routine == 0x8C34 ? 0x8BC2 : 0x8BFE);
        break;
    case 0x98E2:
        // now and then something drops from a random place along the top
        if (rnd8() < 0x10)
        {
            a->y = (rnd8() & 0x3F) + 1;
            a->x = 0x100 + rnd8() + 0x37;
            update_box(a);
            ok = TRUE;
        }
        break;
    case 0x99B5:
        ok = mem_byte(L2_TANK_MODE) == 1;
        break;
    case 0x99D0:
        if (mem_byte(L2_TANK_MODE))
        {
            a->y = 0xDF - mem_byte(L2_TANK);
            ok = TRUE;
        }
        break;
    case 0x9A9E:
        ok = mem_byte(L2_CART) == 0 && setup_speed(a, 0x8BDA);
        break;
    case 0x9AA8:
        ok = mem_byte(L2_CART) != 0 && setup_speed(a, 0x8BDA);
        break;
    default:
        return -1;
    }
    return ok ? 1 : 0;
}

// $99E2: the water's surface in screen 3's tank. Filling, it rises a line a step (while the
// screen's first door is shut) and colours the row it reaches as water; draining, it sinks
// and gives the rows their own colours back ($6D0A, 9 a row). Full: it splashes and goes.
static void tank_surface(Actor *a)
{
    u8 step = animate(a);
    if (step == 0)
    {
        draw_actor(a);
        return;
    }
    if (a->state == 2)
    {
        if (step == 2)
        {
            a->state = 0xFF;
            mem_put(L2_TANK_MODE, 0);
            return;
        }
        draw_actor(a);
        return;
    }
    u8 now = mem_byte(L2_TANK);
    switch (mem_byte(L2_TANK_MODE))
    {
    case 1:
        if ((state_door_state(0) & 0x1F) == 0)
        {
            if (now >= 0x4B)
            {
                a->state = 2;
                set_anim(a, 0x72C6);
                draw_actor(a);
                return;
            }
            mem_put(L2_TANK, now + 1);
        }
        break;
    case 2:
        if (now)
            mem_put(L2_TANK, now - 1);
        else
            mem_put(L2_TANK_MODE, 0);
        break;
    default:
        draw_actor(a);
        return;
    }
    a->y = 0xDF - mem_byte(L2_TANK);
    s16 row = (a->y - 0x8E) >> 3;
    switch (mem_byte(L2_TANK_MODE))
    {
    case 1:
        state_paint_row(14 + row, 2, 0x6D0A + 0x63);
        break;
    case 2:
        if (row >= 1)
            state_paint_row(14 + row - 1, 2, 0x6D0A + (row - 1) * 9);
        break;
    }
    draw_actor(a);
}

// $9AB2: the cart on screens 0 and 1 creeps right; punched off the left of screen 0 it
// turns up in screen 1, and pushed off the right of screen 1 it is back in screen 0
static void cart(Actor *a)
{
    if (animate(a) != 0)
    {
        if (a->x >= 0x264)
        {
            mem_put(L2_CART, 0);
            a->state = 0xFF;
            return;
        }
        if (a->x < 0xDC)
        {
            mem_put(L2_CART, 1);
            a->state = 0xFF;
            return;
        }
        move(a);
        if (a->vx < 0)
            reverse_x(a);
    }
    draw_actor(a);
}

// FALSE: not one of level 2's AIs
static bool level2_ai(Actor *a)
{
    switch (a->ai_routine)
    {
    case 0x752C:
        // a drip: gone when its animation ends
        if (animate(a) == 2)
        {
            a->state = 0xFF;
            return TRUE;
        }
        draw_actor(a);
        break;
    case 0x8B80:
        // drops in at 2 lines a step down to line $87, then chases the player
        if (a->y < 0x87)
        {
            s16 kx = a->vx, ky = a->vy;
            a->vx = 0;
            a->vy = 2;
            mover(a);
            a->vx = kx;
            a->vy = ky;
        }
        else
            chase(a);
        break;
    case 0x9882:
        faller(a, 4);
        break;
    case 0x99C0:
        // bubbles while the tank fills
        if (mem_byte(L2_TANK) >= 0x4B)
        {
            a->state = 0xFF;
            return TRUE;
        }
        animate(a);
        draw_actor(a);
        break;
    case 0x99E2:
        tank_surface(a);
        break;
    case 0x9AB2:
        cart(a);
        break;
    default:
        return FALSE;
    }
    return TRUE;
}

// --- level 3's own routines (level 3 addresses; actors.gd _level3_init / _level3_ai) ---

// $9EBF (level 3) / $A236 (level 4): appear at the top, straight above the player
static bool above_player(Actor *a)
{
    a->x = player.x;
    a->y = 0x30;
    update_box(a);
    return TRUE;
}

static s8 level3_init(Actor *a)
{
    bool ok = FALSE;
    switch (a->init_routine)
    {
    case 0x91B8:
        ok = level_switch_on(0x04) && setup_speed(a, 0x9198);
        break;
    case 0x91C2:
        ok = !level_switch_on(0x0C) && setup_speed(a, 0x9198);
        break;
    case 0x91CC:
        ok = level_switch_on(0x18) && setup_speed(a, 0x9198);
        break;
    case 0x9EBF:
        ok = above_player(a);
        break;
    case 0x9CBD:
        // once any of groups 3-9's tiles on screen 5 is destroyed ($013C-$0142)
        for (u16 i = 0x3C; i < 0x43; i++)
            if (mem_byte(0x0100 + i))
            {
                ok = above_player(a);
                break;
            }
        break;
    case 0x83DE:
        ok = crate_init_at(a, rnd8() & 3, 0x842F, 0x8433);
        break;
    case 0x8414:
        if (level_switch_on(0x1F))
        {
            a->x = 0x21C;
            a->y = 0x48;
            update_box(a);
            ok = TRUE;
        }
        break;
    case 0x9EEC:
        ok = place(a) && level_switch_on(0x10) && speed(a, 3, 2);
        break;
    default:
        return -1;
    }
    return ok ? 1 : 0;
}

static bool level3_ai(Actor *a)
{
    switch (a->ai_routine)
    {
    case 0x9E4B:
        faller(a, a->y < 0x5A ? 2 : 8);
        break;
    case 0x9E5F:
        faller(a, 4);
        break;
    default:
        return FALSE;
    }
    return TRUE;
}

// --- level 4's own routines (level 4 addresses; actors.gd _level4_init / _level4_ai) ---

#define L4_DROP 0x13CD          // x lo, x hi, y: where the dropper let go (y 0: nothing)

static s8 level4_init(Actor *a)
{
    bool ok = FALSE;
    switch (a->init_routine)
    {
    case 0x853E:
        // what the dropper ($86E2) let go of follows its path from there
        if (mem_byte(L4_DROP + 2) && path_init(a))
        {
            a->x = mem_word(L4_DROP);
            a->y = mem_byte(L4_DROP + 2);
            update_box(a);
            mem_put(L4_DROP + 2, 0);
            ok = TRUE;
        }
        break;
    case 0x879B:
        ok = level_switch_on(0x07) && above_player(a);
        break;
    default:
        return -1;
    }
    return ok ? 1 : 0;
}

static bool level4_ai(Actor *a)
{
    switch (a->ai_routine)
    {
    case 0x7EB1:
        chase(a);
        break;
    case 0x86E2:
        // the dropper: within 8 pixels of the player it lets go ($853E picks it up)
        if (animate(a) != 0)
        {
            if (abs(a->x - player.x) < 8)
            {
                mem_put(L4_DROP, a->x & 0xFF);
                mem_put(L4_DROP + 1, a->x >> 8);
                mem_put(L4_DROP + 2, a->y);
            }
            else
                mem_put(L4_DROP + 2, 0);
            move(a);
        }
        draw_actor(a);
        break;
    case 0xA1D6:
        faller(a, 4);
        break;
    case 0xA24A:
        // screen 0's beast: unhurtable while it is right of the player; it comes at the
        // player, and backs off while they change character
        if (a->x >= player.x)
            a->hp = 0xFE;
        if (animate(a) != 0)
        {
            if (player.morph)
            {
                a->vx = 2;
                a->facing = 1;
                a->anim = 0x7BCE;
            }
            else
            {
                a->vx = -2;
                a->facing = 0;
                a->anim = 0x7BC5;
            }
            move(a);
        }
        draw_actor(a);
        break;
    default:
        return FALSE;
    }
    return TRUE;
}

static void run_ai(Actor *a)
{
    if (a->ai_routine == AT(0x7DE1))
    {
        chase(a);                               // (the spark spawners' body on its own: level 2)
        return;
    }
    if ((level->number == 2 && level2_ai(a)) || (level->number == 3 && level3_ai(a))
        || (level->number == 4 && level4_ai(a)))
        return;
    switch (l1_routine(a->ai_routine))
    {
    case 0x7D42:
        spark_spawner(a, 0x7B72);
        break;
    case 0x7D49:
        spark_spawner(a, 0x7BA2);
        break;
    case 0x7DBD:
        mover(a);
        break;
    case 0x7DAE:
        if (a->hp < 4)
            faller(a, 4);
        else
            mover(a);
        break;
    case 0x9566:
        soldier(a);
        break;
    case 0x84AD:
        follow_path(a);
        break;
    case 0xA20E:
        faller(a, 2);
        break;
    default:
        mover(a);
        break;
    }
}

// $96D3: wait for the door, then step out ($970E puts the feet back on the floor)
static void through_door(Actor *a)
{
    u16 door = level_first_door() + (a->state & 3);
    if ((mem_byte(0x1240 + door) & 0x1F) != mem_byte(0x1260 + door))
    {
        a->hidden = TRUE;
        return;
    }
    u16 e = *lv->entrances_table + (slots[a->slot].param & 0x3F) * 4;
    a->y = (a->y + mem_byte(e + 3)) & 0xFF;
    a->state = 0;
    a->anim_time = clock;
    a->hidden = FALSE;
    draw_actor(a);
}

// $AB62: drop in from the top of the screen: on each animation step it falls 8 lines,
// or as many as it can before a floor (or its lowest point); none left: landed
static void drop_in(Actor *a)
{
    if (animate(a))
    {
        s16 oy = a->y, step = 8;
        while (step > 0)
        {
            a->y = oy + step;
            update_box(a);
            if (!hits_line(a, WALL_FLOOR) && a->y < a->ymax)
                break;
            a->y = oy;
            step--;
        }
        if (step == 0)
            a->state = 0;
        update_box(a);
    }
    draw_actor(a);
}

// --- combat ---

static void die(Actor *a)                               // $9802
{
    a->state = 0xF0;
    a->flags |= 0x08;
    a->deaths = a->deaths + 1 < 0x7F ? a->deaths + 1 : 0x7F;
    slots[a->slot].time = clock;
    write_back(a);
}

static void hurt_actor(Actor *a, u8 damage, Rect box)  // $A72D
{
    bool from_left = (box.x0 + box.x1) < (a->left + a->right);
    if (look == 1)                              // v2: where the blow lands (fx.c)
    {
        s16 x0 = a->left > box.x0 ? a->left : box.x0, x1 = a->right < box.x1 ? a->right : box.x1;
        s16 y0 = a->top > box.y0 ? a->top : box.y0, y1 = a->bottom < box.y1 ? a->bottom : box.y1;
        if (x1 <= x0 || y1 <= y0)
        {
            x0 = a->left; x1 = a->right; y0 = a->top; y1 = a->bottom;
        }
        display_effect(damage >= 2 ? 0x0A : 0x0B, (x0 + x1) / 2 - 12, (y0 + y1) / 2 - 10);
    }
    a->hit_count += damage >= 2 ? 1 : -1;
    if (a->hp != 0xFF)
    {
        if (a->hp < damage)
        {
            a->hp = 0;
            sound_effect(SFX_EXPLODE);
            die(a);
            // $A7C1: a kill counts towards the screen's goal while the enemy still counts
            if ((mem_byte(a->rec + 27) & 0x7F) >= a->deaths)
                level_add_progress(1);
            return;
        }
        a->hp -= damage;
    }
    sound_effect(SFX_HURT);
    if (!(a->flags & 0x20))
    {
        a->saved_vx = a->vx;
        a->saved_vy = a->vy;
    }
    a->knock_time = a->knock_length;
    a->flags = (a->flags & 0xCF) | 0x20 | (from_left ? 0x10 : 0);
    a->hit_time = 3;
}

// $A4F1: pushed away for a while after a hit; TRUE when the AI should still run
static bool knocked_back(Actor *a)
{
    if ((a->knock_time & 0x0F) == 0)
    {
        a->vx = a->saved_vx;
        a->vy = a->saved_vy;
        a->flags &= 0xCF;
        return TRUE;
    }
    a->knock_time--;
    s16 push = a->knock_time;
    if (push >= 0x10)
        push >>= 4;
    if (push > 6)
        push = 6;
    a->vx = (a->flags & 0x10) ? push : -push;
    a->vy = 0;
    move(a);
    draw_actor(a);
    return FALSE;
}

static void collect(Actor *a)
{
    player_collect(a->item, (mem_byte(a->rec + 27) & 0x7F) >= a->deaths ? 50 : 1);
    a->state = 0xFF;
}

static u16 overlap(Rect box, u8 damage, bool contact)
{
    u16 hits = 0;
    for (u16 i = 0; i < MAX_ACTORS; i++)
    {
        Actor *a = &actors[i];
        if (!a->used)
            continue;
        if ((a->state & 0x80) && a->state != 0xC4)
        {
            if (a->state != 0xFC)
                continue;
            if ((a->item >= 8) == contact)
                continue;
        }
        update_box(a);
        if (!overlaps(a, box))
            continue;
        if (a->state == 0xFC)
        {
            if (a->item >= 8)
            {
                a->item -= 8;                   // punching a crate releases what is inside
                sound_effect(SFX_THUD);
                a->counter = 12;
                a->hit_time = 3;
                hits++;
            }
            else
                collect(a);
            continue;
        }
        hits++;
        actors_last_hit_from_left = a->left + a->right < box.x0 + box.x1;
        hurt_actor(a, damage, box);
        if ((mem_byte(a->rec + 27) & 0x7F) >= a->deaths)
            player_add_score(2 * damage);       // $A7EF
    }
    return hits;
}

u16 actors_player_attack(Rect box, u8 damage) { return overlap(box, damage, FALSE); }
bool actors_player_contact(Rect box) { return overlap(box, 1, TRUE) > 0; }

void actors_blow_up_all(void)
{
    for (u16 i = 0; i < MAX_ACTORS; i++)
        if (actors[i].used)
        {
            actors[i].item = 0xFF;
            actors[i].state = 0xF0;
        }
}

static void become_pickup(Actor *a)
{
    if (a->item != 0 && a->hit_count < 0)
        a->item += 8;
    a->size = 1;
    a->state = 0xFC;
    a->counter = 12;
    a->hitbox = PICKUP_BOX;
    a->fall = (rnd8() & 1) + 2;
    set_anim(a, PICKUP_ANIM);
}

// $9F59: a pickup falls to the floor and flickers for a while, then goes
static void pickup(Actor *a)
{
    if (animate(a))
    {
        s16 oy = a->y;
        a->y += a->fall;
        update_box(a);
        if (hits_line(a, WALL_FLOOR))
            a->y = oy;
        if (a->counter != 1 && a->anim_i >= 6)
            a->anim_i = 0;
        if (a->anim_i == 0)
        {
            a->counter--;
            if (a->counter == 0)
            {
                a->state = 0xFF;
                return;
            }
        }
    }
    // $9FEE: the pickup pose takes the item's colours
    u8 item = a->item >= 8 ? a->item - 8 : a->item;
    u8 colour = mem_byte(ITEM_COLOURS(0) + item);
    u16 pose = mem_word(PICKUP_POSE);
    (void)pose;
    mem_put(PICKUP_POSE + 4, colour);
    mem_put(PICKUP_POSE + 8, colour & 0xEF);
    mem_put(PICKUP_POSE + 12, colour & 0xEF);
    mem_put(PICKUP_POSE + 16, colour & 0xEF);
    mem_put(PICKUP_POSE, mem_byte(ITEM_COLOURS(1) + item));
    a->facing &= 0xFE;
    draw_actor(a);
}

// $9E55: explode (size from the record), then leave a pickup unless the item says not
static void dying(Actor *a)
{
    switch (a->state)
    {
    case 0xF0:
        switch (a->size & 0xF0)
        {
        case 0x00: a->size = 1; a->state = 0xF4; set_anim(a, EXPLODE(0)); break;
        case 0x10: a->size = 1; a->state = 0xF5; set_anim(a, EXPLODE(1)); break;
        case 0x20: a->size = 2; a->state = 0xF6; set_anim(a, EXPLODE(2)); break;
        default:   a->size = 2; a->state = 0xF7; set_anim(a, EXPLODE(3)); break;
        }
        a->blasted = FALSE;
        draw_actor(a);
        break;
    case 0xF4:
        if (animate(a) == 2)
        {
            if (a->item & 0x80)
            {
                a->state = 0xFF;
                return;
            }
            become_pickup(a);
        }
        draw_actor(a);
        break;
    case 0xF5: case 0xF6: case 0xF7:
        // the big explosions finish with the small one, moved to their middle
        if (animate(a) == 2)
        {
            if (a->state == 0xF5)
                a->y += 11;
            else if (a->state == 0xF6)
                a->x += 12;
            else
            {
                a->y += 11;
                a->x += 12;
            }
            a->size = 1;
            a->state = 0xF4;
            set_anim(a, EXPLODE(0));
        }
        draw_actor(a);
        break;
    case 0xFC:
        pickup(a);
        break;
    }
}

// one 50 Hz frame: spawn, then run every actor ($87D3, $8377)
void actors_tick(void)
{
    clock++;
    pbox = player_probe_box(player_current_probe());
    pbox_ok = TRUE;
    spawn();
    u8 order[MAX_ACTORS], n = actor_order_n;
    memcpy(order, actor_order, n);
    for (u16 k = 0; k < n; k++)
    {
        Actor *a = &actors[order[k]];
        if (!a->used)
            continue;
        if (a->state == 0xFF)
        {
            remove_actor(a);
            continue;
        }
        if (a->state >= 0xF0)
            dying(a);
        else if (a->state >= 0xC0 && a->state < 0xC4)
            through_door(a);
        else if (a->state == 0xC4)
            drop_in(a);
        else
        {
            if ((a->flags & 0x20) && !knocked_back(a))
                continue;
            run_ai(a);
        }
        if (a->state == 0xFF)
            remove_actor(a);
    }
    pbox_ok = FALSE;
}

// --- drawing: the pieces of its pose ($AB0F) ---

u16 actors_pieces(const Actor *a, ActorPiece *out, u16 max)
{
    if (a->hidden)
        return 0;
    u16 pose = mem_word(a->anim + a->anim_i);
    bool mirror = (a->facing & 1) && !(a->flags & 0x80);
    u8 width = mem_byte(pose);
    u16 p = pose + 1, n = 0;
    while (mem_byte(p) != 0xFF && n < 6 && n < max)
    {
        u8 frame = mem_byte(p), attr = mem_byte(p + 1);
        p += 2;
        s16 dx = 0, dy = 0;
        if (!(attr & 0x40))
        {
            dx = (s8)mem_byte(p);
            dy = mem_byte(p + 1);
            p += 2;
        }
        s16 below = -1;
        if (attr & 0x80)
        {
            below = mem_byte(p);
            p += 1;
        }
        if (mirror)
        {
            dx = (width - dx) & 0xFF;
            if (dx >= 0x80)
                dx -= 256;
        }
        u8 colour = attr & 0x0F;
        if (a->flash > 0)
            colour = 1;                         // flashes white after a hit
        // $A01D: a pickup's first frame has its item's letter drawn in
        u8 letter = 0;
        if (a->state == 0xFC && a->anim_i == 0 && n == 0)
            letter = (a->item >= 8 ? a->item - 8 : a->item) % 8 + 1;
        bool behind = level_behind((a->x + dx - 256) >> 1, (a->y + dy) & 0xFF);
        out[n] = (ActorPiece){a->x + dx - 280, ((a->y + dy) & 0xFF) - 51, frame, colour, mirror, below, letter, behind};
        n++;
    }
    return n;
}

// --- v2: how an enemy dies (Godot's actors.gd _v2_death and its lists, by this level's
// addresses). Machines blow up (a fireball, pieces of them); fireballs burst in their
// fire only; people (the soldier's routine, $9566, and PEOPLE) in blood; creatures (SEA_LIFE,
// SEA_ROUTINES) in bubbles under water, green gunge out of it; the diver his air and blood
// too; snakes and the gunge monster in gunge.
static bool among(u16 v, const u16 *list, u16 n)
{
    for (u16 i = 0; i < n; i++)
        if (list[i] == v)
            return TRUE;
    return FALSE;
}

u8 actors_v2_death(const Actor *a)
{
    static const u16 FIREBALLS3[] = {0x7819, 0x7825, 0x783D}, FIREBALLS4[] = {0x7BB9, 0x7BBF};
    static const u16 SEA2[] = {0x72EA, 0x7302, 0x730E, 0x731A, 0x7323, 0x732F, 0x72AE};
    static const u16 SEA3[] = {0x7834, 0x784C, 0x7864, 0x787C, 0x7888, 0x7894, 0x78A0};
    static const u16 SEA_ROUT2[] = {0x753C, 0x7560, 0x7BAD}, SEA_NOT2[] = {0x7296, 0x734D};
    u16 lv = level->number, anim = a->anim, ai = a->ai_routine;
    if (lv == 3 && ai == 0x8147)
        return DIES_GOO;                                       // GOO_MONSTERS: the big beetle
    if ((lv == 3 && among(anim, FIREBALLS3, 3)) || (lv == 4 && among(anim, FIREBALLS4, 2)))
        return DIES_FIREBALL;
    if (lv == 3 && ai == 0x9E4B)
        return DIES_INSECT;                                    // SNAKES: a small spat of gunge
    bool sea = (lv == 2 && among(anim, SEA2, 7)) || (lv == 3 && among(anim, SEA3, 7))
        || (lv == 2 && among(ai, SEA_ROUT2, 3) && screen >= 4 && screen <= 7 && !among(anim, SEA_NOT2, 2))
        || (lv == 3 && ai == 0x7B21 && anim != 0x780D);
    if (lv == 2 && anim == 0x730E)
        return DIES_DIVER;                                     // DIVERS (in the water; else as sea life)
    if (sea)
        return DIES_SEA;
    if (l1_routine(ai) == 0x9566 || (lv == 2 && anim == 0x728D) || (lv == 3 && anim == 0x77BF))
        return DIES_PEOPLE;
    return DIES_MACHINE;
}
