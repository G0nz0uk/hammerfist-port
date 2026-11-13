// made by tools/md/make_screens.py: do not edit
#include <genesis.h>
#include "level1.h"
#include "../screens.h"

extern const Image l1s0_v2;
extern const V2Tiles l1s0_v2tiles;
extern const Image l1s1_v2;
extern const V2Tiles l1s1_v2tiles;
extern const Image l1s2_v2;
extern const V2Tiles l1s2_v2tiles;
extern const Image l1s3_v2;
extern const V2Tiles l1s3_v2tiles;
extern const Image l1s4_v2;
extern const V2Tiles l1s4_v2tiles;
extern const Image l1s5_v2;
extern const V2Tiles l1s5_v2tiles;
extern const Image l1s6_v2;
extern const V2Tiles l1s6_v2tiles;
extern const Image l1s7_v2;
extern const V2Tiles l1s7_v2tiles;
const ScreenLooks level1_screens[] __attribute__((section(".lvl1"))) = {
    {&l1s0_c64, &l1s0_v2, &l1s0_v2tiles},
    {&l1s1_c64, &l1s1_v2, &l1s1_v2tiles},
    {&l1s2_c64, &l1s2_v2, &l1s2_v2tiles},
    {&l1s3_c64, &l1s3_v2, &l1s3_v2tiles},
    {&l1s4_c64, &l1s4_v2, &l1s4_v2tiles},
    {&l1s5_c64, &l1s5_v2, &l1s5_v2tiles},
    {&l1s6_c64, &l1s6_v2, &l1s6_v2tiles},
    {&l1s7_c64, &l1s7_v2, &l1s7_v2tiles},
};
