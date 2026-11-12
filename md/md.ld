/* Hammerfist's copy of SGDK 2.11's md.ld, with the level window (see .lvl1) */
OUTPUT_ARCH(m68k)
SEARCH_DIR(.)
/*GROUP(-lbcc -lc -lgcc)*/
__DYNAMIC  =  0;

/*
 * Setup the memory map of the SEGA Genesis.
 * stack grows down from high memory.
 *
 * The memory map look like this:
 * +--------------------+ <- low memory
 * | .text              |
 * |        _etext      |
 * |        ctor list   | the ctor and dtor lists are for
 * |        dtor list   | C++ support
 * +--------------------+
 * .                    .
 * .                    .
 * .                    .
 * +--------------------+ <- 0xE0FF0000
 * | .data              | initialized data goes here
 * |        _data       |
 * |        _edata      |
 * +--------------------+
 * | .bss               |
 * |        _bstart     | start of bss, cleared by crt0
 * |        _bend       | start of heap, used by sbrk()
 * +--------------------+
 * .                    .
 * .                    .
 * .                    .
 * |        __stack     | top of stack
 * +--------------------+ <- 0xE1000000
 */
MEMORY
{
	rom (rx) : ORIGIN = 0x00000000, LENGTH = 0xE0000000
	ram : ORIGIN = 0xE0FF0000, LENGTH = 0x00010000
}

/*
 * allocate the stack to be at the top of memory, since the stack
 * grows down
 */

PROVIDE (__stack = 0xE1000000);


SECTIONS
{
  .text 0x00000000:
  {
    KEEP(*(.text.keepboot)) *(.text.*) *(.text)
    . = ALIGN(0x4);
     __CTOR_LIST__ = .;
    LONG((__CTOR_END__ - __CTOR_LIST__) / 4 - 2)
    *(.ctors)
    LONG(0)
    __CTOR_END__ = .;
    __DTOR_LIST__ = .;
    LONG((__DTOR_END__ - __DTOR_LIST__) / 4 - 2)
    *(.dtors)
     LONG(0)
    __DTOR_END__ = .;

    *(EXCLUDE_FILE(*res/level*.o) .rodata EXCLUDE_FILE(*res/level*.o) .rodata.*)
    *(.gcc_except_table .gcc_except_table.*)

    . = ALIGN(0x4);
    __INIT_SECTION__ = . ;
    *(.init)
    SHORT (0x4E75)	/* rts */

    __FINI_SECTION__ = . ;
    *(.fini)
    SHORT (0x4E75)	/* rts */

    _etext = .;
    *(.lit)

    *(EXCLUDE_FILE(*res/level*.o) .rodata_bin)
    *(EXCLUDE_FILE(*res/level*.o) .rodata_binf)
  } > rom
  _stext = SIZEOF (.text);

  .data 0xE0FF0000 :
  AT ( ADDR (.text) + SIZEOF (.text) )
  {
    *(.got.plt) *(.got)
    *(.shdata)
    *(.data .data.*)
    *(.ramprog .ramprog.*)
    _edata = .;
  } > ram
  _sdata = SIZEOF (.data);

  /* Hammerfist: each level's data in the level window, 0x280000-0x3FFFFF (1.5 MB): the
     cartridge's bank registers (SEGA's mapper: 0xA130FB, FD, FF) map the current level's
     three 512 KB banks there. Level 1 is stored there itself (banks 5-7); levels 2-4 after
     the first 4 MB (banks 8-10, 11-13, 14-16). Everything else must end below the window. */
  ASSERT (ADDR (.text) + SIZEOF (.text) + SIZEOF (.data) <= 0x280000, "the code and shared data reach the level window")
  .lvl1 0x280000 : AT (DEFINED (LVL1_AT) ? LVL1_AT : 0x280000)
  {
    LONG (0x4C564C01)                  /* 'LVL' n: which level is mapped (levels.c) */
    *(.lvl1)
    *res/level1.o(.rodata .rodata.* .rodata_bin .rodata_binf)
  } > rom
  ASSERT (SIZEOF (.lvl1) <= 0x180000, "level 1's data is over 1.5 MB")
  __lvl1_bank = LOADADDR (.lvl1) / 0x80000;     /* (cart.c: the banks to map) */

  .lvl2 0x280000 : AT (0x400000)
  {
    LONG (0x4C564C02)                  /* 'LVL' n: which level is mapped (levels.c) */
    *(.lvl2)
    *res/level2.o(.rodata .rodata.* .rodata_bin .rodata_binf)
  } > rom
  ASSERT (SIZEOF (.lvl2) <= 0x180000, "level 2's data is over 1.5 MB")
  __lvl2_bank = LOADADDR (.lvl2) / 0x80000;

  .lvl3 0x280000 : AT (0x580000)
  {
    LONG (0x4C564C03)                  /* 'LVL' n: which level is mapped (levels.c) */
    *(.lvl3)
    *res/level3.o(.rodata .rodata.* .rodata_bin .rodata_binf)
  } > rom
  ASSERT (SIZEOF (.lvl3) <= 0x180000, "level 3's data is over 1.5 MB")
  __lvl3_bank = LOADADDR (.lvl3) / 0x80000;

  .lvl4 0x280000 : AT (0x700000)
  {
    LONG (0x4C564C04)                  /* 'LVL' n: which level is mapped (levels.c) */
    *(.lvl4)
    *res/level4.o(.rodata .rodata.* .rodata_bin .rodata_binf)
  } > rom
  ASSERT (SIZEOF (.lvl4) <= 0x180000, "level 4's data is over 1.5 MB")
  __lvl4_bank = LOADADDR (.lvl4) / 0x80000;

  .bss 0xE0FF0000 + SIZEOF (.data) :
  {
    _start = . ;
    *(.shbss)
    *(.bss .bss.*)
    *(COMMON)
    _bend = . ;
  } > ram

  .stab 0 (NOLOAD) :
  {
    *(.stab)
  }

  .stabstr 0 (NOLOAD) :
  {
    *(.stabstr)
  }

  .eh_frame 0 (NOLOAD) :
  {
    *(.eh_frame)
  }
}
