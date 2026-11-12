// The player (player.gd, from the C64's update routine $8879 in level 1).
#ifndef PLAYER_H
#define PLAYER_H
#include <genesis.h>

enum { HAMMERFIST, METALISIS };
enum { LEFT, RIGHT };
enum { ACT_NONE, ACT_CROUCH, ACT_KICK, ACT_PUNCH, ACT_UPPERCUT, ACT_LOW_PUNCH, ACT_FLIP,
       ACT_HIT, ACT_USE, ACT_ENTER, ACT_LEAVE };

// $DC00 joystick bits (active low)
#define J_UP 1
#define J_DOWN 2
#define J_LEFT 4
#define J_RIGHT 8
#define J_FIRE 16

typedef struct { s16 x0, y0, x1, y1; } Rect;   // x1, y1 = end (position + size), as Rect2i

typedef struct
{
    s16 x, y;               // game coordinates: screen pixel = x - 280, y - 51
    u8 character;           // $45
    u8 facing;              // $4F
    u8 phase;               // $50
    bool standing;          // $51
    bool backwards;         // $53
    bool turning;           // $54
    u8 stepping_back;       // $91
    u8 delay;               // $57
    bool hold;              // $58
    u8 action;              // $59
    u8 step;                // $5A
    u8 morph;               // $52
    bool falling;           // $76 != 0
    s16 fall_start;
    u8 energy[2];           // $0E / $0F
    u8 edges;               // $4D
    bool riding;            // $93
    u8 hit_dir;             // $BD
    u8 hit_steps;           // $BE
    u8 ammo, power;         // $17, $18
    u32 score;
    u8 weapon;              // $5B
    s16 shot_x, shot_y;     // $7D/$7E, $7F
    u8 shot_dir;            // $84
    u8 shot_effect;         // $80
    u8 facing_screen;       // $55
    u8 in_doorway;          // $56
    bool charging;          // $13D4
    u8 joy;                 // $4E

    // what is drawn (PlayerSprite)
    u8 pose;
    bool facing_left;
    u8 outline_colour;
    bool flash_fill;
    bool visible;
    bool behind;            // in one of the screen's boxes: behind the scenery
    u8 cut;                 // dying ($8167): the figure's rows from this one down wiped (42: none)
    bool spent;             // $8A79: both characters out of energy (main.c: the death)
} Player;

extern Player player;
extern bool unlimited_energy;

void player_init(void);
void player_tick(u8 input);
void player_stand_to_die(void);
void player_scorched(u8 direction, u8 damage);   // level 3's jets
void player_force_morph(void);      // level 3: Metalisis made to change into Hammerfist     // $8A57: still, in the first walk pose
// called (inside player_tick, as Godot's exit_zone signal) when the player leaves by an
// exit zone or a door: the entrance to go to
extern void (*player_on_exit)(u8 entrance);
// called when a sparkle starts (show_effect): for the display
extern void (*player_on_effect)(u8 kind, s16 ex, s16 ey);
// called at each attack's striking step with its box (v2: the engines take blows)
extern void (*player_on_struck)(Rect box);
extern void (*player_on_shot)(Rect box, bool up);   // the shot's box at each step
// a blow landing on a wall, or a headbutt (butt) against one: where (game coordinates)
extern void (*player_on_wall)(s16 x, s16 y, bool butt);
// a pose shown (show: $8C?? pose and delay set): for the display
extern void (*player_on_show)(void);

// for the level (LevelState's calls into Player)
void player_add_score(s16 points);
void player_knocked(u8 direction, u8 damage);    // an enemy's blow
void player_collect(u8 item, s16 points);
void player_show_effect(u8 kind, s16 ex, s16 ey);
u8 player_current_probe(void);
Rect player_probe_box(u8 probe);
Rect player_body_box(void);
u16 player_floors_under(u16 *out, u16 max);
bool player_ceiling_above(s16 dy);
extern u8 player_effect_frame;     // the sparkle's table A frame now (0 = none)
extern u8 player_effect_colour;

#endif
