// v2 look: Godot's arcs.gd on the Mega Drive (display only).
// - Bolts: where a C64 arc frame shows (its zigzags are rubbed out in the captured
//   tiles), each of its bolts is a 16x16 sprite taking a new shape every 2 frames: one of
//   8 drawn ahead by capture_wrecks.py as arcs.gd _shape does (a random length of the
//   C64's zigzag, its middle jumping a pixel, sometimes reaching on and forking; a shadow
//   2 pixels down and right) in the picture's nearest colours. (Drawn while playing they
//   cost the 68000 most of a frame.)
// - While bolts crackle, the shadows all over the screen flicker lighter: the picture's
//   dark colours are lightened in the palette (the Mega Drive's trick for flashes).
// - Pipes: energy pulsing down them (a white head with a fading tail).
// - Engines: blows on one dent it (sparks); the third wrecks it: blasts, pieces, sparks,
//   small fires, then blasts going off bit by bit; it stays wrecked (lamps out, scorched,
//   holed, the pipe snapped: tiles captured from Godot), spitting sparks and smoking.
#include "arcs.h"
#include "levels.h"
#include "fx.h"
#include "display.h"
#include "level.h"
#include "player.h"
#include "sound.h"

#define TILE 32
#define MAX_BOLTS 12                    // bolts showing at once (each path's tiles: bolt_vram)
#define PULSE_TILES 1760                // 2 tiles (8x16)
#define FP(v) ((s16)((v) * 64))
enum { WHITE = 7 };

// (the current level's: levels.h)
#define arcs (lv->arcs)
#define pipes (lv->pipes)
#define pipe_count (lv->pipe_count)
#define engines (lv->engines)
#define engine_count (lv->engine_count)

volatile u8 test_arcs_off;              // test: 1 no bolts, 2 no flash, 4 no arcs at all
volatile u16 test_engine_at;            // test: the screen's engine wrecked at this arcs clock (v2)
static u16 here = 0xFFFF;
static u16 clock;
static u8 arc_of[512];                  // map tile -> its ArcTile + 1 (0: not an arc frame)
#define MAX_PATHS 64
static s8 bolt_dx[MAX_PATHS], bolt_dy[MAX_PATHS];
static u8 path_on[MAX_PATHS];          // places showing each bolt path now
static u16 bolt_vram, arcs_paths;      // VRAM: 4 tiles a path (this screen's own)   // each bolt's sprite from its tile's top left

typedef struct { s16 x, y; u16 path; u8 place; bool on; } Bolt;   // sprite's top left (screen), ArcBolt, place
static Bolt bolts[MAX_BOLTS];
static u16 bolt_count;
static u16 shown[50];                   // the map tiles last looked at (to see changes)

static u16 bolt_line;                   // the palette line the bolts are drawn in
static const ArcShapes *set;            // this screen's bolts drawn ahead (NULL: no arcs here)

// the flash: the picture's palette with its shadows lightened, 4 ways (0 = as it is)
static u16 pal[4][48];
static u16 flash_shown;

// engines: per screen
#define SCREENS 16
static u8 dents[SCREENS];
static bool wrecked[SCREENS];
static const Engine *engine;            // this screen's, or NULL
static u16 last_dent;
static u16 pops[5];                     // clock when each later blast goes off (0: done)
static s16 pop_x[5], pop_y[5];

static u16 rnd(u16 n) { return n ? modu(random(), n) : 0; }   // (the 68000's divide)
static s16 rrange(s16 a, s16 b) { return a + (s16)rnd(b - a + 1); }

static u16 lum8(u16 c)                  // 0-255
{
    return (((c >> 1) & 7) * 77 + ((c >> 5) & 7) * 150 + ((c >> 9) & 7) * 28) * 255 / (7 * 255);
}

static u16 smooth(s16 e0, s16 e1, s16 x)  // smoothstep, 0-256 (e0 > e1 allowed)
{
    s32 t = ((s32)(x - e0) << 8) / (e1 - e0);
    if (t < 0) t = 0;
    if (t > 256) t = 256;
    return (u16)((t * t * (768 - 2 * t)) >> 16);
}

void arcs_init(void)
{
    memset(arc_of, 0, sizeof(arc_of));
    for (u16 i = 0; i < arcs->tile_count; i++)
        for (u16 j = 0; j < arcs->tiles[i].count; j++)
        {
            u16 b = arcs->tiles[i].first + j;
            if (b >= MAX_PATHS)
                continue;
            const ArcBolt *ab = &arcs->bolts[b];
            s16 minx = 99, miny = 99;
            for (u16 p = 0; p < ab->count; p++)
            {
                const ArcPoint *q = &arcs->points[ab->first + p];
                if (q->x < minx) minx = q->x;
                if (q->y < miny) miny = q->y;
            }
            bolt_dx[b] = minx - 4;
            bolt_dy[b] = miny - 4;
        }
    for (u16 i = 0; i < arcs->tile_count; i++)
        if (arcs->tiles[i].tile < 512)
            arc_of[arcs->tiles[i].tile] = i + 1;
}

bool arcs_wrecked(u16 s) { return s < SCREENS && wrecked[s]; }

const Engine *arcs_engine(u16 s)
{
    for (u16 i = 0; i < *engine_count; i++)
        if (engines[i].screen == s)
            return &engines[i];
    return NULL;
}

// a new screen (or look): its palette (for the flash and the bolts' colours)
static void place_bolts(u16 ti, u16 tile);
static void shape(u16 path);

void arcs_screen(u16 s, const u16 *palette)
{
    here = s;
    bolt_count = 0;
    memset(bolts, 0, sizeof(bolts));
    memset(path_on, 0, sizeof(path_on));
    bolt_vram = 0;
    memset(shown, 0xFF, sizeof(shown));
    flash_shown = 0;
    engine = arcs_engine(s);
    memset(pops, 0, sizeof(pops));
    set = NULL;
    for (u16 i = 0; i < arcs->set_count; i++)
        if (arcs->sets[i].screen == s)
        {
            set = &arcs->sets[i];
            bolt_line = set->line;
        }
    // the flash (arcs.gd FLASH): shadow = smoothstep(0.32, 0.12, lum) * smoothstep(0, 0.04, lum);
    // colour + colour * a * shadow, a = 0, 1/6, 2/6, 3/6
    for (u16 i = 0; i < 48; i++)
    {
        u16 c = palette[i];
        u16 l = lum8(c);
        u16 sh = (smooth(82, 31, l) * smooth(0, 10, l)) >> 8;      // 0-256
        u16 r0 = (c >> 1) & 7, g0 = (c >> 5) & 7, b0 = (c >> 9) & 7;
        u16 top = r0 > g0 ? (r0 > b0 ? r0 : b0) : (g0 > b0 ? g0 : b0);
        for (u16 k = 0; k < 4; k++)
        {
            // (with 8 levels a channel, lightening each by its own fraction turns greys
            // blue or red: all three go up by the same step instead)
            u16 a = sh * k / 6;                                     // 0-128
            u16 d = (top * a + 128) >> 8;
            u16 r = r0 + d, g = g0 + d, b = b0 + d;
            pal[k][i] = (r > 7 ? 7 : r) << 1 | (g > 7 ? 7 : g) << 5 | (b > 7 ? 7 : b) << 9;
        }
    }
    if (set)
    {
        arcs_paths = 0;
        for (u16 i = 0; i < arcs->tile_count; i++)
            if (arcs->tiles[i].first + arcs->tiles[i].count > arcs_paths)
                arcs_paths = arcs->tiles[i].first + arcs->tiles[i].count;
        if (arcs_paths > MAX_PATHS)
            arcs_paths = MAX_PATHS;
        bolt_vram = display_alloc_tiles(arcs_paths * 4);
        for (u16 b = 0; b < arcs_paths; b++)
            shape(b);
    }
    for (u16 ti = 0; ti < 50 && s != 0xFFFF; ti++)       // (the screen's arc frames now)
    {
        u16 t = map_tiles[ti];
        if (t < 512 && arc_of[t])
            place_bolts(ti, t);
    }
}

// --- bolts ---

// a new shape for bolt k: one of those drawn ahead for this screen (capture_wrecks.py,
// as arcs.gd _shape), straight from the cartridge to the sprite's tiles

static void shape(u16 path)
{
    if (!set || !bolt_vram)
        return;
    const u32 *t = set->tiles + ((u32)path * arcs->shapes + (random() & 7)) * 4 * 8;
    u16 to = bolt_vram + path * 4;
    // (SGDK's light DMA call: the full one's checks cost; it only matters at a 128 KB edge)
    if ((((u32)t) & 0x1FFFF) + 128 <= 0x20000)
        DMA_queueDmaFast(DMA_VRAM, (void *)t, to * 32, 64, 2);
    else
        display_tiles(t, to, 4, DMA_QUEUE);
}

// The bolts of place ti (row * 10 + column) anew: its old ones' sprites freed, its new
// arc frame's bolts in free sprites, each with a fresh shape.
static void place_bolts(u16 ti, u16 tile)
{
    for (u16 k = 0; k < MAX_BOLTS; k++)
        if (bolts[k].on && bolts[k].place == ti)
        {
            bolts[k].on = FALSE;
            bolt_count--;
            path_on[bolts[k].path]--;
        }
    shown[ti] = tile;
    u8 a = tile < 512 ? arc_of[tile] : 0;
    if (!a)
        return;
    const ArcTile *at = &arcs->tiles[a - 1];
    s16 x0 = (ti % 10) * TILE, y0 = 40 + (ti / 10) * TILE;
    u16 k = 0;
    for (u16 j = 0; j < at->count; j++)
    {
        while (k < MAX_BOLTS && bolts[k].on)
            k++;
        if (k >= MAX_BOLTS)
            return;
        u16 b = at->first + j;
        bolts[k] = (Bolt){x0 + bolt_dx[b], y0 + bolt_dy[b], b, ti, TRUE};
        bolt_count++;
        path_on[b]++;
    }
}

// --- engines ---

static void sparks_at(s16 x, s16 y, u16 count)
{
    for (u16 k = 0; k < count; k++)
        fx_spark(FP(x), FP(y), rrange(-FP(1.5), FP(1.5)), rrange(-FP(2.0), FP(0.5)), 22);
}

// pieces of the scenery in a box flying out (debris.gd burst_area)
static void burst_area(s16 x0, s16 y0, s16 x1, s16 y1, u16 count)
{
    s16 mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
    for (u16 k = 0; k < count; k++)
    {
        s16 x = rrange(x0, x1 - 2) & ~1, y = rrange(y0, y1 - 2) & ~1;
        u8 l;
        u8 c = display_v2_pixel(x, y, &l);
        if (c)
            fx_shard(x, y, mx, my, l, c);
    }
}

static void wreck(void)
{
    const Engine *e = engine;
    s16 x0 = e->box[0], y0 = e->box[1], x1 = e->box[2], y1 = e->box[3];
    wrecked[here] = TRUE;
    sound_effect(SFX_BREAK);
    display_wreck(e);                                          // lamps out, scorched, holed
    burst_area(x0, y0, x1, y1, 16);
    for (u16 k = 0; k < 4; k++)                                // it keeps burning and crackling
        fx_smoulder_kind(rrange(x0, x1), y0 + (y1 - y0) * rrange(20, 95) / 100, k % 2 == 0);
    s16 cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    fx_flash(cx, cy);                                          // (Godot: a white-hot puff)
    for (u16 k = 0; k < 5; k++)                                // then goes off again, bit by bit
    {
        pops[k] = clock + 12 + k * rrange(10, 22);
        pop_x[k] = rrange(x0, x1);
        pop_y[k] = rrange(y0, y1);
    }
    for (u16 k = 0; k < 20; k++)
        fx_spark(FP(cx + rrange(-12, 12)), FP(cy + rrange(-8, 8)), rrange(-FP(2), FP(2)), rrange(-FP(2.5), FP(0.5)), 22);
}

// a blow (the attack's probe box, game coordinates: player.gd's struck signal)
void arcs_struck(s16 gx0, s16 gy0, s16 gx1, s16 gy1)
{
    if (look != 1 || !engine || here >= SCREENS || wrecked[here])
        return;
    const Engine *e = engine;
    s16 hx0 = gx0 - 280, hy0 = gy0 - 51, hx1 = gx1 - 280, hy1 = gy1 - 51;
    s16 bx0 = e->box[0], by0 = e->box[1], bx1 = e->box[2], by1 = e->box[3] + e->reach;
    if (hx1 <= bx0 || hx0 >= bx1 || hy1 <= by0 || hy0 >= by1 || (u16)(clock - last_dent) < 10)
        return;
    last_dent = clock;
    s16 ax = ((hx0 > bx0 ? hx0 : bx0) + (hx1 < bx1 ? hx1 : bx1)) / 2;
    s16 ay = ((hy0 > by0 ? hy0 : by0) + (hy1 < by1 ? hy1 : by1)) / 2;
    if (ay > e->box[3]) ay = e->box[3];
    sparks_at(ax, ay, 10);
    sound_effect(SFX_HURT);
    if (++dents[here] >= e->hits)
        wreck();
}

// The shot, each step (player.gd emits struck with its box too). In Godot's v2 a shot
// going up stops at the engine's underside and dents it; here the shot plays on as on
// the C64 (both looks must play the same) but is hidden from there up, and dents it once.
static bool shot_dented;

void arcs_shot(s16 gx0, s16 gy0, s16 gx1, s16 gy1, bool up)
{
    if (look != 1 || !engine || !up || shot_dented)
        return;
    const Engine *e = engine;
    s16 hx0 = gx0 - 280, hy0 = gy0 - 51, hx1 = gx1 - 280;
    if (hx1 <= e->box[0] || hx0 >= e->box[2] || hy0 > e->underside)
        return;
    shot_dented = TRUE;
    if (here >= SCREENS || wrecked[here])
    {
        sparks_at((hx0 + hx1) / 2, e->underside, 6);
        return;
    }
    sparks_at((hx0 + hx1) / 2, e->underside, 10);
    fx_effect(0x0A, ((hx0 + hx1) / 2) - 12 + 280, e->underside - 10 + 51);   // its spark
    sound_effect(SFX_HURT);
    if (++dents[here] >= e->hits)
        wreck();
}

bool arcs_hides(s16 x, s16 y)
{
    const Engine *e = engine;
    return look == 1 && e && x >= e->box[0] && x < e->box[2] && y < e->underside && y >= e->box[1] - 8;
}

// --- each frame ---

void arcs_tick(void)
{
    clock++;
    if (test_arcs_off & 4)
        return;
    if (player.shot_y == 0 || player.shot_effect)
        shot_dented = FALSE;
    if (here == 0xFFFF)
        return;
    if (test_engine_at && clock == test_engine_at && look == 1 && engine && here < SCREENS && !wrecked[here])
        wreck();
    // (only the arc frames matter: the screen's other animations change tiles all the time)
    if (!(test_arcs_off & 1))
    {
        // only the map tiles that changed this frame (level.c's list, before display.c
        // draws and empties it): a scan of all 50 each frame cost ten lines
        for (u16 i = 0; i < tile_count; i++)
        {
            u16 ti = tile_list[i], t = map_tiles[ti];
            u16 a = t < 512 && arc_of[t] ? t : 0xFFFF;
            if (shown[ti] != a)
                place_bolts(ti, a);
        }
        // each bolt a new shape every 4 frames (arcs.gd: 2), a quarter of them each frame
        // (each bolt path's shape is shared by every place showing it)
        for (u16 b = clock & 3; b < MAX_PATHS && b < arcs_paths; b += 4)
            if (path_on[b])
                shape(b);
    }
    // the flash: shadows lighter, jumping with the bolts
    u16 f = 0;
    if (bolt_count)
    {
        f = rnd(4);
        if (bolt_count < 2)
            f = f / 2;
    }
    if (f != flash_shown && !(test_arcs_off & 2))
    {
        PAL_setColors(0, pal[f], 48, DMA_QUEUE);
        flash_shown = f;
    }
    // the wrecked engine: later blasts, sparks spitting, smoke
    if (engine && here < SCREENS && wrecked[here])
    {
        for (u16 k = 0; k < 5; k++)
            if (pops[k] && clock == pops[k])
            {
                pops[k] = 0;
                sound_effect(SFX_HURT);
                fx_flash(pop_x[k], pop_y[k]);
                sparks_at(pop_x[k], pop_y[k], 8);
                burst_area(pop_x[k] - 6, pop_y[k] - 6, pop_x[k] + 6, pop_y[k] + 6, 4);
            }
        const Engine *e = engine;
        if (modu(clock, 50) == 0 && rnd(10) < 7)
            for (u16 k = 0; k < 4; k++)
                fx_spark(FP(rrange(e->box[0], e->box[2])), FP(e->box[1] + (e->box[3] - e->box[1]) * rrange(50, 90) / 100),
                         rrange(-FP(1.2), FP(1.2)), rrange(-FP(1.6), FP(0.2)), 22);
        if (modu(clock, 12) == 0)                                   // smoke from its top
            fx_smoke(rrange(e->box[0] + 8, e->box[2] - 8), e->box[1] + 4);
    }
}

u16 arcs_draw(u16 n, u16 max)
{
    for (u16 k = 0; k < MAX_BOLTS && n < max; k++)
        if (bolts[k].on)
        {
            VDP_setSpriteFull(n, bolts[k].x, bolts[k].y + TOP_BORDER, SPRITE_SIZE(2, 2),
                              TILE_ATTR_FULL(bolt_line, TRUE, FALSE, FALSE, bolt_vram + bolts[k].path * 4), n + 1);
            n++;
        }
    // the pipes' pulses: a bright head with a fading tail (arcs.gd _pulse_at), not on a
    // wrecked engine's screen
    if (!(here < SCREENS && wrecked[here]))
        for (u16 i = 0; i < *pipe_count && n < max; i++)
        {
            const ArcPipe *p = &pipes[i];
            if (p->screen != here)
                continue;
            u16 t = (clock + i * 23) & 63;
            if (t > 40)
                continue;
            s16 head = p->top + (p->bottom - p->top) * t / 40;
            VDP_setSpriteFull(n, p->x - 1, head - 15 + TOP_BORDER, SPRITE_SIZE(1, 2),
                              TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, PULSE_TILES), n + 1);
            n++;
        }
    return n;
}

void arcs_load(void)
{
    // the pulse: 3 pixels wide, its head at the bottom, its tail thinning out above
    static const u8 M4[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
    u32 t[16];
    memset(t, 0, sizeof(t));
    for (u16 i = 0; i < 8; i++)
    {
        u16 y = 15 - i;
        for (u16 x = 0; x < 3; x++)
            if ((16 - 2 * i) > M4[(y & 3) * 4 + (x & 3)])
                t[(y >> 3) * 8 + (y & 7)] |= (u32)WHITE << (28 - 4 * x);
    }
    VDP_loadTileData(t, PULSE_TILES, 2, DMA);
}
