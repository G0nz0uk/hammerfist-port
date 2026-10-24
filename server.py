from pathlib import Path
from fastmcp import FastMCP
from py65.devices.mpu6502 import MPU
from py65.disassembler import Disassembler

DUMPS = Path(__file__).parent / "dumps"
mcp = FastMCP("c64")
_cache: dict[str, bytes] = {}


def load(name: str) -> bytes:
    path = (DUMPS / name).resolve()
    if DUMPS.resolve() not in path.parents:
        raise ValueError("Dump must be inside the dumps folder")
    if name not in _cache:
        data = path.read_bytes()
        if len(data) == 65538:  # stray 2-byte load address
            data = data[2:]
        _cache[name] = data
    return _cache[name]


@mcp.tool
def list_dumps() -> list[str]:
    """List available dump files."""
    return sorted(p.name for p in DUMPS.glob("*.bin"))


@mcp.tool
def read_memory(dump: str, address: int, length: int = 64) -> str:
    """Hex dump of `length` bytes at `address` (decimal integer)."""
    data = load(dump)
    end = min(address + length, len(data))
    lines = []
    for a in range(address, end, 16):
        chunk = data[a:min(a + 16, end)]
        hexpart = " ".join(f"{b:02X}" for b in chunk)
        ascii_ = "".join(chr(b) if 32 <= b < 127 else "." for b in chunk)
        lines.append(f"{a:04X}: {hexpart:<47}  {ascii_}")
    return "\n".join(lines)


@mcp.tool
def disassemble(dump: str, address: int, count: int = 20) -> str:
    """Disassemble `count` 6502 instructions starting at `address`."""
    data = load(dump)
    mpu = MPU()
    mpu.memory = list(data) + [0] * (65536 - len(data))
    dis = Disassembler(mpu)
    out, pc = [], address
    for _ in range(count):
        if pc > 0xFFFF:
            break
        length, text = dis.instruction_at(pc)
        raw = " ".join(f"{mpu.memory[(pc + i) & 0xFFFF]:02X}" for i in range(length))
        out.append(f"{pc:04X}  {raw:<9} {text}")
        pc += length
    return "\n".join(out)


@mcp.tool
def diff_dumps(a: str, b: str, start: int = 0, end: int = 0xFFFF,
               max_ranges: int = 100) -> str:
    """List contiguous address ranges that differ between two dumps."""
    da, db = load(a), load(b)
    ranges, run_start = [], None
    for i in range(start, min(end + 1, len(da), len(db))):
        if da[i] != db[i]:
            if run_start is None:
                run_start = i
        elif run_start is not None:
            ranges.append((run_start, i - 1))
            run_start = None
    if run_start is not None:
        ranges.append((run_start, min(end, len(da), len(db)) - 1))
    shown = [f"{s:04X}-{e:04X} ({e - s + 1} bytes)" for s, e in ranges[:max_ranges]]
    extra = f"\n... {len(ranges) - max_ranges} more ranges" if len(ranges) > max_ranges else ""
    return f"{len(ranges)} differing ranges\n" + "\n".join(shown) + extra


if __name__ == "__main__":
    mcp.run()
