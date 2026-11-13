// made by tools/md/make_screens.py: do not edit
#include <genesis.h>
#include "level2.h"
#include "../screens.h"

extern const Image l2s0_v2;
extern const V2Tiles l2s0_v2tiles;
extern const Image l2s1_v2;
extern const V2Tiles l2s1_v2tiles;
extern const Image l2s2_v2;
extern const V2Tiles l2s2_v2tiles;
extern const Image l2s3_v2;
extern const V2Tiles l2s3_v2tiles;
extern const Image l2s4_v2;
extern const V2Tiles l2s4_v2tiles;
extern const Image l2s5_v2;
extern const V2Tiles l2s5_v2tiles;
extern const Image l2s6_v2;
extern const V2Tiles l2s6_v2tiles;
extern const Image l2s7_v2;
extern const V2Tiles l2s7_v2tiles;
const ScreenLooks level2_screens[] __attribute__((section(".lvl2"))) = {
    {&l2s0_c64, &l2s0_v2, &l2s0_v2tiles},
    {&l2s1_c64, &l2s1_v2, &l2s1_v2tiles},
    {&l2s2_c64, &l2s2_v2, &l2s2_v2tiles},
    {&l2s3_c64, &l2s3_v2, &l2s3_v2tiles},
    {&l2s4_c64, &l2s4_v2, &l2s4_v2tiles},
    {&l2s5_c64, &l2s5_v2, &l2s5_v2tiles},
    {&l2s6_c64, &l2s6_v2, &l2s6_v2tiles},
    {&l2s7_c64, &l2s7_v2, &l2s7_v2tiles},
};
