"""Extract and unpack the Hammerfist level files from the D64.

Usage:  python unpack_levels.py [d64] [out_dir]

The disk holds a boot file and files "00".."03". "00" is the game's fast
loader ($2A00): it asks the drive for a file and unpacks it while the bytes
arrive. Each file is a series of chunks, each with a 5-byte header (bit buffer,
end address, byte count) and LZ data written downwards from the end address.
This runs the loader's own 6502 depacker in py65 and replaces the one call
that needs the drive, "get next byte" at $2B58, with reads from the file.

The boot file holds level 1. It is a cracked release, so the game is wrapped
in several layers, unpacked here in the order a real C64 runs them:
  1. RLE unpacker at $0810 (runs in the stack page, returns to $0810)
  2. crack intro; on SPACE it moves $1100-$FBFF down to $0800, after
     restoring $2000-$24FF from its save area at $FB00
  3. trainer menu; it sets the end-of-data pointer $AE/$AF for step 4 and
     copies its start-up stub to $02A7
  4. decruncher at $080E (copies the data to the top of memory, unpacks up)
  5. the game's own unpacker at $0810, which ends by jumping to $02A7
Steps 2 and 3 need the KERNAL, so they are done here directly.

Each level ends by asking the loader for the next file, so the order is
boot -> 01 -> 02 -> 03. Writes out_dir/<name>.prg (raw file from disk) and
out_dir/level<n>.bin (64KB memory image after unpacking, same layout as a
VICE RAM dump).
"""
import sys
from pathlib import Path

from py65.devices.mpu6502 import MPU

ROOT = Path(__file__).parent
SECTORS = [21] * 17 + [19] * 7 + [18] * 6 + [17] * 5
LOADER = "00"
LOADER_ADDR = 0x2A00
GET_BYTE = 0x2B58       # loader's "next byte from drive"
CHUNK_LOOP = 0x2A52     # reads a chunk header, unpacks, repeats
DONE = 0x0100           # loader jumps here when the file is complete
MAX_STEPS = 50_000_000
BOOT = "HAMMERFI.+3/3532"
LEVEL_FILES = [BOOT, "01", "02", "03"]
INTRO_SAVE = (0x2000, 0x2500, 0xFB00)   # intro keeps $2000-$24FF at $FB00
INTRO_MOVE = (0x1100, 0xFC00, 0x0800)   # then moves the game down by $900
TRAINER_END = 0xC200                    # LDA #lo / STA $AE / LDA #hi / STA $AF
DECRUNCH = 0x080E
DECRUNCH_DONE = 0x01AA
GAME_UNPACK = 0x0810
GAME_START = 0x02A7


def sector(d64, track, sec):
    off = (sum(SECTORS[:track - 1]) + sec) * 256
    return d64[off:off + 256]


def directory(d64):
    """Yield (name, bytes) for each PRG file on the disk."""
    track, sec = 18, 1
    while track:
        block = sector(d64, track, sec)
        for i in range(8):
            e = block[i * 32:i * 32 + 32]
            if e[2] & 0x07 == 2:        # PRG
                name = e[5:21].split(b"\xa0")[0].decode("latin-1")
                yield name, read_file(d64, e[3], e[4])
        track, sec = block[0], block[1]


def read_file(d64, track, sec):
    out = bytearray()
    while track:
        block = sector(d64, track, sec)
        track, sec = block[0], block[1]
        out += block[2:] if track else block[2:sec + 1]
    return bytes(out)


def unpack(loader, data):
    mem = bytearray(65536)
    mem[LOADER_ADDR:LOADER_ADDR + len(loader) - 2] = loader[2:]
    cpu = MPU()
    cpu.memory = mem
    cpu.sp = 0xFF

    def push(v):
        mem[0x100 + cpu.sp] = v
        cpu.sp = (cpu.sp - 1) & 0xFF

    def pull():
        cpu.sp = (cpu.sp + 1) & 0xFF
        return mem[0x100 + cpu.sp]

    def rts():
        lo, hi = pull(), pull()
        cpu.pc = (hi << 8 | lo) + 1

    # Return address $2A13: after the chunk loop ends, RTS lands on JMP $0100.
    push(0x2A)
    push(0x13)
    cpu.pc = CHUNK_LOOP
    pos = chunks = 0
    for _ in range(MAX_STEPS):
        if cpu.pc == DONE:
            break
        if cpu.pc == CHUNK_LOOP:
            chunks += 1
        if cpu.pc == GET_BYTE:
            if pos == len(data):    # end of file: loader does PLA PLA RTS
                pull()
                pull()
            else:
                cpu.a = data[pos]
                pos += 1
            rts()
            continue
        cpu.step()
    else:
        raise RuntimeError("depacker did not finish")
    return bytes(mem), chunks - 1


def run(cpu, start, stop, step_first=False):
    """Run from start until pc == stop (stop may equal start: step once first)."""
    cpu.pc = start
    if step_first:
        cpu.step()
    for _ in range(MAX_STEPS):
        if cpu.pc == stop:
            return
        cpu.step()
    raise RuntimeError(f"no ${stop:04X} after running from ${start:04X}")


def unpack_boot(data):
    mem = bytearray(65536)
    load = data[0] | data[1] << 8
    end = load + len(data) - 2
    mem[load:end] = data[2:]
    mem[0x01] = 0x37
    mem[0xAE], mem[0xAF] = end & 0xFF, end >> 8      # set by KERNAL LOAD
    cpu = MPU()
    cpu.memory = mem
    cpu.sp = 0xFF
    run(cpu, 0x0810, 0x0810, step_first=True)

    src, src_end, dst = INTRO_SAVE
    mem[dst:dst + src_end - src] = mem[src:src_end]
    src, src_end, dst = INTRO_MOVE
    mem[dst:dst + src_end - src] = mem[src:src_end]

    t = mem[TRAINER_END:TRAINER_END + 8]
    if t[0] != 0xA9 or t[2:4] != b"\x85\xae" or t[4] != 0xA9 or t[6:8] != b"\x85\xaf":
        raise LookupError("trainer end pointer not found")
    mem[0xAE], mem[0xAF] = t[1], t[5]
    mem[GAME_START:0x0300] = mem[TRAINER_END + GAME_START - 0x0200:TRAINER_END + 0x0100]

    cpu.sp = 0xFF
    run(cpu, DECRUNCH, DECRUNCH_DONE)
    cpu.sp = 0xFF
    run(cpu, GAME_UNPACK, GAME_START)
    return bytes(mem)


def main():
    d64 = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "roms" / "HAMMFIST.D64"
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "unpacked"
    out.mkdir(exist_ok=True)
    files = dict(directory(d64.read_bytes()))
    for name, data in files.items():
        (out / f"{name.replace('/', '_')}.prg").write_bytes(data)
    loader = files[LOADER]
    for n, name in enumerate(LEVEL_FILES, 1):
        path = out / f"level{n}.bin"
        if name == BOOT:
            path.write_bytes(unpack_boot(files[name]))
            print(f"{name}: boot file -> {path}")
        else:
            image, chunks = unpack(loader, files[name])
            path.write_bytes(image)
            print(f"{name}: {len(files[name])} bytes -> {chunks} chunks, {path}")


if __name__ == "__main__":
    main()
