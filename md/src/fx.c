// v2 look: what Godot's v2 adds when things are struck or smashed (blasts.gd, debris.gd),
// out of hardware sprites:
// - a fireball (and its white flash): 7 frames drawn ahead of time (make_fx.py), 32x32 or
//   16x16; big ones billow (more balls going off round it, a frame or few later);
// - embers flying out and sparks that fall and skitter along the floors (1-pixel sprites);
// - pieces of what broke (2x2 pixels in its own colours) falling, landing on the floors
//   and lying there a while;
// - smoke rising after;
// - a few small fires or crackles of sparks left where it broke, per screen (as Godot,
//   they burn only while the player is there to see them).
// Positions are screen pixels with 6 fraction bits (fix16). Sprites: palette line 3 slots
// 7-15 hold the fire colours; the pieces use the picture's own palette lines.
#include "fx.h"
#include "trig.h"
#include "display.h"
#include "level.h"

extern const u32 fx_big[], fx_small[], fx_dot2[], fx_dot1[], fx_puff[], fx_star[], fx_flame[], fx_splash[];

// VRAM (display.c moves plane B and the window onto plane A's map to free this)
#define FX_BIG 1536                 // 7 x 16
#define FX_SMALL (FX_BIG + 112)     // 7 x 4
#define FX_DOT2 (FX_SMALL + 28)     // colour k: + k - 1
#define FX_DOT1 (FX_DOT2 + 15)      // colour k (7-13): + k - 7
#define FX_PUFF (FX_DOT1 + 7)       // dense, thin
#define FX_STAR (FX_PUFF + 2)       // big, small
#define FX_FLAME (FX_STAR + 2)      // 4 x 2
#define FX_SPLASH 1976              // 4 x 16 (past the sprite table: free VRAM up to 2047)

enum { WHITE = 7, YELLOW, ORANGE, RED, DARK, SOOT, SMOKE };    // line 3 (14, 15: shadow/highlight)
#define HOT WHITE
#define BALL_LIFE 28
#define GRAVITY 14                  // 0.22 px per frame per frame
#define FP(v) ((s16)((v) * 64))

typedef struct { s16 x, y, vx, vy; u8 kind, age, life, colour; } Bit;
enum { EMBER, SPARK, SHARD, SMOKEPUFF, STAR, DROP };
// a DROP's colour: its slot (line 3), DROP_STUCK on a wall oozing down, DROP_LYING a pool
#define DROP_STUCK 0x80
#define DROP_LYING 0x40

#define MAX_BITS 44                 // 16 of them kept for the pieces (sprites and time:
#define MAX_SPARKS 28               // Godot throws hundreds of pixels; the 68000 can't)
static Bit bits[MAX_BITS];
static u16 bit_count, spark_count;

typedef struct { s16 x, y; s8 delay; u8 age; bool big; } Ball;
#define MAX_BALLS 14
static Ball balls[MAX_BALLS];
static u16 ball_count;

typedef struct { s16 x0, y0, x1, y1; s8 delay; } Pending;
#define MAX_PENDING 6
static Pending pending[MAX_PENDING];
static u16 pending_count;

// people's blood bursting (blasts.gd _splashes): a lumpy blob swelling and tearing
typedef struct { s16 x, y; s8 delay; u8 age; } Splash;
#define MAX_SPLASHES 4
#define SPLASH_LIFE 16
static Splash splashes[MAX_SPLASHES];
static u16 splash_count;

// fires left burning: per screen
typedef struct { s16 x, y; u16 age, life; u8 seed; bool fire; } Spot;
#define SPOTS 5
#define SCREENS 16                  // (level 1 has 8)
static Spot spots[SCREENS][SPOTS];
static u8 spot_count[SCREENS];
static u16 here;
static u16 clock;

static void ember_life(Bit *b, u8 life);
// (modu/divs/muls: the 68000's own 16-bit divide and multiply; C's would call 32-bit
// library routines, hundreds of cycles each, the same results)
static u16 rnd(u16 n) { return n ? modu(random(), n) : 0; }
static s16 rrange(s16 a, s16 b) { return a + (s16)rnd(b - a + 1); }

void fx_init(void)
{
    VDP_loadTileData(fx_big, FX_BIG, 112, DMA);
    VDP_loadTileData(fx_small, FX_SMALL, 28, DMA);
    VDP_loadTileData(fx_dot2, FX_DOT2, 15, DMA);
    VDP_loadTileData(fx_dot1, FX_DOT1, 7, DMA);
    VDP_loadTileData(fx_puff, FX_PUFF, 2, DMA);
    VDP_loadTileData(fx_star, FX_STAR, 2, DMA);
    VDP_loadTileData(fx_flame, FX_FLAME, 8, DMA);
    VDP_loadTileData(fx_splash, FX_SPLASH, 64, DMA);
}

void fx_clear(void)
{
    bit_count = spark_count = ball_count = pending_count = splash_count = 0;
}

void fx_screen(u16 s)
{
    fx_clear();
    here = s;
}

static Bit *add_bit(u8 kind)
{
    if (bit_count >= MAX_BITS || (kind != SHARD && spark_count >= MAX_SPARKS))
        return NULL;
    if (kind != SHARD && kind != DROP)
        spark_count++;
    Bit *b = &bits[bit_count++];
    b->kind = kind;
    b->age = 0;
    return b;
}

// a direction (0-1023) and speed (fix16): velocity
static void aim(Bit *b, u16 angle, s16 speed)
{
    b->vx = (s16)(muls(icos(angle), speed) >> 6);
    b->vy = (s16)(muls(isin(angle), speed) >> 6);
}

static void sparks(s16 x, s16 y, u16 count)
{
    for (u16 k = 0; k < count; k++)
    {
        Bit *b = add_bit(SPARK);
        if (!b)
            return;
        b->x = x;
        b->y = y;
        aim(b, 512 + rnd(536), rrange(FP(0.6), FP(3.2)));   // mostly up and out
        b->life = rrange(10, 34);
        b->colour = (u8[]){WHITE, WHITE, YELLOW, ORANGE}[rnd(4)];
    }
}

static void add_ball(s16 x, s16 y, bool big, s8 delay)
{
    Ball *b;
    if (ball_count < MAX_BALLS)
        b = &balls[ball_count++];
    else                                          // all in use: the oldest makes way
    {
        b = &balls[0];
        for (u16 i = 1; i < MAX_BALLS; i++)
            if (balls[i].age > b->age)
                b = &balls[i];
    }
    b->x = x;
    b->y = y;
    b->big = big;
    b->delay = delay;
    b->age = 0;
}

// blasts.gd start(): a fireball where `box` is (screen pixels)
static void start(s16 x0, s16 y0, s16 x1, s16 y1)
{
    s16 w = x1 - x0, h = y1 - y0;
    s16 cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    s16 s = (w > h ? w : h) / 2;
    if (s < 6) s = 6;
    if (s > 22) s = 22;
    add_ball(cx, cy, s >= 12, 0);
    u16 lobes = s < 10 ? 1 : (s < 16 ? 2 : 4);
    for (u16 k = 0; k < lobes; k++)
        add_ball(cx + rrange(-w * 2 / 5, w * 2 / 5), cy + rrange(-h * 2 / 5, h * 3 / 10), FALSE, rrange(2, 7));
    for (u16 k = 0; k < (10 + s) / 2; k++)
    {
        Bit *b = add_bit(EMBER);
        if (!b)
            break;
        b->x = FP(cx);
        b->y = FP(cy);
        aim(b, rnd(1024), (s16)(((s32)rrange(FP(0.6), FP(2.4)) * (38 + s * 64 / 22)) >> 6));
        b->vy -= FP(0.4);
        ember_life(b, rrange(18, 45));
    }
    for (u16 k = 0; k < 2 + s / 5; k++)
    {
        Bit *b = add_bit(SMOKEPUFF);
        if (!b)
            break;
        b->x = FP(cx + rrange(-w / 2, w / 2));
        b->y = FP(cy + rrange(-h * 2 / 5, h / 5));
        b->vx = rrange(-5, 5);
        b->vy = -rrange(10, 20);
        b->age = 0;
        b->colour = rrange(8, 18);            // frames still to wait
        b->life = rrange(55, 95);
    }
    sparks(FP(cx), FP(cy), 4 + s * 3 / 10);
}

// blasts.gd impact(): a blow landing: a hot star and a few sparks
static void impact(s16 x, s16 y)
{
    Bit *b = add_bit(STAR);
    if (b)
    {
        b->x = FP(x);
        b->y = FP(y);
        b->vx = b->vy = 0;
        b->life = 4;
    }
    for (u16 k = 0; k < 7; k++)
    {
        Bit *e = add_bit(EMBER);
        if (!e)
            break;
        e->x = FP(x);
        e->y = FP(y);
        aim(e, rnd(1024), rrange(FP(0.8), FP(2.0)));
        ember_life(e, rrange(6, 14));
    }
    sparks(FP(x), FP(y), 4);
}

void fx_effect(u8 kind, s16 ex, s16 ey)
{
    s16 x = ex - 280 + 12, y = ey - 51 + 10;
    if (kind == 1)
        start(x - 7, y - 7, x + 7, y + 7);        // pop: something bursts
    else if (kind != 7)
        impact(x, y);                             // a blow lands, not broken yet
}

// blasts.gd wreck(): a big blast in the middle, smaller ones across it after
void fx_wreck(s16 x0, s16 y0, s16 x1, s16 y1)
{
    s16 cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    s16 a0 = cx - 16, b0 = cy - 14, a1 = cx + 16, b1 = cy + 14;
    if (a0 < x0 - 6) a0 = x0 - 6;
    if (b0 < y0 - 6) b0 = y0 - 6;
    if (a1 > x1 + 6) a1 = x1 + 6;
    if (b1 > y1 + 6) b1 = y1 + 6;
    start(a0, b0, a1, b1);
    s32 area = (s32)(x1 - x0) * (y1 - y0);
    u16 more = area / 500;
    if (more < 1) more = 1;
    if (more > 4) more = 4;
    for (u16 k = 0; k < more && pending_count < MAX_PENDING; k++)
    {
        Pending *p = &pending[pending_count++];
        s16 px = x0 + rnd(x1 - x0), py = y0 + rnd(y1 - y0), s = rrange(4, 8);
        p->x0 = px - s;
        p->y0 = py - s;
        p->x1 = px + s;
        p->y1 = py + s;
        p->delay = rrange(4, 10) + k * rrange(5, 9);
    }
}

void fx_shard(s16 x, s16 y, s16 mx, s16 my, u8 line, u8 colour)
{
    Bit *b = add_bit(SHARD);
    if (!b)
        return;
    b->x = FP(x);
    b->y = FP(y);
    s16 dx = x - mx, dy = y - my;                 // out from the middle
    s16 ax = dx < 0 ? -dx : dx, ay = dy < 0 ? -dy : dy;
    s16 len = (ax > ay ? ax + ay / 2 : ay + ax / 2) + 1;
    s16 q = divs((s32)rrange(FP(0.2), FP(1.2)) << 4, len);   // speed out / distance (x16)
    b->vx = ((dx * q) >> 4) + rrange(-FP(0.4), FP(0.4));
    b->vy = ((dy * q) >> 5) - rrange(0, FP(1.6));
    b->colour = (line << 4) | colour;
    b->life = rrange(90, 160);                    // then it's gone (lying on the floor)
    b->age = rnd(12);
}

// blasts.gd gore(): a person dying (`box`, screen pixels): no fire, a splash of blood (and
// a smaller one just after, goo()'s second) and drops of it thrown up and out, falling,
// sticking to the walls and oozing, or lying in pools a while. (Godot throws ~80 globs; 12
// here, the 68000's time and sprites. Its chunks of the body: display.c, fx_shard.) The
// blood is the effects' dark red (DARK), its edge soot, as near as palette line 3 has to
// Godot's GORE.
void fx_gore(s16 x0, s16 y0, s16 x1, s16 y1)
{
    s16 w = x1 - x0, h = y1 - y0;
    s16 cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    for (u16 k = 0; k < 2 && splash_count < MAX_SPLASHES; k++)
    {
        Splash *s = &splashes[splash_count++];
        s->x = cx + (k ? rrange(-4, 4) : 0);
        s->y = cy + (k ? rrange(-3, 3) : 0);
        s->delay = k * 2;
        s->age = 0;
    }
    for (u16 k = 0; k < 12; k++)
    {
        Bit *b = add_bit(DROP);
        if (!b)
            break;
        b->x = FP(cx + divs(muls(w, rrange(-40, 40)), 100));
        b->y = FP(cy + divs(muls(h, rrange(-40, 40)), 100));
        aim(b, 538 + rnd(460), rrange(FP(0.8), FP(3.0)));   // up and out
        if (rnd(10) < 3)
            b->vy = (b->vy < 0 ? -b->vy : b->vy) >> 1;      // some thrown down and out
        b->colour = rnd(4) ? DARK : SOOT;
        b->life = rrange(120, 200);
    }
}

// blasts.gd start(): an explosion where `box` is (screen pixels): an enemy dying
void fx_blast(s16 x0, s16 y0, s16 x1, s16 y1)
{
    start(x0, y0, x1, y1);
}

void fx_flash(s16 x, s16 y)
{
    add_ball(x, y, FALSE, 0);
}

void fx_spark(s16 x, s16 y, s16 vx, s16 vy, u8 life)
{
    Bit *b = add_bit(SPARK);
    if (!b)
        return;
    b->x = x;
    b->y = y;
    b->vx = vx;
    b->vy = vy;
    b->life = life;
    b->colour = (u8[]){WHITE, WHITE, YELLOW, ORANGE}[rnd(4)];
}

void fx_smoke(s16 x, s16 y)
{
    Bit *b = add_bit(SMOKEPUFF);
    if (!b)
        return;
    b->x = FP(x);
    b->y = FP(y);
    b->vx = rrange(-4, 4);
    b->vy = -rrange(12, 20);
    b->colour = 0;
    b->life = rrange(40, 60);
}

void fx_smoulder_kind(s16 x, s16 y, bool fire)
{
    fx_smoulder(x, y);
    if (here < SCREENS && spot_count[here])
        spots[here][spot_count[here] - 1].fire = fire;
}

void fx_smoulder(s16 x, s16 y)
{
    if (here >= SCREENS || spot_count[here] >= SPOTS)
        return;                                   // (screens past SCREENS keep no fires)
    Spot *s = &spots[here][spot_count[here]++];
    s->x = x;
    s->y = y;
    s->age = 0;
    s->life = rrange(200, 1500);
    s->seed = rnd(256);
    s->fire = rnd(10) < 6;
}

// The floors by screen line (made again when the walls change): the first floor on each
// line (+1; 0 = none), the next on the same line, each one's ends in screen pixels.
static u8 floor_first[200], floor_next[MAX_WALLS];
static u8 floor_from[201];          // the first line from this one down with a floor (200: none)
static s16 floor_x0[MAX_WALLS], floor_x1[MAX_WALLS];
static u16 floors_made = 0xFFFF;

static void make_floors(void)
{
    memset(floor_first, 0, sizeof(floor_first));
    WallList *list = &walls[WALL_FLOOR];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *f = &list->e[i];
        s16 fy = f->b - 51;
        if (fy < 0 || fy >= 200)
            continue;
        floor_x0[i] = f->a * 2 - 24;
        floor_x1[i] = f->c * 2 - 24;
        floor_next[i] = floor_first[fy];
        floor_first[fy] = i + 1;
    }
    floor_from[200] = 200;
    for (s16 y = 199; y >= 0; y--)
        floor_from[y] = floor_first[y] ? y : floor_from[y + 1];
    floors_made = walls_version;
}

// a floor crossed going from y0 to y1 at x (fix16): its screen y, or -1 (debris.gd _floor_between)
static s16 floor_between(s16 x, s16 y0, s16 y1)
{
    s16 px = x >> 6, a = (y0 >> 6) + 2, b = (y1 >> 6) + 2;
    if (b <= a - 1 || a < 0)
        return -1;
    if (b > 199)
        b = 199;
    if (a > b)
        return -1;
    for (s16 y = floor_from[a]; y <= b; y = floor_from[y + 1])
        for (u16 f = floor_first[y]; f; f = floor_next[f - 1])
            if (px >= floor_x0[f - 1] && px < floor_x1[f - 1])
                return y;
    return -1;
}

void fx_tick(void)
{
    clock++;
    if (floors_made != walls_version)
        make_floors();
    for (u16 i = 0; i < pending_count;)
    {
        Pending *p = &pending[i];
        if (--p->delay <= 0)
        {
            start(p->x0, p->y0, p->x1, p->y1);
            pending[i] = pending[--pending_count];
        }
        else
            i++;
    }
    for (u16 i = 0; i < ball_count;)
    {
        Ball *b = &balls[i];
        if (b->delay > 0)
            b->delay--;
        else if (++b->age >= BALL_LIFE)
        {
            balls[i] = balls[--ball_count];
            continue;
        }
        i++;
    }
    // (a pointer, the velocities in registers: the 68000 does each bit's step in about one
    // raster line, and there can be 44)
    Bit *b = bits, *end = bits + bit_count;
    while (b < end)
    {
        u8 kind = b->kind;
        if (kind == SMOKEPUFF && b->colour)
        {
            b->colour--;                          // still to come
            b++;
            continue;
        }
        if (++b->age >= b->life)
        {
            if (kind != SHARD && kind != DROP)
                spark_count--;
            *b = *--end;
            continue;
        }
        s16 vx = b->vx, vy = b->vy;
        switch (kind)
        {
        case EMBER:                               // light, slowing, rising a little
            vx -= vx >> 4;
            vy -= vy >> 4;
            vy -= 1;
            break;
        case SPARK:
            vy += GRAVITY * 4 / 5;
            vx -= vx >> 5;
            vy -= vy >> 5;
            break;
        case SHARD:
            if (vx == 0 && vy == 0)
            {
                b++;                              // lying on the floor
                continue;
            }
            vy += GRAVITY;
            break;
        case SMOKEPUFF:
            vx -= vx >> 6;
            break;
        case DROP:                                // blood (blasts.gd goo's globs)
            if (b->colour & DROP_LYING)
            {
                b++;                              // a pool on the floor
                continue;
            }
            if (b->colour & DROP_STUCK)
            {
                // on the wall: oozing down, now and then letting go (a drop falls off)
                vy = 3;
                if (b->vx > 6 * 64 && rnd(50) == 0)     // (6 px down, then 2% a frame)
                {
                    b->colour &= ~DROP_STUCK;
                    vx = vy = 0;
                }
                else
                {
                    b->vx += vy;                  // (vx keeps how far it has oozed)
                    b->y += vy;
                    b++;
                    continue;
                }
            }
            vy += 10;                             // heavy (0.16 px a frame a frame)
            vx -= vx >> 6;
            vy -= vy >> 6;
            if (b->age > 6 && rnd(29) == 0)
            {
                b->colour |= DROP_STUCK;          // it sticks to the wall
                b->vx = 0;
                b->vy = 0;
                b++;
                continue;
            }
            break;
        }
        s16 before = b->y;
        s16 x = b->x + vx, y = before + vy;
        if ((kind == SPARK || kind == SHARD || kind == DROP) && vy > 0)
        {
            s16 land = floor_between(x, before, y);
            if (land >= 0)
            {
                y = (land - 2) << 6;
                if (kind == DROP)                  // splat: a pool, lying a while
                {
                    b->colour |= DROP_LYING;
                    vx = vy = 0;
                }
                else if (kind == SPARK)            // skitter along the floor
                {
                    vx = divs(muls(vx, 3), 5);
                    vy = -divs(muls(vy, 7), 20);
                }
                else if (vy > FP(1.2))             // a piece bounces once, then lies
                {
                    vy = -vy / 4;
                    vx /= 2;
                }
                else
                    vx = vy = 0;
            }
            if (y > FP(200) || x < FP(-8) || x > FP(328))
                b->age = b->life - 1;
        }
        b->x = x;
        b->y = y;
        b->vx = vx;
        b->vy = vy;
        b++;
    }
    bit_count = end - bits;
    for (u16 i = 0; i < splash_count;)
    {
        Splash *s = &splashes[i];
        if (s->delay > 0)
            s->delay--;
        else if (++s->age >= SPLASH_LIFE)
        {
            splashes[i] = splashes[--splash_count];
            continue;
        }
        i++;
    }
    // fires left burning: now and then a crackle of sparks, or an ember and smoke off a fire
    for (u16 k = 0; here < SCREENS && k < spot_count[here]; k++)
    {
        Spot *s = &spots[here][k];
        if (s->age >= s->life)
            continue;
        s->age++;
        u16 t = modu((u32)s->age + s->seed, 60);
        if (!s->fire && t == 0 && rnd(10) < 8)
            sparks(FP(s->x), FP(s->y), rrange(3, 6));
        else if (s->fire && t % 20 == 0 && rnd(3) == 0)
        {
            Bit *b = add_bit(SMOKEPUFF);
            if (b)
            {
                b->x = FP(s->x - 3);
                b->y = FP(s->y - 18);
                b->vx = rrange(-4, 4);
                b->vy = -rrange(8, 14);
                b->colour = 0;
                b->life = rrange(40, 70);
            }
        }
    }
}

static inline u16 sprite(u16 n, s16 x, s16 y, u8 size, u16 attr)
{
    VDPSprite *sp = &vdpSpriteCache[n];
    sp->y = y + 0x80;
    sp->size = size;
    sp->link = n + 1;
    sp->attribut = attr;
    sp->x = x + 0x80;
    return n + 1;
}

static u8 ember_colour(const Bit *b)
{
    u16 f = mulu(b->age, b->colour) >> 8;           // white-hot, cooling to dark red
    return HOT + (f > 5 ? 5 : f);                 // white, yellow, orange, red, dark, soot
}

static void ember_life(Bit *b, u8 life)
{
    b->life = life;
    u16 k = 6 * 256 / life;
    b->colour = k > 255 ? 255 : k;
}

u16 fx_draw(u16 n, u16 max)
{
    // fires on this screen first (they last), then the fireballs, then the bits; the bits'
    // order turns each frame so that where too many share lines they flicker, not vanish
    for (u16 k = 0; here < SCREENS && k < spot_count[here] && n < max; k++)
    {
        Spot *s = &spots[here][k];
        if (!s->fire || s->age >= s->life)
            continue;
        u16 f = ((clock >> 2) + s->seed) & 3;
        if (s->life - s->age < 60 && (clock & 2))
            f = 3;                                // dying down
        n = sprite(n, s->x - 3, s->y - 16 + TOP_BORDER, SPRITE_SIZE(1, 2),
                          TILE_ATTR_FULL(PAL3, TRUE, FALSE, (s->seed & 1), FX_FLAME + f * 2));
    }
    for (u16 i = 0; i < splash_count && n < max; i++)
    {
        Splash *s = &splashes[i];
        if (s->delay > 0)
            continue;
        n = sprite(n, s->x - 16, s->y - 16 + TOP_BORDER, SPRITE_SIZE(4, 4),
                   TILE_ATTR_FULL(PAL3, TRUE, FALSE, (i & 1), FX_SPLASH + (s->age >> 2) * 16));
    }
    for (u16 i = 0; i < ball_count && n < max; i++)
    {
        Ball *b = &balls[i];
        if (b->delay > 0)
            continue;
        u16 f = b->age < 2 ? 0 : 1 + ((b->age - 2) >> 2);
        if (f > 6)
            f = 6;
        if (b->big)
            n = sprite(n, b->x - 16, b->y - 16 + TOP_BORDER, SPRITE_SIZE(4, 4),
                              TILE_ATTR_FULL(PAL3, TRUE, FALSE, (i & 1), FX_BIG + f * 16));
        else
            n = sprite(n, b->x - 8, b->y - 8 + TOP_BORDER, SPRITE_SIZE(2, 2),
                              TILE_ATTR_FULL(PAL3, TRUE, FALSE, (i & 1), FX_SMALL + f * 4));
    }
    Bit *end = bits + bit_count;
    Bit *b = bits + (bit_count ? modu(clock, bit_count) : 0);
    for (u16 j = bit_count; j && n < max; j--, b++)
    {
        if (b >= end)
            b = bits;
        s16 x = b->x >> 6, y = (b->y >> 6) + TOP_BORDER;
        u16 attr;
        switch (b->kind)
        {
        case EMBER:
            attr = TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, FX_DOT1 + ember_colour(b) - 7);
            break;
        case SPARK:
            attr = TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, FX_DOT1 + b->colour - 7);
            break;
        case SHARD:
            if (b->life - b->age < 16 && (clock & 2))
                continue;                         // blinking out
            attr = TILE_ATTR_FULL(b->colour >> 4, TRUE, FALSE, FALSE, FX_DOT2 + (b->colour & 15) - 1);
            break;
        case DROP:
            if (b->life - b->age < 16 && (clock & 2))
                continue;                         // drying out
            if (b->colour & DROP_LYING)           // a pool: 2 pixels
                attr = TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, FX_DOT2 + (b->colour & 15) - 1);
            else
                attr = TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, FX_DOT1 + (b->colour & 15) - 7);
            break;
        case SMOKEPUFF:
            if (b->colour)
                continue;
            attr = TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, FX_PUFF + (b->age * 2 > b->life ? 1 : 0));
            x -= 4;
            y -= 4;
            break;
        default:                                  // STAR
            attr = TILE_ATTR_FULL(PAL3, TRUE, FALSE, FALSE, FX_STAR + (b->age > 1 ? 1 : 0));
            x -= 3;
            y -= 3;
            break;
        }
        n = sprite(n, x, y, SPRITE_SIZE(1, 1), attr);
    }
    return n;
}
