// Enemies and objects (Godot's actors.gd, from the C64's actor code; level 1 addresses):
// up to 4 actors at once, spawned from the screen's object records in the level's memory.
#ifndef ACTORS_H
#define ACTORS_H
#include <genesis.h>
#include "player.h"

typedef struct { u16 rec; u8 param; } ActorObject;
extern const ActorObject l1_objects[];
extern const u8 l1_object_first[];
extern const u16 l1_entrances_table;

#define MAX_ACTORS 4

typedef struct
{
    bool used;
    u8 index;
    u8 slot;                    // its slot (screen object)
    u16 rec;                    // the object record
    u8 flags;                   // $132E: 2 no steering, 8 respawn, $10/$20 knock-back, $80 never mirror
    u16 init_routine, ai_routine;
    u16 hitbox;                 // top, bottom, left, right, width
    u16 hb_at; u8 hb[5];        // (its bytes, kept: read from hb_at)
    s16 x, y;
    u8 facing;                  // bit 0: 1 = right (graphics mirrored)
    s16 start_x, start_y;
    u8 state;
    u16 anim;
    u8 anim_i;
    u16 anim_time;
    u8 size;                    // low nibble sprites used, high nibble explosion size
    s16 xmin, xmax, ymin, ymax;
    u8 hp, item, knock_length, max_deaths, deaths;
    s16 vx, vy, saved_vx, saved_vy;
    u8 knock_time;
    s8 hit_count;
    u8 counter, fall, hit_time;
    u8 flash;                   // hit_time as draw_actor saw it (white while > 0)
    u16 path;
    u8 path_i, path_n, path_vx, path_vy;
    s16 top, bottom, left, right;
    bool hidden;                // waiting in a door
    bool blasted;               // v2: its explosion started (fx.c)
} Actor;

extern Actor actors[MAX_ACTORS];
extern u8 actor_order[MAX_ACTORS], actor_order_n;   // draw order, first = frontmost
extern bool actors_last_hit_from_left;
extern bool actors_enabled;

void actors_enter_screen(u16 screen);
void actors_tick(void);
u16 actors_player_attack(Rect box, u8 damage);      // actors hit
bool actors_player_contact(Rect box);
void actors_blow_up_all(void);
bool actors_slot_busy(u8 k);                        // the screen's object k has an actor

// level 2's own bytes
#define L2_TANK 0xB2EB          // screen 3's tank: water height, 0 empty .. $4B full
#define L2_TANK_MODE 0xB2EC     // 0 still, 1 filling, 2 draining
#define L2_CART 0xB2ED          // 1: the cart was pushed off screen 0 into screen 1
// a piece of an actor to draw: returns FALSE past the last
// letter: item + 1 ($A01D); behind: in one of the screen's boxes ($9925)
typedef struct { s16 x, y; u8 frame, colour; bool mirror; s8 below; u8 letter; bool behind; } ActorPiece;
u16 actors_pieces(const Actor *a, ActorPiece *out, u16 max);
// v2: how an enemy dies (Godot's actors.gd _v2_death)
enum { DIES_MACHINE, DIES_FIREBALL, DIES_PEOPLE, DIES_SEA, DIES_DIVER, DIES_GOO, DIES_INSECT };
u8 actors_v2_death(const Actor *a);

#endif
