#ifndef RNG_H
#define RNG_H
#include <genesis.h>

void rng_seed(unsigned long long seed);
u32 rng_randi(void);       // Godot's randi()

#endif
