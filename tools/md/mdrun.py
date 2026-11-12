"""Run a Mega Drive ROM headless with scripted pad input and save screenshots.

Loads the Genesis Plus GX libretro core (from RetroArch / EmuDeck) through ctypes:
no window, no sound, same result every run.

    uv run tools/md/mdrun.py ROM --frames=120 --shots=dir [--every=N] [--input=in.json]

--input: JSON list [[frames, buttons], ...]; buttons is a string of letters:
    U D L R A B C S(tart) X Y Z M(ode), e.g. [[60, ""], [30, "R"], [10, "RA"]]
--shots: folder for PNGs; saves the last frame, plus every N frames with --every.
"""
import argparse
import ctypes as C
import json
import os
import sys
from pathlib import Path

from PIL import Image

CORE = Path(os.environ.get("MD_CORE", Path.home() / "EmuDeck/Emulators/RetroArch/cores/genesis_plus_gx_libretro.dll"))

# libretro joypad ids
JOY = {"B": 0, "Y": 1, "S": 3, "U": 4, "D": 5, "L": 6, "R": 7, "A": 8, "X": 9, "M": 2, "C": 11, "Z": 10}
# Genesis Plus GX maps: libretro B -> MD A? Its default map is: Y=A, B=B, A=C, L=X, X=Y, R=Z.
# We want MD buttons by letter, so translate MD letter -> libretro id.
MD_TO_RETRO = {"U": 4, "D": 5, "L": 6, "R": 7, "S": 3, "M": 2,
               "A": 1, "B": 0, "C": 8, "X": 10, "Y": 9, "Z": 11}

ENV_CB = C.CFUNCTYPE(C.c_bool, C.c_uint, C.c_void_p)
VIDEO_CB = C.CFUNCTYPE(None, C.c_void_p, C.c_uint, C.c_uint, C.c_size_t)
AUDIO_CB = C.CFUNCTYPE(None, C.c_int16, C.c_int16)
AUDIO_BATCH_CB = C.CFUNCTYPE(C.c_size_t, C.c_void_p, C.c_size_t)
POLL_CB = C.CFUNCTYPE(None)
STATE_CB = C.CFUNCTYPE(C.c_int16, C.c_uint, C.c_uint, C.c_uint, C.c_uint)


class RetroVariable(C.Structure):
    _fields_ = [("key", C.c_char_p), ("value", C.c_char_p)]


REGION = os.environ.get("MD_REGION", "").encode() or None


class GameInfo(C.Structure):
    _fields_ = [("path", C.c_char_p), ("data", C.c_void_p), ("size", C.c_size_t), ("meta", C.c_char_p)]


class Runner:
    def __init__(self, rom: Path):
        self.core = C.CDLL(str(CORE))
        self.pixfmt = 1  # 0 = 0RGB1555, 1 = XRGB8888, 2 = RGB565
        self.frame = None
        self.pressed = set()
        self.audio = bytearray()          # stereo 16-bit samples, if keep_audio
        self.keep_audio = False
        sysdir = C.c_char_p(str(Path(os.environ.get("TEMP", ".")) / "mdrun").encode())
        os.makedirs(sysdir.value.decode(), exist_ok=True)
        self._sysdir = sysdir

        def env(cmd, data):
            cmd &= 0xFFFF
            if cmd in (9, 31):  # system / save directory
                C.cast(data, C.POINTER(C.c_char_p))[0] = self._sysdir.value
                return True
            if cmd == 10:  # set pixel format
                self.pixfmt = C.cast(data, C.POINTER(C.c_int))[0]
                return True
            if cmd == 15 and REGION:  # get variable: the console's region (MD_REGION=pal|ntsc-u|...)
                var = C.cast(data, C.POINTER(RetroVariable))[0]
                if var.key == b"genesis_plus_gx_region_detect":
                    C.cast(data, C.POINTER(RetroVariable))[0].value = REGION
                    return True
                return False
            if cmd == 3:  # can dupe
                C.cast(data, C.POINTER(C.c_bool))[0] = True
                return True
            return False

        def video(data, w, h, pitch):
            if not data:
                return
            buf = C.string_at(data, pitch * h)
            if self.pixfmt == 1:
                img = Image.frombuffer("RGBX", (w, h), buf, "raw", "BGRX", pitch, 1).convert("RGB")
            else:  # RGB565
                img = Image.frombuffer("RGB", (w, h), buf, "raw", "BGR;16", pitch, 1)
            self.frame = img

        def state(port, device, index, bid):
            if port != 0 or device != 1:
                return 0
            return 1 if bid in self.pressed else 0

        self._cbs = [ENV_CB(env), VIDEO_CB(video), AUDIO_CB(lambda l, r: None),
                     AUDIO_BATCH_CB(self._batch), POLL_CB(lambda: None), STATE_CB(state)]
        c = self.core
        c.retro_set_environment(self._cbs[0])
        c.retro_init()
        c.retro_set_video_refresh(self._cbs[1])
        c.retro_set_audio_sample(self._cbs[2])
        c.retro_set_audio_sample_batch(self._cbs[3])
        c.retro_set_input_poll(self._cbs[4])
        c.retro_set_input_state(self._cbs[5])
        data = rom.read_bytes()
        self._rom = C.create_string_buffer(data, len(data))
        info = GameInfo(str(rom).encode(), C.cast(self._rom, C.c_void_p), len(data), None)
        c.retro_load_game.restype = C.c_bool
        if not c.retro_load_game(C.byref(info)):
            sys.exit("core refused the ROM")

    def _batch(self, data, frames):
        if self.keep_audio:
            self.audio += C.string_at(data, frames * 4)
        return frames

    def run(self, buttons: str):
        self.pressed = {MD_TO_RETRO[b] for b in buttons}
        self.core.retro_run()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rom", type=Path)
    ap.add_argument("--frames", type=int, default=120)
    ap.add_argument("--input", type=Path)
    ap.add_argument("--shots", type=Path)
    ap.add_argument("--every", type=int, default=0)
    ap.add_argument("--wav", type=Path, help="save the sound to this .wav")
    a = ap.parse_args()
    script = json.loads(a.input.read_text()) if a.input else [[a.frames, ""]]
    r = Runner(a.rom)
    r.keep_audio = bool(a.wav)
    if a.shots:
        a.shots.mkdir(parents=True, exist_ok=True)
    n = 0
    for frames, buttons in script:
        for _ in range(frames):
            r.run(buttons)
            n += 1
            if a.shots and a.every and n % a.every == 0 and r.frame:
                r.frame.save(a.shots / f"f{n:05d}.png")
    if a.shots and r.frame:
        r.frame.save(a.shots / "last.png")
    if a.wav:
        import wave
        w = wave.open(str(a.wav), "wb")
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(44100)
        w.writeframes(bytes(r.audio))
        w.close()
    print(f"ran {n} frames", r.frame.size if r.frame else "no video")


if __name__ == "__main__":
    main()
