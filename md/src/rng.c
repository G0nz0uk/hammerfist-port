// Godot's random numbers (RandomPCG: pcg32), so a replay on the Mega Drive picks the same
// "random" values as the Godot game seeded with seed(1) (compare.py checks them frame for
// frame). The C64 mixes a timer into a table walk ($C0D3); Godot stands in for it.
#include "rng.h"

static unsigned long long state, inc;

static u32 pcg32(void)
{
    unsigned long long old = state;
    state = old * 6364136223846793005ULL + (inc | 1);
    u32 xorshifted = (u32)(((old >> 18) ^ old) >> 27);
    u32 rot = (u32)(old >> 59);
    return (xorshifted >> rot) | (xorshifted << ((-rot) & 31));
}

// Godot's seed(): pcg32_srandom_r(seed, PCG_DEFAULT_INC_64)
void rng_seed(unsigned long long seed)
{
    state = 0;
    inc = (1442695040888963407ULL << 1) | 1;
    pcg32();
    state += seed;
    pcg32();
}

u32 rng_randi(void)
{
    return pcg32();
}
