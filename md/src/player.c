// The player, rebuilt from the C64 code via player.gd (update routine $8879 in level 1).
// Kept close to player.gd, function by function, so the two can be compared.
// Not ported yet (stubs, marked TODO): enemies (touch/attacks), doors and terminals,
// panels, lifts, sound, the sparkle effects' frames, v2 gliding.
#include "player.h"
#include "level.h"
#include "rng.h"
#include "sound.h"
#include "status.h"
#include "actors.h"

Player player;
bool unlimited_energy;


static const u8 WALK_POSES[] = {3, 4, 3, 2, 1, 0, 1, 2, 0x23, 0x24, 0x23, 0x22, 0x21, 0x20, 0x21, 0x22,
    0x1A, 0x1A, 0x1A, 0x1B, 0x1C, 0x1C, 0x1C, 0x1B, 0x33, 0x33, 0x33, 0x32, 0x31, 0x31, 0x31, 0x32,
    0x19, 0x19, 0x19, 0x18, 0x17, 0x17, 0x17, 0x18, 0x2E, 0x2E, 0x2E, 0x2F, 0x30, 0x30, 0x30, 0x2F};
static const u8 USE_POSES[] = {0x50, 0x51, 0x1D, 0x38, 0x13, 0x34, 0x50, 0x51, 0x1D, 0x38, 0x13, 0x34};
static const u8 USE_DELAYS[] = {5, 5, 5, 5, 5, 5, 8, 8, 3, 3, 5, 5};
static const u8 WALK_STEP[] = {4, 4, 2, 6, 4, 5, 2, 6, 4, 6, 8, 4, 8, 5, 6, 8,
    4, 4, 2, 6, 4, 5, 2, 6, 2, 4, 4, 2, 4, 3, 4, 3};
static const u8 WALK_DELAY[] = {4, 5};
static const u8 TURN_POSES[2][2] = {{0x13, 0x34}, {0x15, 0x36}};
static const u8 CROUCH_POSE[] = {0x0F, 0x27};
static const u8 STAND_POSES[2][2] = {{3, 0x23}, {1, 0x21}};

// fixed sequences ($8D69 kick, $8DF5 punch, $8F02 uppercut, $8FB6 low punch)
static const u8 KICK_P[] = {0x39, 0x39, 0x25, 0x25, 0x26, 0x26, 0x26, 0x26, 0x25, 0x25, 0x23, 0x21};
static const u8 KICK_D[] = {3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5};
static const u8 PUNCH_P[] = {5, 8, 6, 9, 6, 9, 7, 0x0A, 5, 8, 3, 1};
static const u8 PUNCH_D[] = {3, 3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5};
static const u8 UPPER_P[] = {0x10, 0x0B, 0x11, 0x0C, 0x11, 0x0C, 0x10, 0x0B, 3, 1};
static const u8 UPPER_D[] = {3, 3, 4, 4, 4, 4, 5, 5, 5, 5};
static const u8 LOW_P[] = {5, 8, 0x12, 0x0D, 0x0E, 0x0E, 0x1E, 0x1E, 0x1E, 0x1E, 0x0E, 0x0E, 3, 1};
static const u8 LOW_D[] = {3, 3, 5, 5, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4};

static const u8 FLIP_POSES[] = {0x3A, 0x3A, 0x28, 0x28, 0x29, 0x29, 0x2A, 0x2A, 0x2B, 0x2B, 0x2C, 0x2C,
    0x2D, 0x2D, 0x3B, 0x3B, 0x23, 0x21, 0x2B, 0x2B, 0x2C, 0x2C, 0x2D, 0x2D, 0x2D, 0x2D,
    0x3B, 0x3B, 0x23, 0x21};
static const u8 FLIP_DELAYS[] = {6, 6, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 10, 10, 5, 5,
    4, 4, 5, 5, 5, 5, 3, 3, 10, 10, 5, 5};
static const s8 FLIP_MOVE[][2] = {{0, 0}, {12, 0}, {24, -24}, {0, 24}, {12, 0}, {24, -24}, {6, 17}, {4, 7},
    {0, 0}, {10, -15}, {22, -25}, {6, 7}, {8, 17}, {0, 16}, {0, 0}};
static const u8 FLIP_PROBE[] = {1, 2, 3, 4, 5, 7, 8, 10, 0, 6, 7, 8, 9, 10, 0};

// collision probes ($7EBC top, $7ED1 bottom, $7EE6 left, $7EFB right; half pixels across)
static const s8 PROBE_TOP[] = {0, 9, -1, 26, 0, 0, 0, 21, 0, 0, 0, 4, 7, 7, 15, 15, -3, -10, 25, 25, 0};
static const s8 PROBE_BOTTOM[] = {41, 41, 17, 41, 41, 11, 15, 41, 41, 41, 41, 16, 16, 16, 22, 22, 16, 16, 33, 33, 17};
static const s8 PROBE_LEFT[] = {1, 1, 6, -2, 6, 1, 1, -7, 4, 4, 1, 2, 6, 6, 6, 6, 2, 2, 8, 8, 0};
static const s8 PROBE_RIGHT[] = {11, 11, 12, 11, 11, 12, 12, 12, 11, 11, 11, 10, 16, 20, 16, 20, 8, 8, 14, 17, 12};

#define FALL_STEP 12
static const u8 SHOT_UP[] = {3, 6, 9, 12};
static const u8 SHOT_DOWN[] = {3, 6, 9, 12};
static const u8 SHOT_ACROSS[] = {4, 8, 12, 14};
#define FEET 42

static u8 last_joy = 0xFF;
static u16 clock;               // $3A
static u16 last_update;         // $13B5
static u8 probe;                // $72 / $73
static Wall *last_wall;         // the wall entry the last move stopped at
static bool wall_hit;           // $A1
static bool dented;             // v2: this blow has marked a wall (display only)
static u8 crouch_taps;          // $13A8
static u8 fire_taps;            // $13A7
static u8 door_param;           // $9B
static u16 shot_time;           // $13B6
static bool flip_drop;
#define HISTORY 16
static s16 hist_x[HISTORY], hist_y[HISTORY];
static u16 hist_n;

static void update(u8 input);
static void stand(void);
static void direction(void);
static void steer(void);
static void cont(void);
static void fire(void);
static void walk_or_stand(void);
static void attack(u8 dir);
static void check_morph(void);
static void turn(void);
static void advance(void);
static void finish_step(void);
static void walk(void);
static void fall(void);
static void start(u8 act);
static void start_flip(u8 first_step);
static void run_action(void);
static void crouch(void);
static void sequence(void);
static void flip(void);
static void flip_down(void);
static void attack_step(void);
static void gun(void);
static void fire_shot(u8 direction, s16 dx, s16 dy);
static void shot_update(void);
static void harmful_wall(u8 side);
static bool touch_enemy(void);
static void hurt(u8 amount);
static void check_energy(void);
static void knocked_back(void);
static void facing_screen_update(void);
static void face_pose(void);
static void leave_screen(u8 dir);
static void use(void);
static void through_door(bool back);
static void show(u8 pose, u8 frames);
static Rect box(s16 px, s16 py);
static Rect probe_box(u8 p);
static bool move_to(s16 nx, s16 ny);
static s16 floor_below(s16 old_feet, s16 new_feet);
static bool on_floor(void);
static u8 floor_flags(void);
static void check_exits(void);
static Wall *probe_wall(u8 p, bool up);

static void add_score(s16 points)
{
    s32 s = (s32)player.score + points;
    player.score = s < 0 ? 0 : (s > 999999 ? 999999 : s);
}

static u16 rnd(void) { return rng_randi(); }

// TODO when ported: sound, enemies
static void show_effect(u8 kind, s16 ex, s16 ey);
static void charge(void);

void (*player_on_exit)(u8 entrance);
void (*player_on_effect)(u8 kind, s16 ex, s16 ey);
void (*player_on_struck)(Rect box);
void (*player_on_shot)(Rect box, bool up);
void (*player_on_wall)(s16 x, s16 y, bool butt);
void (*player_on_show)(void);

void player_add_score(s16 points) { add_score(points); }
void player_show_effect(u8 kind, s16 ex, s16 ey) { show_effect(kind, ex, ey); }
u8 player_current_probe(void) { return probe; }
Rect player_probe_box(u8 p) { return probe_box(p); }
Rect player_body_box(void) { return box(player.x, player.y); }

// $14CF: the floor lines the player stands on (current probe): their addresses
u16 player_floors_under(u16 *out, u16 max)
{
    Rect b = box(player.x, player.y);
    u16 n = 0;
    WallList *list = &walls[WALL_FLOOR];
    for (u16 i = 0; i < list->n && n < max; i++)
    {
        Wall *f = &list->e[i];
        if (b.x1 >= f->a && b.x0 < f->c && f->b == b.y1 + 1 && level_solid(f->flags))
            out[n++] = f->addr;
    }
    return n;
}

// $BB65 with probe 0: would the player hit a ceiling `dy` lines higher up?
bool player_ceiling_above(s16 dy)
{
    u8 saved = probe;
    probe = 0;
    Rect b = box(player.x, player.y - dy);
    probe = saved;
    WallList *list = &walls[WALL_CEILING];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *c = &list->e[i];
        if (b.x1 >= c->a && b.x0 < c->c && b.y1 >= c->b && b.y0 < c->b && level_solid(c->flags))
            return TRUE;
    }
    return FALSE;
}

// A struck object's sparkle: a short run of table A frames ($999A frames, $99AB attributes).
static const u8 EFFECT_ATTRS[] = {0, 0x14, 0x1C, 0x14, 0x14, 0x1C, 0xFF, 0x14, 0x14, 0xFF, 0x14, 0x1C, 0x1C,
    0xFF, 0x14, 0x14, 0x14, 0xFF};
u8 player_effect_frame;          // table A frame shown for the sparkle (0 = none)
u8 player_effect_colour;

static void show_effect(u8 kind, s16 ex, s16 ey)
{
    player.shot_effect = kind;
    player.shot_x = ex;
    player.shot_y = ey;
    shot_time = clock;
    if (player_on_effect)               // (display only: v2 draws a blast)
        player_on_effect(kind, ex, ey);
}

static void effect_update(void)
{
    Player *p = &player;
    u8 attr = EFFECT_ATTRS[p->shot_effect];
    if ((u16)(clock - shot_time) >= (attr & 7))
    {
        shot_time = clock;
        p->shot_effect++;
    }
    u8 frame = level->effect_frames[p->shot_effect];
    if (frame == 0)
    {
        p->shot_y = 0;
        p->shot_effect = 0;
        player_effect_frame = 0;
        return;
    }
    player_effect_frame = frame;
    player_effect_colour = EFFECT_ATTRS[p->shot_effect] >> 4;
}

void player_init(void)
{
    memset(&player, 0, sizeof(player));
    player.x = 416;
    player.y = 184;
    player.facing = RIGHT;
    player.standing = TRUE;
    player.delay = 5;
    player.energy[0] = player.energy[1] = 0xC0;
    player.ammo = 40;
    player.power = 40;
    player.visible = TRUE;
    player.cut = 42;
    player.joy = 0xFF;
    last_joy = 0xFF;
    clock = 0;
    last_update = 0;
    show(STAND_POSES[0][player.character], player.delay);
}

// One 50 Hz frame. `input` is a $DC00-style joystick byte.
void player_tick(u8 input)
{
    clock++;
    player.edges |= ~input & (input ^ last_joy) & 0x1F;    // latched press edges ($676C)
    last_joy = input;
    if ((clock & 15) == 0 && player.energy[player.character ^ 1] < 0x21)
        player.energy[player.character ^ 1]++;             // $6750
    update(input);
    shot_update();
    player.behind = level_behind((player.x - 256) >> 1, player.y);   // $BCE5
    check_exits();
}

static void update(u8 input)
{
    Player *p = &player;
    bool quick = !p->hold && p->standing && p->morph == 0 && !p->turning && !p->falling
                 && (input & 0x0F) != 0x0F;
    if (!quick && (u16)(clock - last_update) < p->delay)
        return;
    p->joy = input;
    if (p->riding && level->number == 4)
    {
        // level 4's $8882: the player rises from below the ground, 2 lines every 4 frames,
        // until above line $C6; then play starts
        p->hold = TRUE;
        if (p->y >= 0xC6)
        {
            p->y -= 2;
            show(p->pose, 4);
            return;
        }
        p->riding = FALSE;
        p->hold = FALSE;
        p->delay = 4;
    }
    if (p->riding)
    {
        // $8879 / $88FB: hidden, flickering between the two characters, until the first press
        if (p->morph == 0)
            p->morph = 6;
        p->hold = TRUE;
        if ((p->edges & 0x1F) == 0)
        {
            p->visible = FALSE;
            if (p->morph == 4)
                p->character ^= 1;
            show(STAND_POSES[0][p->character], p->delay);
            return;
        }
        p->riding = FALSE;
        p->visible = TRUE;
    }
    if (p->morph == 4 && p->action != ACT_USE)
        p->character ^= 1;                                  // $88B8
    if (p->action != ACT_NONE)
    {
        if (p->action != ACT_FLIP && p->action != ACT_HIT && p->action != ACT_ENTER
            && p->action != ACT_LEAVE && touch_enemy())
        {
            hurt(12);
            start(ACT_HIT);
        }
        run_action();
        return;
    }
    check_energy();
    if (touch_enemy())
    {
        hurt(12);
        start(ACT_HIT);
        run_action();
        return;
    }
    if (p->turning)
    {
        finish_step();
        return;
    }
    if (!on_floor() || p->falling)
    {
        fall();
        return;
    }
    if (p->hit_steps)
    {
        start(ACT_HIT);                                     // $8946
        run_action();
        return;
    }
    if ((p->facing_screen || p->in_doorway) && p->hit_steps == 0)
    {
        facing_screen_update();
        return;
    }
    if ((p->joy & 0x0F) != 0x0F)
    {
        fire_taps = 0;
        direction();
        return;
    }
    if ((p->joy & J_FIRE) == 0 && (p->edges & J_FIRE))
    {
        fire_taps++;
        if (fire_taps >= 3)
            p->facing_screen = 1;                           // $8975
    }
    p->edges &= ~J_FIRE;
    if ((p->phase & 1) == 0)
        stand();
    else if (p->backwards)
        walk();
    else
        advance();
}

// $8A57
static void stand(void)
{
    if (player.character == HAMMERFIST)
        player.phase &= ~2;
    else
        player.phase |= 2;
    player.standing = TRUE;
    player.hold = FALSE;
    player.backwards = FALSE;
    walk();
}

// $8AFE
static void direction(void)
{
    if ((player.joy & J_FIRE) == 0)
    {
        fire();
        return;
    }
    check_morph();
    steer();
}

static void steer(void)
{
    Player *p = &player;
    s16 toward = -1;
    if ((p->joy & J_LEFT) == 0)
        toward = LEFT;
    else if ((p->joy & J_RIGHT) == 0)
        toward = RIGHT;
    if (toward == -1)
    {
        // up / down only ($8B65)
        if ((p->joy & J_DOWN) == 0 && p->morph == 0)
        {
            p->phase = (p->phase + 1) & 6;
            start(ACT_CROUCH);
            crouch();
        }
        else if (p->phase & 1)
            cont();
        else
        {
            p->standing = TRUE;
            p->backwards = FALSE;
            walk();
        }
    }
    else if (toward == p->facing)
    {
        // $8B1E
        if (p->backwards && (p->phase & 1))
            walk();
        else
            advance();
    }
    else if (!p->backwards && (p->phase & 1))
        advance();                                          // $8B5C
    else if ((p->phase & 1) == 0 && !p->standing)
        turn();
    else
    {
        // $8B3F: step backwards
        p->standing = FALSE;
        p->backwards = TRUE;
        p->hold = TRUE;
        p->stepping_back = 2;
        if (p->character == METALISIS)
            p->phase &= ~2;
        walk();
    }
}

static void cont(void)
{
    if (player.backwards)
        walk();
    else
        advance();
}

// $8B95: fire held with a direction
static void fire(void)
{
    Player *p = &player;
    if (p->morph)
    {
        steer();
        return;
    }
    if (!p->standing)
    {
        // $8C58
        u8 bit = p->facing == LEFT ? J_LEFT : J_RIGHT;
        if (p->joy & bit)
        {
            steer();
            return;
        }
        p->edges &= ~(J_LEFT | J_RIGHT | J_DOWN);
        p->standing = TRUE;
        if (p->character == HAMMERFIST)
            start(ACT_PUNCH);
        else
            start_flip(2);
        if (p->phase & 1)
            walk_or_stand();
        else
            run_action();
        return;
    }
    if ((p->joy & (J_LEFT | J_FIRE)) == 0 && (p->edges & J_LEFT))
        attack(LEFT);
    else if ((p->joy & (J_RIGHT | J_FIRE)) == 0 && (p->edges & J_RIGHT))
        attack(RIGHT);
    else if ((p->joy & (J_UP | J_FIRE)) == 0 && (p->edges & J_UP))
    {
        p->edges &= ~(J_UP | J_FIRE);
        if (p->character == HAMMERFIST)
        {
            start(ACT_UPPERCUT);
            run_action();
        }
        else
        {
            start_flip(0);
            run_action();
        }
    }
    else if ((p->joy & (J_DOWN | J_FIRE)) == 0 && (p->edges & J_DOWN))
    {
        p->edges &= ~(J_DOWN | J_FIRE);
        if (p->character == HAMMERFIST)
        {
            start(ACT_LOW_PUNCH);
            run_action();
        }
        else
            turn();
    }
    else
    {
        p->standing = TRUE;
        finish_step();
    }
}

static void walk_or_stand(void)
{
    if ((player.phase & 1) == 0)
        stand();
    else if (player.backwards)
        walk();
    else
        advance();
}

static void attack(u8 dir)
{
    player.facing = dir;
    start(player.character == METALISIS ? ACT_KICK : ACT_PUNCH);
    player.edges &= ~(J_LEFT | J_RIGHT | J_DOWN);
    run_action();
}

// $8C2A
static void check_morph(void)
{
    Player *p = &player;
    if ((p->joy & J_UP) || !(p->edges & J_UP) || p->morph)
        return;
    if (p->energy[p->character ^ 1] >= 0x21)
    {
        p->morph = 6;
        p->hold = TRUE;
        sound_effect(SFX_MORPH);
    }
    p->edges &= ~J_UP;
}

// $8C90
static void turn(void)
{
    Player *p = &player;
    p->turning = TRUE;
    p->standing = TRUE;
    p->hold = TRUE;
    p->facing ^= 1;
    p->phase |= 2;
    show(TURN_POSES[(p->phase & 4) ? 1 : 0][p->character], 6);
}

// $898C
static void advance(void)
{
    player.standing = FALSE;
    player.hold = TRUE;
    player.phase = (player.phase + 1) & 7;
    finish_step();
}

// $899D
static void finish_step(void)
{
    player.turning = FALSE;
    player.backwards = FALSE;
    walk();
}

// $89A3
static void walk(void)
{
    Player *p = &player;
    u8 i = p->phase | (p->character << 3);
    if (!p->standing)
    {
        if (p->stepping_back)
            i |= 0x10;
        s16 dir = ((p->facing == RIGHT) != p->backwards) ? 1 : -1;
        probe = 0;
        if (move_to(p->x + dir * WALK_STEP[i], p->y) && last_wall && (last_wall->flags & 0x40)
            && p->action != ACT_HIT)
        {
            harmful_wall(dir > 0 ? 0 : 1);                  // $89E9 -> $B168
            return;
        }
    }
    if (p->backwards)
    {
        p->phase = (p->phase - 1) & 7;
        i = p->phase | (p->character << 3);
    }
    i &= 0x0F;
    u8 d = WALK_DELAY[i >> 3];
    if (p->action == ACT_HIT)
        i |= (p->hit_dir & 2) ? 0x10 : 0x20;
    if (p->stepping_back)
        p->stepping_back--;
    show(WALK_POSES[i], d);
}

// $AE3C / $AE6B
static void fall(void)
{
    Player *p = &player;
    probe = 0;
    if (!p->falling)
    {
        p->falling = TRUE;
        p->fall_start = p->y;
        p->hold = TRUE;
    }
    s16 floor_y = floor_below(p->y + FEET - 1, p->y + FEET - 1 + 13);
    if (floor_y >= 0)
    {
        p->y = floor_y - FEET;
        p->falling = FALSE;
        sound_effect(SFX_THUD);                                    // $AEEE
        p->hold = FALSE;
        start(ACT_CROUCH);
        s16 d = (p->y - p->fall_start) / 8 + 8;
        show(CROUCH_POSE[p->character], d > 32 ? 32 : d);
        return;
    }
    p->y = p->y + FALL_STEP > 255 ? 255 : p->y + FALL_STEP;
    p->phase &= ~1;
    show(WALK_POSES[p->phase | (p->character << 3)], 3);
}

static void start(u8 act)
{
    player.action = act;
    player.step = 0;
    player.hold = TRUE;
    wall_hit = FALSE;
    dented = FALSE;
}

static void start_flip(u8 first_step)
{
    start(ACT_FLIP);
    player.step = first_step;
    flip_drop = FALSE;
    hist_x[0] = player.x;
    hist_y[0] = player.y;
    hist_n = 1;
    state_lifts_flip_start();                    // $9A31
}

static void run_action(void)
{
    player.hold = TRUE;
    switch (player.action)
    {
    case ACT_CROUCH: crouch(); break;
    case ACT_FLIP: flip(); break;
    case ACT_HIT: knocked_back(); break;
    case ACT_USE: use(); break;
    case ACT_ENTER:
    case ACT_LEAVE: through_door(player.action == ACT_LEAVE); break;
    default: sequence(); break;
    }
}

// $8D00
static void crouch(void)
{
    Player *p = &player;
    if ((p->joy & J_DOWN) == 0)
    {
        p->standing = TRUE;
        probe = 1;
        // fire tapped twice while crouching changes weapon ($8D27, $98E1)
        if ((p->joy & J_FIRE) == 0 && (p->edges & J_FIRE))
        {
            p->edges &= ~J_FIRE;
            crouch_taps++;
            if (crouch_taps >= 2)
            {
                crouch_taps = 0;
                p->weapon = p->weapon >= 2 ? 1 : p->weapon + 1;
            }
        }
        show(CROUCH_POSE[p->character], 4);
    }
    else
    {
        p->action = ACT_NONE;
        p->step = 0;
        probe = 0;
        crouch_taps = 0;
        show(STAND_POSES[(p->phase & 4) ? 1 : 0][p->character], 4);
    }
}

static void sequence(void)
{
    Player *p = &player;
    const u8 *poses, *delays;
    u8 n;
    switch (p->action)
    {
    case ACT_KICK: poses = KICK_P; delays = KICK_D; n = sizeof(KICK_P); break;
    case ACT_PUNCH: poses = PUNCH_P; delays = PUNCH_D; n = sizeof(PUNCH_P); break;
    case ACT_UPPERCUT: poses = UPPER_P; delays = UPPER_D; n = sizeof(UPPER_P); break;
    default: poses = LOW_P; delays = LOW_D; n = sizeof(LOW_P); break;
    }
    attack_step();
    u8 i = p->step + ((p->phase & 4) ? 1 : 0);
    show(poses[i], delays[i]);
    p->step += 2;
    if (p->step >= n)
    {
        p->action = ACT_NONE;
        return;
    }
    gun();
}

static void flip(void)
{
    Player *p = &player;
    if (flip_drop)
    {
        flip_down();
        return;
    }
    if (p->step == 10 && (p->joy & J_UP) == 0)
    {
        p->edges &= ~J_UP;
        p->step = 18;
    }
    const s8 *move = FLIP_MOVE[p->step / 2];
    s16 dir = p->facing == RIGHT ? 1 : -1;
    probe = FLIP_PROBE[p->step / 2];
    s16 tx = p->x + dir * move[0];
    s16 ty = p->y + move[1];
    bool blocked = FALSE;
    bool landed = FALSE;
    if (p->step == 22 && move[1] > 0)
    {
        // $9D44: look for a floor at the target first
        s16 ox = p->x;
        p->x = tx;
        s16 floor_y = floor_below(p->y + PROBE_BOTTOM[probe], ty + PROBE_BOTTOM[probe]);
        if (floor_y >= 0)
        {
            p->y = floor_y - PROBE_BOTTOM[probe] - 1;
            landed = TRUE;
        }
        else
            p->x = ox;
    }
    if (!landed)
        blocked = move_to(tx, ty);
    if (p->step == 6 && floor_below(p->y + PROBE_BOTTOM[probe], p->y + PROBE_BOTTOM[probe] + 1) < 0)
    {
        // $9BDC / $9DD0: the first hop comes down over a drop
        if (floor_below(p->y + PROBE_BOTTOM[probe], 255) < 0)
        {
            p->action = ACT_NONE;
            return;
        }
        flip_drop = TRUE;
        flip_down();
        return;
    }
    u8 i = p->step + ((p->phase & 4) ? 1 : 0);
    show(FLIP_POSES[i], FLIP_DELAYS[i]);
    // the handsprings' feet hurt what they land on ($A5C2)
    if ((p->step == 2 || p->step == 4) && blocked && last_wall)
        state_hit_entry(last_wall->addr, 0x46);                   // $804B
    if ((p->step == 2 || p->step == 4) && actors_player_attack(probe_box(probe), 6))
        blocked = TRUE;
    if (blocked && (p->step == 2 || p->step == 4 || p->step == 8 || p->step == 10
                    || p->step == 18 || p->step == 20))
    {
        // bounce back to where this handspring started ($9E25)
        u16 k = hist_n >= 2 ? hist_n - 2 : 0;
        p->x = hist_x[k];
        p->y = hist_y[k];
        p->action = ACT_NONE;
        return;
    }
    if (hist_n < HISTORY)
    {
        hist_x[hist_n] = p->x;
        hist_y[hist_n] = p->y;
        hist_n++;
    }
    if (landed)
        p->step += 2;
    p->step += 2;
    if (p->step == 18 || p->step == 30)
        p->action = ACT_NONE;
}

static void flip_down(void)
{
    Player *p = &player;
    s16 floor_y = floor_below(p->y + PROBE_BOTTOM[probe], p->y + PROBE_BOTTOM[probe] + FALL_STEP);
    if (floor_y < 0)
    {
        p->y = p->y + FALL_STEP > 255 ? 255 : p->y + FALL_STEP;
        show(FLIP_POSES[6 + ((p->phase & 4) ? 1 : 0)], 2);
        return;
    }
    flip_drop = FALSE;
    p->y = floor_y - PROBE_BOTTOM[probe] - 1;
    show(0x52, 5);
    sound_effect(SFX_THUD);
    show_effect(0x0A, p->x + (p->facing == RIGHT ? 10 : -10), p->y + PROBE_BOTTOM[probe] - 8);
    if (hist_n < HISTORY)
    {
        hist_x[hist_n] = p->x;
        hist_y[hist_n] = p->y;
        hist_n++;
    }
    p->step += 2;
}

// Attack boxes on these steps (probe, damage), and wall probes before them.
typedef struct { u8 step_a, probe_a, step_b, probe_b, damage; u8 w_first, w_last, w_p1, w_p2; bool up; } AttackDef;
static const AttackDef *attack_def(u8 action)
{
    static const AttackDef KICK = {4, 0x0F, 6, 0x0F, 4, 4, 5, 0x0E, 0x0F, FALSE};
    static const AttackDef PUNCH = {2, 0x0D, 4, 0x0D, 4, 2, 7, 0x0C, 0x0D, FALSE};
    static const AttackDef UPPER = {2, 0x11, 0xFF, 0, 4, 2, 7, 0x10, 0x11, TRUE};
    static const AttackDef LOW = {6, 0x13, 0xFF, 0, 4, 6, 9, 0x12, 0x13, FALSE};
    switch (action)
    {
    case ACT_KICK: return &KICK;
    case ACT_PUNCH: return &PUNCH;
    case ACT_UPPERCUT: return &UPPER;
    case ACT_LOW_PUNCH: return &LOW;
    }
    return NULL;
}

// v2 (player.gd _dent_near_wall): a blow ending within 12 pixels of the wall it faces
// looks as if it lands, so the wall is marked (the C64 counts it a miss). Display only.
static void dent_near_wall(Rect b)
{
    Player *p = &player;
    WallList *list = &walls[p->facing == RIGHT ? WALL_RIGHT : WALL_LEFT];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *w = &list->e[i];
        if (!level_solid(w->flags) || b.y1 < w->b || b.y0 >= w->c)
            continue;
        s16 wx = w->a * 2 + 256;
        s16 gap = p->facing == RIGHT ? wx - b.x1 : b.x0 - wx;
        if (gap >= -1 && gap <= 12)
        {
            dented = TRUE;
            s16 cy = (b.y0 + b.y1) / 2;
            player_on_wall(wx, cy < w->b ? w->b : (cy > w->c ? w->c : cy), FALSE);
            return;
        }
    }
}

static void attack_step(void)
{
    Player *p = &player;
    const AttackDef *a = attack_def(p->action);
    if (!a)
        return;
    if (!wall_hit && p->step >= a->w_first && p->step <= a->w_last)
    {
        u8 probes[2] = {a->w_p1, a->w_p2};
        for (u16 k = 0; k < 2; k++)
        {
            Wall *w = probe_wall(probes[k], a->up);
            if (w)
            {
                wall_hit = TRUE;
                if (w->flags & 0x40)
                    harmful_wall(a->up ? p->facing ^ 1 : 0);
                else
                {
                    sound_effect(SFX_THUD);                        // $8D96
                    state_hit_entry(w->addr, 0x44);               // $803F / $8043
                }
                dented = TRUE;                              // (v2: player.gd wall_struck)
                if (player_on_wall)
                {
                    Rect b = probe_box(probes[k]);
                    s16 cy = (b.y0 + b.y1) / 2;
                    if (a->up)                              // a ceiling: x0, y, x1
                        player_on_wall((b.x0 + b.x1) / 2, w->b, FALSE);
                    else                                    // a wall: x, y0, y1
                        player_on_wall(w->a * 2 + 256, cy < w->b ? w->b : (cy > w->c ? w->c : cy), FALSE);
                }
                break;
            }
        }
    }
    u8 pr;
    if (p->step == a->step_a)
        pr = a->probe_a;
    else if (p->step == a->step_b)
        pr = a->probe_b;
    else
        return;
    if (player_on_struck)                       // (display only: player.gd's struck signal)
        player_on_struck(probe_box(pr));
    if (!wall_hit && !dented && player_on_wall)  // v2: a blow just short of a wall marks it
        dent_near_wall(probe_box(pr));
    if (wall_hit)
        return;
    u8 damage = a->damage;
    if (p->action == ACT_PUNCH && p->weapon == 2 && p->power)
        damage = 12;                                        // $A59B
    if (actors_player_attack(probe_box(pr), damage))       // $A5EB
        wall_hit = TRUE;
}

static void gun(void)
{
    Player *p = &player;
    u8 toward = p->facing == LEFT ? J_LEFT : J_RIGHT;
    switch (p->action)
    {
    case ACT_PUNCH:
        if (p->step == 4 && (p->joy & toward) == 0 && (p->joy & J_FIRE) == 0 && p->weapon == 1)
            fire_shot(p->facing, 0x0C, -2);                 // $8EB5
        else if (p->step == 8 && p->weapon == 2 && p->power && p->hit_steps == 0
                 && (p->joy & toward) == 0 && (p->joy & J_FIRE) == 0)
        {
            if (!unlimited_energy)
                p->power--;                                 // $8E72
            wall_hit = FALSE;
            p->step = p->power >= 8 ? 4 : 2;
        }
        break;
    case ACT_UPPERCUT:
        if (p->step == 4 && p->weapon == 1)
            fire_shot(p->facing | 4, -1, -12);              // $8F7A
        break;
    case ACT_LOW_PUNCH:
        if (p->step == 8 && p->weapon == 1)
            fire_shot(p->facing | 2, 0x0B, 0x0A);           // $9026
        break;
    }
}

// $1553
static void fire_shot(u8 dir, s16 dx, s16 dy)
{
    Player *p = &player;
    if (wall_hit || p->ammo == 0 || p->shot_y != 0)
        return;
    if (!unlimited_energy)
        p->ammo--;
    sound_effect(SFX_SHOT);
    p->shot_dir = dir;
    p->shot_x = p->x + ((dir & 1) ? dx : -dx);
    p->shot_y = (p->y + dy) & 0xFF;
    shot_time = clock;
    p->shot_effect = 0;
}

static Rect shot_box(s16 sx, s16 sy)
{
    Player *p = &player;
    s16 sx0 = p->x, sy0 = p->y;
    u8 sf = p->facing;
    p->x = sx;
    p->y = sy;
    p->facing = (p->shot_dir & 1) ? RIGHT : LEFT;
    Rect b = probe_box(0x0B);
    p->x = sx0;
    p->y = sy0;
    p->facing = sf;
    return b;
}

static Wall *shot_wall(s16 sx, s16 sy)
{
    Rect b = shot_box(sx, sy);
    s16 l = (b.x0 - 256) >> 1;
    s16 r = (b.x1 - 256) >> 1;
    WallList *list = &walls[sx > player.shot_x ? WALL_RIGHT : WALL_LEFT];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *w = &list->e[i];
        if (l < w->a && w->a <= r && b.y1 >= w->b && b.y0 < w->c && level_solid(w->flags))
            return w;
    }
    return NULL;
}

static Wall *shot_line(s16 sx, s16 old_y, s16 new_y)
{
    Rect b = shot_box(sx, new_y);
    s16 l = (b.x0 - 256) >> 1;
    s16 r = (b.x1 - 256) >> 1;
    if (new_y > old_y)
    {
        s16 old_bottom = old_y + PROBE_BOTTOM[0x0B];
        WallList *list = &walls[WALL_FLOOR];
        for (u16 i = 0; i < list->n; i++)
        {
            Wall *f = &list->e[i];
            if (r >= f->a && l < f->c && old_bottom < f->b && b.y1 >= f->b && level_solid(f->flags))
                return f;
        }
    }
    else
    {
        WallList *list = &walls[WALL_CEILING];
        for (u16 i = 0; i < list->n; i++)
        {
            Wall *c = &list->e[i];
            if (r >= c->a && l < c->c && b.y1 >= c->b && b.y0 < c->b && level_solid(c->flags))
                return c;
        }
    }
    return NULL;
}

// $B98C
static void shot_spark(s16 sx, s16 sy)
{
    Player *p = &player;
    sound_effect(SFX_SHOT_HIT);
    if (p->shot_dir >= 4)
    {
        p->shot_dir = (p->shot_dir & 1) | 2;
        p->shot_x = sx;
        p->shot_y = sy;
        return;
    }
    p->shot_y = 0;
}

// $B8C2 / $9923
static void shot_update(void)
{
    Player *p = &player;
    if (p->shot_y == 0)
        return;
    if (p->shot_effect)
    {
        effect_update();
        return;
    }
    u16 elapsed = clock - shot_time;
    if (elapsed < 2)
        return;
    shot_time = clock;
    u16 k = elapsed > 3 ? 3 : elapsed;
    if (p->shot_x < 256 || p->shot_x >= 600 || p->shot_y >= 0xFA || p->shot_y < 0x44)
    {
        p->shot_y = 0;
        return;
    }
    s16 nx = p->shot_x, ny = p->shot_y;
    if (p->shot_dir >= 4)
        ny -= SHOT_UP[k];
    else
    {
        if (p->shot_dir & 2)
            ny += SHOT_DOWN[k];
        nx += (p->shot_dir & 1) ? SHOT_ACROSS[k] : -SHOT_ACROSS[k];
    }
    Wall *hit = NULL;
    if (ny != p->shot_y)
    {
        Wall *line = shot_line(nx, p->shot_y, ny);
        if (line)
        {
            if (ny > p->shot_y)
                p->shot_dir &= 1;
            else
                hit = line;
        }
    }
    if (!hit && nx != p->shot_x)
        hit = shot_wall(nx, ny);
    if (player_on_shot)                         // (display only: player.gd's struck signal)
        player_on_shot(shot_box(nx, ny), p->shot_dir >= 4);
    if (hit)
    {
        if (state_hit_entry(hit->addr, 0x84))
            return;
        shot_spark(nx, ny);
        return;
    }
    if (actors_player_attack(shot_box(nx, ny), 4))
    {
        p->shot_dir &= 1;
        shot_spark(nx, ny);
        return;
    }
    p->shot_x = nx;
    p->shot_y = ny;
}

static Wall *probe_wall(u8 pr, bool up)
{
    Player *p = &player;
    u8 saved = probe;
    probe = pr;
    Rect b = box(p->x, p->y);
    probe = saved;
    if (up)
    {
        WallList *list = &walls[WALL_CEILING];
        for (u16 i = 0; i < list->n; i++)
        {
            Wall *c = &list->e[i];
            if (b.x1 >= c->a && b.x0 < c->c && b.y1 >= c->b && b.y0 < c->b && level_solid(c->flags))
                return c;
        }
        return NULL;
    }
    WallList *list = &walls[p->facing == RIGHT ? WALL_RIGHT : WALL_LEFT];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *w = &list->e[i];
        if (b.x0 < w->a && w->a <= b.x1 && b.y1 >= w->b && b.y0 < w->c && level_solid(w->flags))
            return w;
    }
    return NULL;
}

// $B168
static void harmful_wall(u8 side)
{
    Player *p = &player;
    sound_effect(SFX_KNOCKED);
    p->hit_dir = (rnd() & 2) | (side & 1);
    p->hit_steps = 2;
    add_score(-10);
    hurt(8);
    start(ACT_HIT);
}

// $A564 (TODO: enemies)
// $A564: is the player's body touching an enemy?
static bool touch_enemy(void)
{
    if (actors_player_contact(probe_box(probe)))
    {
        player.hit_dir = (rnd() & 2) | (actors_last_hit_from_left ? 1 : 0);
        player.hit_steps = 2;
        sound_effect(SFX_KNOCKED);
        add_score(-10);                 // $17B0
        return TRUE;
    }
    return FALSE;
}

// hit by an enemy's attack ($A485, $B1B6)
void player_knocked(u8 direction, u8 damage)
{
    sound_effect(SFX_KNOCKED);
    player.hit_dir = direction;
    player.hit_steps = 2;
    hurt(damage);
    add_score(-10);
}

// a pickup collected
void player_collect(u8 item, s16 points)
{
    Player *p = &player;
    add_score(points);
    sound_effect(item == 0 ? SFX_DRAIN : SFX_COLLECT);
    u8 *me = &p->energy[p->character], *other = &p->energy[p->character ^ 1];
    switch (item)
    {
    case 0: hurt(0x14); break;
    case 1: *me = *me + 6 < 0xE0 ? *me + 6 : 0xE0; break;
    case 2: *other = *other + 6 < 0xE0 ? *other + 6 : 0xE0; break;
    case 3:
        *me = *me + 6 < 0xE0 ? *me + 6 : 0xE0;
        *other = *other + 6 < 0xE0 ? *other + 6 : 0xE0;
        break;
    case 4: *me = *me + 18 < 0xE0 ? *me + 18 : 0xE0; break;
    case 5: p->ammo = p->ammo + 6 < 99 ? p->ammo + 6 : 99; break;
    case 6: p->power = p->power + 10 < 99 ? p->power + 10 : 99; break;
    }
}

// level 3's jets ($B170, $7AC9): burnt, thrown away from the jet
void player_scorched(u8 direction, u8 damage)
{
    sound_effect(SFX_KNOCKED);
    player.hit_dir = direction;
    player.hit_steps = 2;
    hurt(damage);
}

// level 3's $88A8: Metalisis is made to change into Hammerfist (if he has the energy)
void player_force_morph(void)
{
    Player *p = &player;
    if (p->morph)
        return;
    if (p->energy[p->character ^ 1] >= 0x21)
    {
        p->morph = 6;
        p->hold = TRUE;
        sound_effect(SFX_MORPH);
    }
    p->edges &= ~J_UP;
}

// $9724
static void hurt(u8 amount)
{
    if (unlimited_energy)
        return;
    u8 *e = &player.energy[player.character];
    *e = *e > amount ? *e - amount : 0;
}

// $8A79: out of energy: swap to the other character if they can carry on (else the
// death: main.c)
static void check_energy(void)
{
    Player *p = &player;
    if (p->morph || p->energy[p->character])
        return;
    if (p->energy[p->character ^ 1] < 0x20)
    {
        p->spent = TRUE;
        return;
    }
    p->morph = 6;
    p->hold = TRUE;
    sound_effect(SFX_MORPH);
}

// $945F
static void knocked_back(void)
{
    Player *p = &player;
    probe = 0;
    p->standing = FALSE;
    p->turning = FALSE;
    check_energy();
    if (!on_floor())
    {
        p->action = ACT_NONE;
        fall();
        return;
    }
    if ((p->phase & 1) == 0 && p->hit_steps == 0)
    {
        p->backwards = FALSE;
        p->action = ACT_NONE;
        p->standing = TRUE;
        return;
    }
    if (p->hit_steps < 2 && (p->joy & (J_UP | J_FIRE)) != (J_UP | J_FIRE))
        p->hit_steps = 0;
    p->backwards = ((p->hit_dir ^ p->facing) & 1) == 1;
    u8 ph = p->phase & 3;
    bool count;
    if (!p->backwards)
    {
        if (ph == 0)
            p->phase ^= 2;
        count = ph == 0 || ph == 2;
    }
    else
    {
        if (ph == 2)
            p->phase ^= 2;
        count = ph == 0 || ph == 2;
    }
    if (count && p->hit_steps)
        p->hit_steps--;
    if (p->backwards)
        walk();
    else
        advance();
}

// $855C: facing the screen
static void facing_screen_update(void)
{
    Player *p = &player;
    p->hold = TRUE;
    p->standing = TRUE;
    p->phase &= ~4;
    fire_taps = 0;
    if (p->phase & 1)
    {
        finish_step();
        return;
    }
    if (p->facing_screen == 1)
    {
        p->facing_screen = 2;
        face_pose();
        return;
    }
    if (p->joy & J_FIRE)
    {
        check_morph();
        if ((p->joy & J_LEFT) == 0)
        {
            leave_screen(LEFT);
            steer();
        }
        else if ((p->joy & J_RIGHT) == 0)
        {
            leave_screen(RIGHT);
            steer();
        }
        else
            face_pose();
        return;
    }
    if (p->morph)
    {
        face_pose();
        return;
    }
    u8 sides = (~p->joy) & p->edges & (J_LEFT | J_RIGHT);
    if (sides)
    {
        leave_screen((sides & J_LEFT) ? LEFT : RIGHT);
        fire();
        return;
    }
    if ((p->joy & J_UP) == 0 && (p->edges & J_UP))
    {
        p->edges &= ~J_UP;
        start(p->in_doorway ? ACT_LEAVE : ACT_ENTER);
        through_door(p->action == ACT_LEAVE);
        return;
    }
    if (p->in_doorway == 0 && (p->joy & J_DOWN) == 0 && (p->edges & J_DOWN))
    {
        p->edges &= ~J_DOWN;
        start(ACT_USE);
        use();
        return;
    }
    face_pose();
}

static void face_pose(void)
{
    player.hold = FALSE;
    show(TURN_POSES[player.facing_screen ? 0 : 1][player.character], 5);
}

// $A175
static void leave_screen(u8 dir)
{
    Player *p = &player;
    p->facing = dir;
    const Zone *z = level_zone_at(p->x, p->y, TRUE, FALSE);
    if (z && (z->param & 0x80) == 0)
        state_close_door(z->param & 0x3F);
    p->facing_screen = 0;
    p->in_doorway = 0;
}

// $906A
static void use(void)
{
    Player *p = &player;
    p->hold = TRUE;
    u8 i = p->step + p->character;
    show(USE_POSES[i], USE_DELAYS[i]);
    if (p->step == 0)
    {
        const Zone *z = level_zone_at(p->x, p->y, TRUE, FALSE);
        bool door = FALSE;
        if (z && (z->param & 0x80) == 0)
        {
            u8 prm = z->param;
            if (prm < 0x40)
            {
                sound_effect(SFX_THUD);
                door = state_terminal_door(prm);
            }
            if (prm >= 0x40)
            {
                status_message(MSG_SECURITY_ACTIVE, 9);
                add_score(-10);
                p->hit_dir = p->facing;
                p->hit_steps = 2;
                p->action = ACT_NONE;
                p->facing_screen = 0;
                return;
            }
        }
        if (!door && state_use_panel(p->x, p->y))
        {
            add_score(150);
            show_effect(7, p->x, p->y - 4);
            p->step = 6;
            return;
        }
        // v2 (player.gd wall_butted): her head meets plain wall: it cracks (display only)
        if (!z && !p->charging && player_on_wall)
            player_on_wall(p->x + 12, p->y - 4, TRUE);
    }
    if (p->step == 2 && p->charging)
    {
        if ((p->joy & (J_UP | J_LEFT | J_RIGHT)) != (J_UP | J_LEFT | J_RIGHT))
        {
            p->edges &= ~J_UP;
            p->charging = FALSE;
        }
        else
        {
            charge();
            return;                           // holds on this step while charging
        }
    }
    p->step += 2;
    if (p->step == 6 || p->step >= 12)
        p->action = ACT_NONE;
}

// $91C3 / $91BF (TODO: doors)
static const u8 DOOR_POSES[] = {
    0x14, 0x35, 0x40, 0x44, 0x14, 0x35, 0x13, 0x34, 0x41, 0x45, 0x48, 0x49, 0x48, 0x49, 0x4A,
    0x4B, 0x43, 0x47, 0x15, 0x36, 0x14, 0x35, 0x4C, 0x4D, 0x4C, 0x4D, 0x4E, 0x4F, 0x16, 0x37,
    0x15, 0x36, 0x16, 0x37, 0x42, 0x46, 0x16, 0x37, 0x15, 0x36, 0x43, 0x47, 0x4A, 0x4B, 0x4A,
    0x4B, 0x48, 0x49, 0x41, 0x45, 0x13, 0x34, 0x16, 0x37, 0x4E, 0x4F, 0x4E, 0x4F, 0x4C, 0x4D,
    0x14, 0x35, 0x13, 0x34};
static const u8 DOOR_DELAYS[] = {
    0x08, 0x08, 0x0F, 0x0F, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08,
    0x08, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08,
    0x05, 0x05, 0x08, 0x08, 0x0F, 0x0F, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08,
    0x08, 0x08, 0x08, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08,
    0x08, 0x08, 0x05, 0x05};

static void through_door(bool back)
{
    Player *p = &player;
    p->hold = TRUE;
    u8 off = back ? 0x20 : 0;
    if (p->step == 0)
    {
        const Zone *z = level_zone_at(p->x, p->y, TRUE, FALSE);
        if (!z)
        {
            if (floor_flags() & 0x80)
            {
                p->action = ACT_NONE;
                return;
            }
        }
        else
        {
            door_param = z->param;
            if ((door_param & 0x80) || state_door_open(door_param & 0x3F))
                p->step = (screen >= 3 && screen < 7) ? 0x14 : 8;
        }
    }
    u8 i = p->step + off + p->character;
    show(DOOR_POSES[i], DOOR_DELAYS[i]);
    p->step += 2;
    if (p->step == 8 || p->step == 0x14 || p->step == 0x20)
    {
        p->action = ACT_NONE;
        return;
    }
    if (p->step == 0x0E || p->step == 0x1A)
    {
        p->visible = FALSE;
        if ((door_param & 0x80) == 0 && (state_door_state(door_param & 0x3F) & 0xDF))
        {
            state_close_door(door_param & 0x3F);
            p->step -= 2;
            return;
        }
        const Zone *z = level_zone_at(p->x, p->y, FALSE, TRUE);
        if (z)
        {
            u8 t = p->facing_screen;
            p->facing_screen = p->in_doorway;
            p->in_doorway = t;
            player_on_exit(z->type & 0x3F);
        }
    }
    else if (p->step == 0x10 || p->step == 0x1C)
    {
        p->visible = FALSE;
        const Zone *z = level_zone_at(p->x, p->y, TRUE, FALSE);
        if (z && (z->param & 0x80) == 0)
        {
            u8 d = z->param & 0x3F;
            if (!state_door_open(d))
            {
                state_open_door(d);
                state_door_timer(d);
                p->step -= 2;
            }
        }
    }
    else if (p->step == 0x12 || p->step == 0x1E)
        p->visible = TRUE;
}

// $9135: the energy machine
static void charge(void)
{
    Player *p = &player;
    if (p->morph < 1)
    {
        p->morph = 4;
        sound_effect(SFX_CHARGE);
    }
    add_score(-2);
    u8 other = p->character ^ 1;
    if (p->energy[other] < 0x21)
        p->energy[other] += 2;
    u16 e = p->energy[p->character] + 2;
    if (e >= 0xE1)
    {
        sound_effect(SFX_EXPLODE);
        show_effect(1, p->x, p->y + 8);
        p->character ^= 1;
        p->energy[other ^ 1] = 0;
        p->charging = FALSE;
        return;
    }
    p->energy[p->character] = e;
}

static u8 floor_flags(void)
{
    Player *p = &player;
    Rect b = box(p->x, p->y);
    s16 feet = p->y + PROBE_BOTTOM[0] + 1;
    WallList *list = &walls[WALL_FLOOR];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *f = &list->e[i];
        if (b.x1 >= f->a && b.x0 < f->c && f->b == feet)
            return f->flags;
    }
    return 0;
}

// The collision probe at the player's position, in full x coordinates.
static Rect probe_box(u8 pr)
{
    u8 saved = probe;
    probe = pr;
    Rect b = box(player.x, player.y);
    probe = saved;
    Rect r = {b.x0 * 2 + 256, b.y0, b.x1 * 2 + 256, b.y1};
    return r;
}

// $8A57: both spent: the player stands still in the first walk pose to die
void player_stand_to_die(void)
{
    Player *p = &player;
    p->action = ACT_NONE;
    p->morph = 0;
    p->phase = 0;
    p->standing = TRUE;
    p->falling = FALSE;
    p->shot_y = 0;                      // (Godot hides the shot)
    show(WALK_POSES[p->character << 3], 0);
}

// $8D40: pose number of the player table and the delay before the next update
static void show(u8 pose, u8 frames)
{
    Player *p = &player;
    last_update = clock;
    p->delay = frames;
    u8 flash = p->morph;
    if (p->morph)
        p->morph--;
    p->outline_colour = flash >= 3 ? 7 : 0;
    p->flash_fill = flash == 4 || flash == 5;
    p->facing_left = p->facing == LEFT;
    p->pose = pose;
    if (player_on_show)                 // (display only: v2's glide and in-betweens)
        player_on_show();
}

// --- collision against the screen's wall lists ($BA76, $BB61, $14CF) ---

static Rect box(s16 px, s16 py)
{
    s16 hx = (px - 256) >> 1;
    s16 left = PROBE_LEFT[probe];
    s16 right = PROBE_RIGHT[probe];
    if (player.facing == LEFT)
    {
        s16 l = left;
        left = 12 - right;
        right = 12 - l;
    }
    Rect r = {hx + left, py + PROBE_TOP[probe], hx + right, py + PROBE_BOTTOM[probe]};
    return r;
}

// Moves towards (nx, ny), stopping at walls, floors and ceilings. TRUE if a wall stopped it.
static bool move_to(s16 nx, s16 ny)
{
    Player *p = &player;
    bool blocked = FALSE;
    last_wall = NULL;
    Rect b = box(nx, ny);                                   // $BA40
    s16 lo = b.x0, hi = b.x1;
    if (nx > p->x)
    {
        WallList *list = &walls[WALL_RIGHT];
        for (u16 i = 0; i < list->n; i++)
        {
            Wall *w = &list->e[i];
            if (lo < w->a && w->a <= hi && b.y1 >= w->b && b.y0 < w->c && level_solid(w->flags))
            {
                nx = (w->a - (hi - ((nx - 256) >> 1)) - 1) * 2 + 256;
                blocked = TRUE;
                last_wall = w;
                break;
            }
        }
    }
    else if (nx < p->x)
    {
        WallList *list = &walls[WALL_LEFT];
        for (u16 i = 0; i < list->n; i++)
        {
            Wall *w = &list->e[i];
            if (lo < w->a && w->a <= hi && b.y1 >= w->b && b.y0 < w->c && level_solid(w->flags))
            {
                nx = (w->a - (lo - ((nx - 256) >> 1))) * 2 + 256;
                blocked = TRUE;
                last_wall = w;
                break;
            }
        }
    }
    p->x = nx;
    if (ny > p->y)
    {
        s16 floor_y = floor_below(p->y + PROBE_BOTTOM[probe], ny + PROBE_BOTTOM[probe]);
        if (floor_y >= 0)
            ny = floor_y - PROBE_BOTTOM[probe] - 1;
    }
    else if (ny < p->y || p->action == ACT_FLIP)
    {
        // $BB61
        b = box(p->x, ny);
        WallList *list = &walls[WALL_CEILING];
        for (u16 i = 0; i < list->n; i++)
        {
            Wall *c = &list->e[i];
            if (b.x1 >= c->a && b.x0 < c->c && b.y1 >= c->b && b.y0 < c->b && level_solid(c->flags))
            {
                ny = c->b - PROBE_TOP[probe];
                break;
            }
        }
    }
    p->y = ny;
    return blocked;
}

// The highest floor line with old_feet < line <= new_feet under the probe, or -1.
static s16 floor_below(s16 old_feet, s16 new_feet)
{
    Rect b = box(player.x, player.y);
    s16 best = -1;
    WallList *list = &walls[WALL_FLOOR];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *f = &list->e[i];
        if (b.x1 >= f->a && b.x0 < f->c && old_feet < f->b && f->b <= new_feet
            && level_solid(f->flags) && (best < 0 || f->b < best))
            best = f->b;
    }
    return best;
}

static bool on_floor(void)
{
    u8 saved = probe;
    probe = 0;
    Rect b = box(player.x, player.y);
    s16 feet = player.y + PROBE_BOTTOM[0] + 1;
    bool found = FALSE;
    WallList *list = &walls[WALL_FLOOR];
    for (u16 i = 0; i < list->n; i++)
    {
        Wall *f = &list->e[i];
        if (b.x1 >= f->a && b.x0 < f->c && f->b == feet && level_solid(f->flags))
        {
            found = TRUE;
            break;
        }
    }
    probe = saved;
    return found;
}

// Exit zones: type < $80 is the entrance to go to ($AF7E); only near the edges ($AF36).
static void check_exits(void)
{
    Player *p = &player;
    if (p->action == ACT_ENTER || p->action == ACT_LEAVE)
        return;
    if (p->x >= 264 && p->x < 594 && p->y >= 44 && p->y < 212)
        return;
    s16 hx = (p->x - 256) >> 1;
    for (u16 i = level->zone_first[screen]; i < level->zone_first[screen + 1]; i++)
    {
        const Zone *z = &level->zones[i];
        if (z->type < 0x80 && hx >= z->x0 && hx < z->x1 && p->y >= z->y0 && p->y < z->y1)
        {
            player_on_exit(z->type);
            return;
        }
    }
}
