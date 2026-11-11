// made by tools/md/make_screens.py: do not edit
#include <genesis.h>
#include "level1.h"
#include "../glow.h"
#include "../screens.h"

extern const u16 l1s0_glow_tile_count; extern const u32 l1s0_glow_tiles[];
extern const u16 l1s0_glow_sprite_count; extern const GlowSprite l1s0_glow_sprites[];
extern const u16 l1s1_glow_tile_count; extern const u32 l1s1_glow_tiles[];
extern const u16 l1s1_glow_sprite_count; extern const GlowSprite l1s1_glow_sprites[];
extern const u16 l1s2_glow_tile_count; extern const u32 l1s2_glow_tiles[];
extern const u16 l1s2_glow_sprite_count; extern const GlowSprite l1s2_glow_sprites[];
extern const u16 l1s3_glow_tile_count; extern const u32 l1s3_glow_tiles[];
extern const u16 l1s3_glow_sprite_count; extern const GlowSprite l1s3_glow_sprites[];
extern const u16 l1s4_glow_tile_count; extern const u32 l1s4_glow_tiles[];
extern const u16 l1s4_glow_sprite_count; extern const GlowSprite l1s4_glow_sprites[];
extern const u16 l1s5_glow_tile_count; extern const u32 l1s5_glow_tiles[];
extern const u16 l1s5_glow_sprite_count; extern const GlowSprite l1s5_glow_sprites[];
extern const u16 l1s6_glow_tile_count; extern const u32 l1s6_glow_tiles[];
extern const u16 l1s6_glow_sprite_count; extern const GlowSprite l1s6_glow_sprites[];
extern const u16 l1s7_glow_tile_count; extern const u32 l1s7_glow_tiles[];
extern const u16 l1s7_glow_sprite_count; extern const GlowSprite l1s7_glow_sprites[];
const ScreenLooks level1_screens[] = {
    {&l1s0_c64, &l1s0_v2, l1s0_glow_tiles, &l1s0_glow_tile_count, l1s0_glow_sprites, &l1s0_glow_sprite_count},
    {&l1s1_c64, &l1s1_v2, l1s1_glow_tiles, &l1s1_glow_tile_count, l1s1_glow_sprites, &l1s1_glow_sprite_count},
    {&l1s2_c64, &l1s2_v2, l1s2_glow_tiles, &l1s2_glow_tile_count, l1s2_glow_sprites, &l1s2_glow_sprite_count},
    {&l1s3_c64, &l1s3_v2, l1s3_glow_tiles, &l1s3_glow_tile_count, l1s3_glow_sprites, &l1s3_glow_sprite_count},
    {&l1s4_c64, &l1s4_v2, l1s4_glow_tiles, &l1s4_glow_tile_count, l1s4_glow_sprites, &l1s4_glow_sprite_count},
    {&l1s5_c64, &l1s5_v2, l1s5_glow_tiles, &l1s5_glow_tile_count, l1s5_glow_sprites, &l1s5_glow_sprite_count},
    {&l1s6_c64, &l1s6_v2, l1s6_glow_tiles, &l1s6_glow_tile_count, l1s6_glow_sprites, &l1s6_glow_sprite_count},
    {&l1s7_c64, &l1s7_v2, l1s7_glow_tiles, &l1s7_glow_tile_count, l1s7_glow_sprites, &l1s7_glow_sprite_count},
};
