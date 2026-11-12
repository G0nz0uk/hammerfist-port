// Music and sound effects, as the C64 plays them (Godot's sound.gd): one mode at a time
// ($13B3): music, effects or silence (pad Start cycles them, the C64's F1). The audio is
// the game's own SID player rendered (export_sound.py), played as samples by SGDK's XGM2
// driver on the Z80: three channels, as the SID's three voices.
#ifndef SOUND_H
#define SOUND_H
#include <genesis.h>

// effect numbers the game uses (its JSR $32DA calls)
enum { SFX_SHOT_HIT = 0, SFX_THUD = 1, SFX_SHOT = 2, SFX_EXPLODE = 4, SFX_BREAK = 6, SFX_HURT = 7,
       SFX_KNOCKED = 8, SFX_DOOR = 9, SFX_MORPH = 10, SFX_COLLECT = 11, SFX_DRAIN = 12,
       SFX_CHARGE = 13, SFX_SIREN = 14 };
enum { MODE_MUSIC, MODE_EFFECTS, MODE_OFF };

void sound_init(void);
void sound_music(u16 tune);         // 0 the game's, 1 the level's end, 0xFFFF none
void sound_effect(u8 n);
void sound_cycle_mode(void);
void sound_tick(void);
extern u8 sound_mode;
// the level's end overrides the mode ($13B3): the closing explosions always sound ($80), and
// the end screen's tune plays as well ($81)
extern bool sound_forced_effects, sound_forced_music;

#endif
