import json, os, subprocess, glob, sys
from PIL import Image
RES = int(sys.argv[1]); SAMP = int(sys.argv[2]); NF = sys.argv[3]
cfg = json.load(open('/home/claude/assets-src/hands.json')); cfg['_global']['pad'] = 0.7
json.dump(cfg, open('/home/claude/assets-src/hands_anim.json', 'w'))
meta = {}
for w in ['pistol', 'rifle', 'shotgun', 'sniper']:
    od = f'/home/claude/assets-src/anim/{w}'; os.makedirs(od, exist_ok=True)
    for f in glob.glob(od + '/*'): os.remove(f)
    env = dict(os.environ, OUTDIR=od, NF=NF)
    r = subprocess.run(['python3', 'hand_render.py', 'hands_anim.json', w, od + '/x.png', str(RES), str(SAMP), 'idle', 'L:anim'], cwd='/home/claude/assets-src', env=env, capture_output=True, text=True)
    info = dict(l.split(' ', 1) for l in r.stdout.splitlines() if l.startswith(('MUZZLE', 'PIVOT', 'MAGWELL')))
    frames = sorted(glob.glob(od + '/f_*.png'))
    ims = [Image.open(f) for f in frames]
    W, H = ims[0].size
    bbs = [im.getbbox() for im in ims if im.getbbox()]
    bb = (min(b[0] for b in bbs), min(b[1] for b in bbs), max(b[2] for b in bbs), max(b[3] for b in bbs))
    out = f'/home/claude/laser-arena/assets/anim/{w}'; os.makedirs(out, exist_ok=True)
    for f in glob.glob(out + '/*'): os.remove(f)
    for i, im in enumerate(ims):
        im.crop(bb).save(f'{out}/{i:02d}.webp', 'WEBP', quality=88, method=4)
    meta[w] = {'rect': [round(bb[0] / W, 4), round(bb[1] / RES, 4), round((bb[2] - bb[0]) / W, 4), round((bb[3] - bb[1]) / RES, 4)], 'n': len(ims),
               **{k.lower(): [float(x) for x in v.split()] for k, v in info.items()}}
    print(w, meta[w], flush=True)
json.dump(meta, open('/home/claude/assets-src/anim/meta.json', 'w'), indent=1)
