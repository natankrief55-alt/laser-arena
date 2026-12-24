# Crops every frame to its own content, saves webp, writes lib/viewmodel_data.dart.
import bpy, glob, json, os, sys, numpy as np
W, REPO = sys.argv[-2], sys.argv[-1]; out = []
for w in ('pistol', 'rifle', 'shotgun', 'sniper'):
    d = f'{W}/{w}'; o = f'{REPO}/assets/anim/{w}'; fs = sorted(glob.glob(d + '/f_*.png')); times = json.load(open(d + '/times.json'))['times']; assert len(fs) == len(times), (w, len(fs), len(times))
    for f in glob.glob(o + '/*.webp'): os.remove(f)
    info = {l.split()[0]: l.split()[1:] for l in open(f'{W}/{w}.log') if l.startswith(('MUZZLE', 'PIVOT'))}
    rects = []; mem = 0
    for i, f in enumerate(fs):
        im = bpy.data.images.load(f); iw, ih = im.size; p = np.empty(iw * ih * 4, np.float32); im.pixels.foreach_get(p); p = p.reshape(ih, iw, 4)[::-1]
        ys, xs = np.where(p[..., 3] > .012); x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
        c = p[y0:y1, x0:x1]; h, wd = c.shape[:2]; mem += h * wd * 4
        n = bpy.data.images.new('c', wd, h, alpha=True); n.alpha_mode = 'STRAIGHT'; n.pixels.foreach_set(c[::-1].reshape(-1)); n.filepath_raw = f'{o}/{i:02d}.webp'; n.file_format = 'WEBP'; n.save(quality=88)
        H = iw * 9 / 16; rects.append((x0 / iw, y0 / H, wd / iw, h / H)); bpy.data.images.remove(im); bpy.data.images.remove(n)
    R = lambda r: 'Rect.fromLTWH(' + ', '.join(f'{v:.4f}' for v in r) + ')'
    m, pv = info['MUZZLE'], info['PIVOT']
    out.append(f"  '{w}': Viewmodel(\n    idle: VmLayer('assets/anim/{w}/00.webp', {R(rects[0])}),\n    reload: ReloadSeq('assets/anim/{w}', [\n" + ''.join(f'      ReloadFrame({t}, {R(r)}),\n' for t, r in zip(times, rects)) + f"    ]),\n    muzzle: Offset({m[0]}, {m[1]}),\n    pivot: Offset({pv[0]}, {pv[1]}),\n  ),")
    print('PACK', w, len(fs), 'decoded MB', mem // 1000000, 'files KB', sum(os.path.getsize(x) for x in glob.glob(o + '/*.webp')) // 1024)
open(f'{REPO}/lib/viewmodel_data.dart', 'w', encoding='utf-8', newline='\n').write('''// Generated from the Blender renders (ci/reload/).
// Rects are fractions of the 16:9 render frame (y may run past 1: the arms).
import 'package:flutter/material.dart';

class VmLayer {
  final String asset;
  final Rect r;
  const VmLayer(this.asset, this.r);
}

/// One rendered moment: when it starts (0..1 of the reload) and where it sits.
class ReloadFrame {
  final double t;
  final Rect rect;
  const ReloadFrame(this.t, this.rect);
}

/// The reload as real 3D animation frames, denser where the hands move fast.
class ReloadSeq {
  final String dir;
  final List<ReloadFrame> list;
  const ReloadSeq(this.dir, this.list);
  int get frames => list.length;
  String frame(int i) => '$dir/${i.toString().padLeft(2, '0')}.webp';

  /// The frame closest to time [t].
  int at(double t) {
    var i = 0;
    while (i < list.length - 1 && (list[i].t + list[i + 1].t) / 2 <= t) {
      i++;
    }
    return i;
  }
}

class Viewmodel {
  final VmLayer idle;
  final ReloadSeq? reload;
  final Offset muzzle, pivot;
  final Offset reloadShift;
  final double reloadCant;
  const Viewmodel({required this.idle, this.reload, required this.muzzle, required this.pivot, this.reloadShift = Offset.zero, this.reloadCant = 0});
}

const viewmodels = <String, Viewmodel>{
''' + '\n'.join(out) + '\n};\n')
