"""Render the game's music and sound effects to WAV files for Godot.

Usage:  python export_sound.py [unpacked/level1.bin] [level1]

The game has two players, both driven from the raster IRQ ($67D3 in level 1):
  - music: $EEB0 plays the tune whose number is in $EEAF (1 title, 2 in game,
    3 end of level; 0 silences, $FF = playing). On PAL it is called on 5
    frames out of 6 ($13A6 counts), which sets the tempo.
  - sound effects: $32DA queues effect A on a free voice ($FC2C,X); $FC5A
    starts and steps them every frame. Effect parameters: $FEDA, 16 bytes each.
$13B3 picks which one runs: $40 music, $80 effects (bit 0: music as well, set
on the title screen), 0 silence; F1 cycles it.

Each player is wrapped in a PSID file (its code and data from the memory
image plus a small init/play stub) and rendered by VICE's vsid to
game/sound/<name>/music_<n>.wav and sfx_<nn>.wav, 22050 Hz, 6581 SID.
"""
import json
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

ROOT = Path(__file__).parent
VSID = Path.home() / "Downloads/GTK3VICE-3.10-win64/GTK3VICE-3.10-win64/bin/vsid.exe"
RATE = 22050
PAL_CYCLES = 985248                      # per second

MUSIC = (0xEE00, 0xFC40)                 # player, tunes and its variables (to $FC2B)
MUSIC_STUB = 0xFC40                      # in the effects player, unused by the music
MUSIC_PLAY = 0xEEB0
MUSIC_TUNE = 0xEEAF
FRAME_CYCLES = 19656                     # one PAL frame
## Tune number: name, loop start and end in frames (found by running the player and
## comparing its output; None = plays once). The title tune repeats whole.
TUNES = {1: ("title", 0, 9676), 2: ("game", 500, 500 + 6144), 3: ("level_end", None, 400)}

SFX = (0xFB00, 0xFFF0)                   # effects player and its table ($FEDA-$FFE9)
SFX_STUB = 0xFB00                        # in the music's area, unused by the effects
SFX_STOP = 0xFC3E
SFX_PLAY = 0xFC5A
SFX_QUEUE = 0xFC2C
SFX_COUNT = 0x11                          # effect numbers used by the game: 0..$10
SFX_SECONDS = 3
SFX_PRIORITY = 0x331A                     # $32DA: a busy voice is taken by an equal or higher one


def psid(data, load, init, play, songs, name):
    header = struct.pack(
        ">4sHHHHHHHI32s32s32sHBBH",
        b"PSID", 2, 0x7C, load, init, play, songs, 1, 0,
        name.encode()[:32], b"Wally Beben / John Twiddy", b"1990 Vivid Image",
        0x14, 0, 0, 0)
    return header + data


def music_sid(mem):
    lo, hi = MUSIC
    stub_at = MUSIC_STUB
    # init: tune = A + 1, reset the 5-in-6 counter; play: skip every 6th call ($67E1)
    counter = 0x0002                     # zero page: the player only uses $FB-$FE
    init = [0xAA, 0xE8, 0x8E, MUSIC_TUNE & 0xFF, MUSIC_TUNE >> 8,       # TAX / INX / STX tune
            0xA9, 0x00, 0x8D, counter & 0xFF, counter >> 8, 0x60]      # LDA #0 / STA cnt / RTS
    play_at = stub_at + 0x10
    play = [0xEE, counter & 0xFF, counter >> 8,                       # INC cnt
            0xAD, counter & 0xFF, counter >> 8, 0xC9, 0x06, 0x90, 0x06,  # LDA cnt / CMP #6 / BCC
            0xA9, 0x00, 0x8D, counter & 0xFF, counter >> 8, 0x60,       # cnt = 0 / RTS
            0x4C, MUSIC_PLAY & 0xFF, MUSIC_PLAY >> 8]                  # JMP play
    body = bytearray(mem[lo:hi]) + bytes(0x40)
    body[stub_at - lo:stub_at - lo + len(init)] = bytes(init)
    body[play_at - lo:play_at - lo + len(play)] = bytes(play)
    return psid(bytes(body), lo, stub_at, play_at, len(TUNES), "Hammerfist")


def sfx_sid(mem):
    lo, hi = SFX
    stub_at = SFX_STUB
    # init: stop everything, volume up, queue effect A on voice 0, the others free
    init = [0x48, 0x20, SFX_STOP & 0xFF, SFX_STOP >> 8,                 # PHA / JSR stop
            0xA9, 0x5F, 0x8D, 0x18, 0xD4,                               # LDA #$5F / STA $D418
            0xA9, 0xFF, 0x8D, (SFX_QUEUE + 1) & 0xFF, (SFX_QUEUE + 1) >> 8,
            0x8D, (SFX_QUEUE + 2) & 0xFF, (SFX_QUEUE + 2) >> 8,
            0x68, 0x8D, SFX_QUEUE & 0xFF, SFX_QUEUE >> 8, 0x60]          # PLA / STA queue / RTS
    body = bytearray(mem[lo:hi]) + bytes(0x20)
    body[stub_at - lo:stub_at - lo + len(init)] = bytes(init)
    return psid(bytes(body), lo, stub_at, SFX_PLAY, SFX_COUNT, "Hammerfist effects")


def render(sid_file, tune, frames, out):
    """Start vsid playing `tune` of the file into a WAV (in real time: its WAV output
    stays empty in warp mode). Returns the process."""
    out.parent.mkdir(parents=True, exist_ok=True)
    cmd = [str(VSID), "-console", "-silent", "-sounddev", "wav", "-soundarg", str(out),
           "-soundrate", str(RATE), "-soundoutput", "1", "-sidenginemodel", "256",
           "-tune", str(tune), "-limitcycles", str(FRAME_CYCLES * frames), str(sid_file)]
    return subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def remove_click(path, fade_out=False):
    """The 6581 jumps by a DC offset when the volume is set; a DC-blocking filter and a
    few milliseconds of fade turn that click into silence."""
    with wave.open(str(path), "rb") as w:
        params = w.getparams()
        samples = list(memoryview(w.readframes(w.getnframes())).cast("h"))
    out, prev_x, prev_y = [], 0.0, 0.0
    for x in samples:
        y = x - prev_x + 0.996 * prev_y
        prev_x, prev_y = x, y
        out.append(y)
    fade = RATE // 200
    for i in range(min(fade, len(out))):
        out[i] *= i / fade
        if fade_out:
            out[-1 - i] *= i / fade
    data = b"".join(struct.pack("<h", max(-32768, min(32767, int(v)))) for v in out)
    with wave.open(str(path), "wb") as w:
        w.setparams(params)
        w.writeframes(data)


def trim_silence(path, threshold=64):
    """Cut trailing silence so effects end when they go quiet."""
    with wave.open(str(path), "rb") as w:
        params = w.getparams()
        frames = w.readframes(w.getnframes())
    width = params.sampwidth * params.nchannels
    samples = memoryview(frames).cast("h")
    end = len(samples)
    while end > 0 and abs(samples[end - 1]) < threshold:
        end -= 1
    end = min(len(samples), end + RATE // 20)
    with wave.open(str(path), "wb") as w:
        w.setparams(params)
        w.writeframes(bytes(frames[:end * 2 // params.nchannels * params.nchannels]))


def main():
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "unpacked/level1.bin"
    name = sys.argv[2] if len(sys.argv) > 2 else "level1"
    mem = src.read_bytes()[-65536:]
    out = ROOT / "game" / "sound" / name
    info = {"rate": RATE, "frame_rate": PAL_CYCLES / FRAME_CYCLES, "music": {}, "sfx": []}
    with tempfile.TemporaryDirectory() as tmp:
        music = Path(tmp) / "music.sid"
        music.write_bytes(music_sid(mem))
        effects = Path(tmp) / "sfx.sid"
        effects.write_bytes(sfx_sid(mem))
        jobs = []
        for n, (label, start, end) in TUNES.items():
            jobs.append(render(music, n, end, out / f"music_{label}.wav"))
            fps = PAL_CYCLES / FRAME_CYCLES
            info["music"][label] = {"file": f"music_{label}.wav",
                                    "loop_start": None if start is None else round(start / fps * RATE),
                                    "loop_end": None if start is None else round(end / fps * RATE)}
        sfx_frames = round(SFX_SECONDS * PAL_CYCLES / FRAME_CYCLES)
        for n in range(SFX_COUNT):
            jobs.append(render(effects, n + 1, sfx_frames, out / f"sfx_{n:02d}.wav"))
            info["sfx"].append({"file": f"sfx_{n:02d}.wav", "priority": mem[SFX_PRIORITY + n]})
        for j in jobs:
            j.wait()
    for n in range(SFX_COUNT):
        remove_click(out / f"sfx_{n:02d}.wav")
        trim_silence(out / f"sfx_{n:02d}.wav")
        remove_click(out / f"sfx_{n:02d}.wav", fade_out=True)
    for label, *_ in TUNES.values():
        remove_click(out / f"music_{label}.wav")
    (out / "sound.json").write_text(json.dumps(info, indent=1))
    print(f"wrote {len(TUNES)} tunes and {SFX_COUNT} effects to {out}")


if __name__ == "__main__":
    main()
