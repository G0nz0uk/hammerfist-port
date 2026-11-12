"""Put each level's generated data into its own section (.lvl1 ... .lvl4), which the link
script (md/md.ld) places in the level window: the top 1.5 MB of the 68000's 4 MB of ROM
space, 0x280000-0x3FFFFF, where the cartridge's bank registers map the current level's data.
Run by build.sh before each build; files already tagged are left as they are.

    uv run tools/md/tag_levels.py
"""
import re
from pathlib import Path

GEN = Path(__file__).resolve().parents[2] / "md/src/gen"
# a top-level definition: [static ]const <type> name[...] = ...
DEF = re.compile(r"^((?:static )?const [^=;(]*?)(\s*=)", re.M)


def level_of(name: str):
    m = re.match(r"(?:l(\d)_|level(\d)\.c$)", name)
    return (m.group(1) or m.group(2)) if m else None


def main():
    for f in sorted(GEN.glob("*.c")):
        n = level_of(f.name)
        if not n:
            continue
        text = f.read_text()
        attr = f'__attribute__((section(".lvl{n}")))'
        if attr in text:
            continue
        new = DEF.sub(lambda m: f"{m.group(1)} {attr}{m.group(2)}", text)
        f.write_text(new)
        print(f"{f.name}: level {n}")


if __name__ == "__main__":
    main()
