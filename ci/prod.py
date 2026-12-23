"""Render production sprites: idle / mag / lhand per weapon, crop, write rects."""
import json, subprocess, sys, re
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
RES = int(sys.argv[1]) if len(sys.argv) > 1 else 720
SAMP = int(sys.argv[2]) if len(sys.argv) > 2 else 32
OUT = '/home/claude/assets-src/prod'
import os; os.makedirs(OUT, exist_ok=True)
cfg = json.load(open('/home/claude/assets-src/hands.json'))
cfg['_global']['pad'] = 0.7
json.dump(cfg, open('/home/claude/assets-src/hands_prod.json', 'w'))
jobs = []
for w in ['pistol', 'rifle', 'shotgun', 'sniper']:
    jobs.append((w, 'idle', []))
    if w in ('rifle', 'sniper'):
        jobs.append((w, 'nomag', ['L:nomag']))
    if w != 'shotgun':
        jobs.append((w, 'mag', ['L:mag']))
    jobs.append((w, 'lhand', ['L:lhand']))
    jobs.append((w, 'lhandE', ['L:lhandE']))
def run(j):
    w, name, extra = j
    out = f'{OUT}/{w}_{name}.png'
    r = subprocess.run(['python3', 'hand_render.py', 'hands_prod.json', w, out, str(RES), str(SAMP), 'idle'] + extra, capture_output=True, text=True, cwd='/home/claude/assets-src')
    info = dict(re.findall(r'^(MUZZLE|MAGWELL|PIVOT) (.*)$', r.stdout, re.M))
    return w, name, out, info
meta = {}
with ThreadPoolExecutor(2) as ex:
    for w, name, out, info in ex.map(run, jobs):
        im = Image.open(out)
        W, H = im.size
        H0 = RES
        bb = im.getbbox()
        im.crop(bb).save(f'{OUT}/{w}_{name}_c.png')
        m = meta.setdefault(w, {})
        m[name] = [round(bb[0] / W, 4), round(bb[1] / H0, 4), round((bb[2] - bb[0]) / W, 4), round((bb[3] - bb[1]) / H0, 4)]
        for k, v in info.items():
            m[k.lower()] = [float(x) for x in v.split()]
        print(w, name, m[name], info, flush=True)
json.dump(meta, open(f'{OUT}/meta.json', 'w'), indent=1)
