import json
m=json.load(open('/home/claude/assets-src/anim/meta.json'))
out=['// Generated from the Blender renders (ci/hand_render.py + ci/anim_hook.py).',
"// Rects are fractions of the 16:9 render frame (y may run past 1: the arms).",
"import 'package:flutter/material.dart';",'',
'class VmLayer {','  final String asset;','  final Rect r;','  const VmLayer(this.asset, this.r);','}','',
'/// The reload as real 3D animation frames.',
'class ReloadSeq {','  final String dir;','  final int frames;','  final Rect rect;','  const ReloadSeq(this.dir, this.frames, this.rect);',
"  String frame(int i) => '$dir/${i.toString().padLeft(2, '0')}.webp';",'}','',
'class Viewmodel {','  final VmLayer idle;','  final ReloadSeq? reload;','  final Offset muzzle, pivot;',
'  final Offset reloadShift;','  final double reloadCant;',
'  const Viewmodel({required this.idle, this.reload, required this.muzzle, required this.pivot, this.reloadShift = Offset.zero, this.reloadCant = 0});','}','',
'const viewmodels = <String, Viewmodel>{']
for w in ['pistol','rifle','shotgun','sniper']:
    d=m[w]; r=d['rect']
    R=f"Rect.fromLTWH({r[0]}, {r[1]}, {r[2]}, {r[3]})"
    out+= [f"  '{w}': Viewmodel(",
           f"    idle: VmLayer('assets/anim/{w}/00.webp', {R}),",
           f"    reload: ReloadSeq('assets/anim/{w}', {d['n']}, {R}),",
           f"    muzzle: Offset({d['muzzle'][0]}, {d['muzzle'][1]}),",
           f"    pivot: Offset({d['pivot'][0]}, {d['pivot'][1]}),", "  ),"]
out.append('};')
open('/home/claude/laser-arena/lib/viewmodel_data.dart','w').write('\n'.join(out)+'\n')
