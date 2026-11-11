"""Contact sheet of screenshots: uv run tools/md/sheet.py DIR OUT.png [cols]"""
import sys
from pathlib import Path
from PIL import Image
d = Path(sys.argv[1]); out = sys.argv[2]; cols = int(sys.argv[3]) if len(sys.argv) > 3 else 4
files = sorted(p for p in d.glob("f*.png"))
ims = [Image.open(p) for p in files]
w, h = ims[0].size
rows = (len(ims) + cols - 1) // cols
sheet = Image.new("RGB", (cols * w, rows * h))
for i, im in enumerate(ims):
    sheet.paste(im, ((i % cols) * w, (i // cols) * h))
sheet.save(out)
print(out, [p.stem for p in files])
