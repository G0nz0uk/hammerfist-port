# Hammerfist: SGDK's makefile, linked with md/md.ld (the level window) instead of SGDK's own.
# (LDEXTRA=-Wl,--defsym=LVL1_AT=0x400000: a test build with level 1 stored past 4 MB)
include $(GDK)/makefile.gen

$(OUT)/rom.out: $(OUT)/sega.o $(OUT)/cmd_ $(LIBMD) md.ld
	$(MKDIR) -p $(dir $@)
	$(CC) -m68000 -B$(BIN) -n -T md.ld -nostdlib $(OUT)/sega.o @$(OUT)/cmd_ $(LIBMD) $(LIBGCC) -o $(OUT)/rom.out -Wl,--gc-sections -flto -flto=auto -ffat-lto-objects $(LDEXTRA)
	$(RM) $(OUT)/cmd_
