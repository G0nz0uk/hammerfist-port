"""v2: draw one screen of a level from level.json and its tile atlas, zoomed, with a grid
(lines every 8 map pixels, labels every 16), to read boxes off for v2/*.json.
Usage: python tools/v2/screen_grid.py game OUT_DIR LEVEL SCREEN [x0,y0,x1,y1] [zoom]
Writes OUT_DIR/g<level>_<screen>.png."""
import json, sys
from PIL import Image, ImageDraw
G, OUT, lv, si = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
x0,y0,x1,y1 = [int(v) for v in sys.argv[5].split(',')] if len(sys.argv)>5 else (0,0,320,160)
Z = int(sys.argv[6]) if len(sys.argv)>6 else 3
d = json.load(open(f'{G}/levels/level{lv}/level.json')); cols = d['atlas_columns']; s = d['screens'][si]
a = Image.open(f'{G}/levels/level{lv}/tiles_{s["palette"]}.png').convert('RGB')
img = Image.new('RGB', (320,160))
for r,row in enumerate(s['tiles']):
    for c,t in enumerate(row):
        img.paste(a.crop((t%cols*32, t//cols*32, t%cols*32+32, t//cols*32+32)), (c*32, r*32))
img = img.crop((x0,y0,x1,y1)); W,H = img.size
big = img.resize((W*Z,H*Z), Image.NEAREST)
canvas = Image.new('RGB', (W*Z+30, H*Z+14), (30,0,30)); canvas.paste(big, (30,14))
dr = ImageDraw.Draw(canvas)
for x in range(x0 - x0%8, x1, 8):
    if x < x0: continue
    X = 30+(x-x0)*Z
    dr.line((X,14,X,14+H*Z), fill=(255,0,255) if x%32==0 else (120,0,120))
    if x%16==0: dr.text((X+1,1), str(x), fill=(255,255,0))
for y in range(y0 - y0%8, y1, 8):
    if y < y0: continue
    Y = 14+(y-y0)*Z
    dr.line((30,Y,30+W*Z,Y), fill=(255,0,255) if y%32==0 else (120,0,120))
    if y%16==0: dr.text((1,Y+1), str(y), fill=(255,255,0))
canvas.save(f'{OUT}/g{lv}_{si}.png')
