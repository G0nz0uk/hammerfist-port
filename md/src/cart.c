// The level window (md.ld): the 68000 sees 4 MB of cartridge as eight 512 KB regions; the
// mapper's registers (0xA130F3 ... 0xA130FF, byte writes) say which 512 KB bank of the
// cartridge each of regions 1-7 shows. Regions 5-7 (0x280000-0x3FFFFF) show the current
// level's data: level 1 is stored there itself (banks 5-7, as at power on); the others past
// the first 4 MB.
#include "cart.h"

// (md.ld: the bank each level's data starts in, as an address)
extern char __lvl1_bank[], __lvl2_bank[], __lvl3_bank[], __lvl4_bank[];

void cart_map_level(u16 n)
{
    const char *const banks[4] = {__lvl1_bank, __lvl2_bank, __lvl3_bank, __lvl4_bank};
    u16 bank = (u16)(u32)banks[(n - 1) & 3];
    volatile u8 *reg = (volatile u8 *)0xA130FB;
    SYS_disableInts();
    reg[0] = bank;                  // 0x280000-0x2FFFFF
    reg[2] = bank + 1;              // 0x300000-0x37FFFF
    reg[4] = bank + 2;              // 0x380000-0x3FFFFF
    SYS_enableInts();
}
