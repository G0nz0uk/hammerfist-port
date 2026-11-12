// v2 look: marks left on the walls and wires hanging out of what broke (Godot's
// debris.gd dent, crack, _add_wire). Display only.
// - A blow on a wall (or just short of it) leaves a dent: a dark pit with a pale lip and
//   cracks running out, bigger with each blow there; chips fly.
// - A headbutt against plain wall starts a crack, longer and branching with each butt;
//   after a few the middle breaks out.
// - Something smashed may leave 1-2 wires hanging, swinging and settling.
// Marks are drawn into copies of the picture's cells (in the cell's own palette line,
// mixed as Godot's see-through colours would be, then the nearest colour), in VRAM of
// the screen's own, and kept per screen. Only on the picture's own cells: on a cell that
// has changed (a door, something broken) they don't show, as Godot's stay only on what
// is there.
#include "marks.h"
#include "trig.h"
#include "display.h"
#include "level.h"
#include "fx.h"
#include "sound.h"

extern void prof(u16 k);       // (main.c: test only, profiling)
volatile u16 test_mt[6];       // test: a blow's lines: start, cells, draw, send, chips
static u32 mt_last;
static void mt(u16 k)
{
    u16 v = GET_VCOUNTER;                 // (vtimer goes up at the blank, line 224)
    u32 now = vtimer * 262 + (v >= 224 ? v - 224 : v + 38);
    if (k < 6)
        test_mt[k] = now - mt_last;
    mt_last = now;
}

#define SCREENS 16
#define MARKS 10                         // a screen's marks
#define CELLS 24                         // cells with marks drawn in, a screen
#define WIRES 4

typedef struct { s16 x, y; u16 seed; u8 hits; bool crack; } Mark;
static Mark marks[SCREENS][MARKS];
static u8 mark_count[SCREENS];

// angles: 1/1024 turn x64 (about 10430 a radian); 0 hangs straight down
typedef struct { s16 x, y; s16 len; s16 a, swing, b; u8 colour, line; s16 shown_a, shown_b; } Wire;
static Wire wires[SCREENS][WIRES];
static u8 wire_count[SCREENS];

static u16 here = 0xFFFF;
static const u16 *pal;                   // the picture's palette (48)
static u16 cell_base;                    // VRAM for marked cells
static u16 cell_of[CELLS], orig[CELLS];  // which cell, its picture entry
static u16 cells_used;
static u16 wire_base;                    // VRAM: 4 tiles a wire
static u16 lcg;
static u16 clock;
static TransferMethod send_tm = DMA_QUEUE_COPY;   // marked cells' tiles: queued (a blow), now (the screen drawn)

static u16 rnd(u16 n) { return n ? random() % n : 0; }
static s16 rrange(s16 a, s16 b) { return a + (s16)rnd(b - a + 1); }
// the marks' own random numbers (the same shape every time from a mark's seed)
static u16 lrand(void) { lcg = lcg * 25173 + 13849; return lcg; }
static s16 lrange(s16 a, s16 b)         // (a multiply, not a division: half the time)
{
    return a + (s16)(((u32)lrand() * (u16)(b - a + 1)) >> 16);
}

// --- colours ---

static u16 dist9(u16 a, u16 b)
{
    s16 dr = ((a >> 1) & 7) - ((b >> 1) & 7);
    s16 dg = ((a >> 5) & 7) - ((b >> 5) & 7);
    s16 db = ((a >> 9) & 7) - ((b >> 9) & 7);
    return 2 * dr * dr + 4 * dg * dg + 3 * db * db;
}

static u16 sat(u16 c)                    // how colourful: its highest channel less its lowest
{
    u16 r = (c >> 1) & 7, g = (c >> 5) & 7, b = (c >> 9) & 7;
    u16 hi = r > g ? (r > b ? r : b) : (g > b ? g : b), lo = r < g ? (r < b ? r : b) : (g < b ? g : b);
    return hi - lo;
}

// colour `under` (9 bits) with (r, g, b: 0-7) over it at alpha a (0-16), the nearest in line l
static u8 mix(u16 l, u8 under, u8 r, u8 g, u8 b, u8 a)
{
    u16 c = pal[l * 16 + under];
    u16 ur = (c >> 1) & 7, ug = (c >> 5) & 7, ub = (c >> 9) & 7;
    u16 want = (((ur * (16 - a) + r * a + 8) >> 4) << 1) | (((ug * (16 - a) + g * a + 8) >> 4) << 5)
             | (((ub * (16 - a) + b * a + 8) >> 4) << 9);
    // (with 8 levels a channel the nearest is often another hue: only colours no more
    // colourful than what is under it or what is wanted)
    u16 most = sat(c) > sat(want) ? sat(c) : sat(want);
    u8 best = under;
    u16 be = 0xFFFF;
    for (u16 i = 0; i < 16; i++)             // (0 shows black: plane B and the backdrop under it)
    {
        u16 p = i ? pal[l * 16 + i] : 0;
        if (sat(p) > most)
            continue;
        u16 e = dist9(p, want);
        if (e < be)
        {
            be = e;
            best = i;
        }
    }
    return best;
}

enum { PIT, RIM, LIP, HOLE, HOLE_EDGE };
static const u8 INK[5][4] = {{0, 0, 0, 13}, {1, 1, 1, 11}, {7, 7, 7, 6}, {0, 0, 0, 14}, {1, 1, 1, 13}};

// --- drawing marks into cells ---
// A blow redraws the block of cells round it together: each mark near them is drawn once
// over the whole block (drawn cell by cell, the same dent was drawn up to 25 times: a
// blow froze the game for a sixth of a second).

#define BLOCK 36                         // cells in a block at most (6 x 6)
static u32 (*bpx)[8];                    // the block's cells' pixels
static u8 *bline;                        // their palette lines
static s8 bgrid[BLOCK];                  // block cell -> its slot in bpx (-1: not drawn)
static s16 bx0, by0;                     // the block's top left (screen pixels)
static u16 bw, bh;                       // its size in cells
static u8 mixed[3][16][5];               // mix() results this screen (0xFF: not yet; each is a
                                         // search of 16 colours: worked out on each blow, ~150 lines)

static u8 brow[6];                       // the block's rows: their first slot in bgrid

// (a pixel a time, so cheap matters: a byte and a nibble, not a 32-bit row shifted up to
// 28 places three times; the plant check kept with the mix)
volatile u8 test_no_dents;                    // test: no dents or cracks
static inline __attribute__((always_inline)) void put(s16 x, s16 y, u8 ink)
{
    x -= bx0;
    y -= by0;
    u16 gx = (u16)x >> 3, gy = (u16)y >> 3;
    if (x < 0 || y < 0 || gx >= bw || gy >= bh)
        return;
    s8 i = bgrid[brow[gy] + gx];
    if (i < 0)
        return;
    u8 *p = (u8 *)&bpx[i][y & 7] + ((x & 7) >> 1);
    bool hi = !(x & 1);                  // (the left pixel of a byte is its high nibble)
    u8 under = hi ? *p >> 4 : *p & 15;
    if (!under)
        return;                          // (empty space behind: no wall to mark)
    u16 l = bline[i];
    u8 *m = &mixed[l][under][ink];
    if (*m == 0xFF)
    {
        u16 c = pal[l * 16 + under];
        if (((c >> 5) & 7) > ((c >> 1) & 7) + 1 && ((c >> 5) & 7) > ((c >> 9) & 7) + 1)
            *m = 0xFE;                   // (a plant in front of the wall)
        else
        {
            const u8 *k = INK[ink];
            *m = mix(l, under, k[0], k[1], k[2], k[3]);
        }
    }
    if (*m == 0xFE)
        return;
    *p = hi ? (*p & 0x0F) | (*m << 4) : (*p & 0xF0) | *m;
}

// a direction (1/1024 turn) step: x64
static void step(s16 *x, s16 *y, u16 dir)
{
    *x += icos(dir & 1023);
    *y += isin(dir & 1023);
}

static void draw_dent(const Mark *m)
{
    lcg = m->seed;
    s16 r = lrange(0, 1) + (m->hits + 1) / 2;            // the pit grows with each blow
    // (worked out once: in the loop the division by 10 was a library call each pixel)
    s16 edge = (r * 10 + 3) * (r * 10 + 3) / 10, pit = (2 * r - 1) * (2 * r - 1);
    static const u8 SQ[17] = {64, 49, 36, 25, 16, 9, 4, 1, 0, 1, 4, 9, 16, 25, 36, 49, 64};
    for (s16 y = -r; y <= r; y++)
        for (s16 x = -r; x <= r; x++)
        {
            s16 d2 = SQ[x + 8] + SQ[y + 8];          // (r is at most 4)
            if (d2 * 10 > edge)
                continue;
            u8 ink = d2 * 4 < pit ? PIT : RIM;
            if (x + y < -r + 1 && ink == RIM)
                ink = LIP;                               // its lit upper-left lip
            put(m->x + x, m->y + y, ink);
        }
    for (u16 c = lrange(1, 2) + m->hits; c; c--)
    {
        u16 dir = lrand() & 1023;
        s16 x = (m->x << 6) + icos(dir) * r, y = (m->y << 6) + isin(dir) * r;
        for (u16 st = lrange(1, 3) + m->hits * lrange(1, 3); st; st--)
        {
            dir += lrange(-98, 98);                      // +-0.6 radian
            step(&x, &y, dir);
            put(x >> 6, y >> 6, PIT);
            put(x >> 6, (y >> 6) + 1, LIP);
        }
    }
}

static void draw_crack(const Mark *m)
{
    for (u16 c = 0; c < 3 + m->hits; c++)
    {
        lcg = m->seed * 131 + c;                         // each arm its own: the crack grows
        u16 dir = lrand() & 1023;
        u16 from = c > 3 ? c - 3 : 0;
        s16 len = lrange(6, 10) + (m->hits - from) * lrange(2, 3);
        s16 fork = lrange(3, 7);
        s16 turn = lrange(80, 163) * (lrand() & 1 ? 1 : -1);
        s16 x = m->x << 6, y = m->y << 6;
        for (s16 st = 0; st < len; st++)
        {
            dir += lrange(-98, 98);
            step(&x, &y, dir);
            put(x >> 6, y >> 6, PIT);
            put(x >> 6, (y >> 6) + 1, LIP);
            if (st == fork && m->hits - from >= 3)       // a branch off the side
            {
                s16 bx = x, by = y;
                u16 bd = dir + turn;
                for (s16 b = 2 + (m->hits - from - 3) * 2; b; b--)
                {
                    bd += lrange(-98, 98);
                    step(&bx, &by, bd);
                    put(bx >> 6, by >> 6, PIT);
                }
            }
        }
    }
    s16 hole = m->hits - 3;                              // the middle breaks out
    if (hole > 0)
        for (s16 y = -hole - 1; y <= hole + 1; y++)
            for (s16 x = -hole - 2; x <= hole + 2; x++)
            {
                s16 d = (x * x * 9 / 16) + y * y;
                s16 rg = hole * 10 + 6 + ((x * 7 + y * 13 + m->seed) & 7);
                if (d * 100 > rg * rg)
                    continue;
                put(m->x + x, m->y + y, d * 100 < (rg - 10) * (rg - 10) ? HOLE : HOLE_EDGE);
            }
}

// the cells round a mark: each gets (or keeps) a marked copy, drawn again from its
// picture tile with every mark near it
// all: every mark near drawn again from the picture's pixels (a mark grown); else only m,
// drawn last over what its cells show now (a new mark: the same result, a mark's pixels
// instead of a screen's: ~1000 cycles a pixel on the 68000)
static void mark_cells(const Mark *m, bool all)
{
    s16 reach = m->crack ? 12 + m->hits * 3 : 4 + m->hits * 3;
    s16 c0 = (m->x - reach) >> 3, c1 = (m->x + reach) >> 3;
    s16 r0 = (m->y - reach) >> 3, r1 = (m->y + reach) >> 3;
    if (c1 - c0 >= 6) { c0 = ((m->x) >> 3) - 2; c1 = c0 + 5; }   // (at most 6 x 6)
    if (r1 - r0 >= 6) { r0 = ((m->y) >> 3) - 2; r1 = r0 + 5; }
    u32 (*px)[8] = (u32 (*)[8])display_scratch();   // (36 tiles: the stack is 2.5 KB)
    u8 lines[BLOCK], ks[BLOCK];
    u16 n = 0, had = cells_used;
    bpx = px;
    bline = lines;
    bx0 = c0 * 8;
    by0 = r0 * 8;
    bw = c1 - c0 + 1;
    bh = r1 - r0 + 1;
    for (u16 r = 0; r < bh; r++)
        brow[r] = r * bw;
    for (s16 cy = r0; cy <= r1; cy++)
        for (s16 cx = c0; cx <= c1; cx++)
        {
            s8 *g = &bgrid[(cy - r0) * bw + (cx - c0)];
            *g = -1;
            if (cy < 5 || cy > 24 || cx < 0 || cx > 39)
                continue;
            u16 cell = cy * 40 + cx, k;
            for (k = 0; k < cells_used && cell_of[k] != cell; k++)
                ;
            if (k == cells_used)
            {
                u16 e = display_picture_entry(cell);
                if (!e || cells_used >= CELLS)
                    continue;                    // (not the picture's own cell now)
                cell_of[k] = cell;
                orig[k] = e;
                cells_used++;
            }
            if (!all && k < had)
                display_read_tile(cell_base + k, px[n]);   // (marked already: as it is now)
            else
                display_entry_rows(orig[k], px[n]);
            lines[n] = (orig[k] >> 13) & 3;
            ks[n] = k;
            *g = n++;
        }
    prof(28);
    mt(1);
    if (!n)
        return;
    for (u16 i = 0; i < mark_count[here]; i++)
    {
        const Mark *o = &marks[here][i];
        if (!all && o != m)
            continue;
        if (o->x < bx0 - 40 || o->x > bx0 + bw * 8 + 40 || o->y < by0 - 40 || o->y > by0 + bh * 8 + 40)
            continue;
        if (o->crack)
            draw_crack(o);
        else
            draw_dent(o);
    }
    prof(30);
    mt(2);
    // (queued for the blank, slots in a row together: sent now, while the picture is drawn,
    // the 68000 waited for each, ~100 lines a blow. The cells' new entries go out in the
    // same blank just after them (display_send_rows), so no cell shows an empty tile.
    // All queued first: setting an entry may use the scratch room)
    // (ints off: a blow comes in the game logic, while the blank's interrupt may be sending
    // the last picture: the tiles and the entries pointing at them go out together)
    SYS_disableInts();
    for (u16 i = 0; i < n;)
    {
        u16 j = i + 1;
        while (j < n && ks[j] == ks[j - 1] + 1)
            j++;
        display_tiles(px[i], cell_base + ks[i], j - i, send_tm);
        i = j;
    }
    for (u16 i = 0; i < n; i++)
        display_set_picture_entry(cell_of[ks[i]], (orig[ks[i]] & 0xE000) | (cell_base + ks[i]));
    SYS_enableInts();
    prof(31);
    mt(3);
}

// --- the game's calls ---

void marks_screen(u16 s, const u16 *palette)
{
    here = s < SCREENS ? s : 0xFFFF;
    pal = palette;
    memset(mixed, 0xFF, sizeof(mixed));
    cells_used = 0;
    cell_base = wire_base = 0;
    if (here == 0xFFFF)
        return;
    cell_base = display_alloc_tiles(CELLS);
    wire_base = display_alloc_tiles(WIRES * 4);
    if (!cell_base)
        return;
    send_tm = DMA;                                    // (the screen's map is written at once)
    for (u16 i = 0; i < mark_count[here]; i++)
        mark_cells(&marks[here][i], FALSE);           // (in order, each over the last)
    send_tm = DMA_QUEUE_COPY;
    for (u16 i = 0; i < wire_count[here]; i++)
        wires[here][i].shown_a = 0x7FFF;              // (drawn afresh)
}

static void chips(s16 x, s16 y, u16 count)
{
    u8 l;
    u8 c = display_v2_pixel(x, y, &l);
    if (!c)
        return;
    u8 grey = mix(l, c, 4, 4, 4, 16);
    for (u16 k = 0; k < count; k++)
        fx_shard(x + rrange(-2, 2), y + rrange(-2, 2), x, y + 4, l, grey);
}

volatile u16 test_dent_frames;                // test: TV frames the last dent took

static void marks_wall_do(s16 gx, s16 gy, bool butt);
void marks_wall(s16 gx, s16 gy, bool butt)
{
    if (look != 1 || here == 0xFFFF || !cell_base || test_no_dents)
        return;
    u32 t0 = vtimer;
    marks_wall_do(gx, gy, butt);
    test_dent_frames = vtimer - t0;
}

static void marks_wall_do(s16 gx, s16 gy, bool butt)
{
    prof(3);
    mt(0);
    if (butt)
        sound_effect(SFX_THUD);               // (Godot's v2: her head thuds on the wall)
    s16 x = gx - 280, y = gy - 51;
    if (!butt)
    {
        x += rrange(-1, 1);                   // never quite the same spot
        y += rrange(-4, 4);
    }
    u8 l;
    if (!display_v2_pixel(x, y, &l))
        return;                               // (empty space: only chips would fly)
    Mark *m = NULL;
    for (u16 i = 0; i < mark_count[here]; i++)
    {
        Mark *o = &marks[here][i];
        s16 dx = o->x - x, dy = o->y - y, near = butt ? 16 : 3;
        if (o->crack == butt && dx * dx + dy * dy < near * near)
            m = o;
    }
    if (m)
    {
        u8 was = m->hits;
        m->hits = butt ? (m->hits < 8 ? m->hits + 1 : 8) : (m->hits + 2 < 5 ? m->hits + rrange(1, 2) : 5);
        if (m->hits != was)
            mark_cells(m, TRUE);              // (grown: all near it again; as big as it gets: as it was)
    }
    else
    {
        if (mark_count[here] >= MARKS)
            return;
        m = &marks[here][mark_count[here]++];
        *m = (Mark){x, y, random(), butt ? 1 : rrange(0, 2), butt};
        mark_cells(m, FALSE);
    }
    chips(m->x, m->y, butt ? 4 + m->hits * 2 : 8);
    prof(29);
    mt(4);
}

void marks_wire(s16 x, s16 y, s16 most)
{
    if (here == 0xFFFF || wire_count[here] >= WIRES)
        return;
    Wire *w = &wires[here][wire_count[here]++];
    s16 len = most * rrange(15, 60) / 100;
    w->x = x;
    w->y = y;
    w->len = len < 2 ? 2 : (len > 7 ? 7 : len);
    w->a = rrange(-11473, 11473);             // +-1.1 radian
    w->swing = rrange(-1252, 1252);           // +-0.12 radian a frame
    w->b = w->a;
    u8 l;
    display_v2_pixel(x, y, &l);
    w->line = l;
    w->colour = rnd(5);
    w->shown_a = 0x7FFF;
}

// a wire's shape into its 4 tiles: from the top middle of a 16x16 sprite
static void draw_wire(u16 k, const Wire *w)
{
    static const u8 RGB[6][3] = {{6, 1, 1}, {7, 6, 1}, {4, 4, 5}, {2, 4, 2}, {1, 2, 6}, {7, 4, 2}};
    u32 t[32];
    memset(t, 0, sizeof(t));
    u8 l;
    u8 under = display_v2_pixel(w->x, w->y, &l);
    u16 line = w->line;
    (void)l;
    u8 c = mix(line, under ? under : 1, RGB[w->colour][0], RGB[w->colour][1], RGB[w->colour][2], 16);
    u8 tipc = mix(line, under ? under : 1, RGB[5][0], RGB[5][1], RGB[5][2], 16);
    s16 x = 8 << 6, y = 0;
    for (u16 seg = 0; seg < 2; seg++)
    {
        u16 a = (u16)((seg ? w->b : w->a) >> 6);
        s16 dx = isin(a & 1023), dy = icos(a & 1023);   // (down when 0)
        for (s16 i = 0; i < w->len / 2 + 1; i++)
        {
            s16 px_ = x >> 6, py_ = y >> 6;
            if ((u16)px_ < 16 && (u16)py_ < 16)
                t[((px_ >> 3) * 2 + (py_ >> 3)) * 8 + (py_ & 7)] |= (u32)c << (28 - 4 * (px_ & 7));
            x += dx;
            y += dy;
        }
    }
    s16 px_ = x >> 6, py_ = y >> 6;
    if ((u16)px_ < 16 && (u16)py_ < 16)
    {
        u32 *r = &t[((px_ >> 3) * 2 + (py_ >> 3)) * 8 + (py_ & 7)];
        u16 sh = 28 - 4 * (px_ & 7);
        *r = (*r & ~(0xFUL << sh)) | ((u32)tipc << sh);
    }
    display_tiles(t, wire_base + k * 4, 4, DMA_QUEUE_COPY);
}

u16 marks_draw(u16 n, u16 max)
{
    clock++;
    if (here == 0xFFFF || !wire_base)
        return n;
    for (u16 i = 0; i < wire_count[here] && n < max; i++)
    {
        Wire *w = &wires[here][i];
        // a damped pendulum (debris.gd _tick_wires: swing -= 0.3 / length * sin(a), then
        // * 0.985); the far half trails behind the near one
        w->swing -= 49 * isin((u16)(w->a >> 6) & 1023) / w->len;
        w->swing -= w->swing / 67;
        w->a += w->swing;
        w->b += (w->a - w->b) / 4;
        if (((w->a >> 6) / 24) != w->shown_a / 24 || ((w->b >> 6) / 24) != w->shown_b / 24)
        {
            draw_wire(i, w);
            w->shown_a = w->a >> 6;
            w->shown_b = w->b >> 6;
        }
        if ((w->swing > 313 || w->swing < -313) && rnd(25) == 0)   // sparks off its tip
            fx_spark(w->x << 6, (w->y + w->len) << 6, rrange(-51, 51), rrange(-77, 13), 22);
        VDP_setSpriteFull(n, w->x - 8, w->y + TOP_BORDER, SPRITE_SIZE(2, 2),
                          TILE_ATTR_FULL(w->line, TRUE, FALSE, FALSE, wire_base + i * 4), n + 1);
        n++;
    }
    return n;
}
