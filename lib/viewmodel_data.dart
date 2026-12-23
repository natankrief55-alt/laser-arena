// Generated from the Blender renders (ci/hand_render.py). Rects are fractions of the
// 16:9 render frame: x by its width, y by its height (y can run past 1: the arms).
import 'package:flutter/material.dart';

class VmLayer {
  final String asset;
  final Rect r;
  const VmLayer(this.asset, this.r);
}

class Viewmodel {
  final VmLayer idle, lhand, lhandE;
  final VmLayer? nomag, mag;
  final Offset muzzle, magwell, pivot;
  final Offset reloadShift; // how far the gun is raised/moved left for the reload (fractions of the frame)
  final double reloadCant; // radians, clockwise
  const Viewmodel({required this.idle, required this.lhand, required this.lhandE, this.nomag, this.mag, required this.muzzle, required this.magwell, required this.pivot, required this.reloadShift, required this.reloadCant});
}

const viewmodels = <String, Viewmodel>{
  'pistol': Viewmodel(
    idle: VmLayer('assets/vm/pistol_idle.png', Rect.fromLTWH(0.5227, 0.3847, 0.4773, 1.3153)),
    lhand: VmLayer('assets/vm/pistol_lhand.png', Rect.fromLTWH(0.5086, 0.7917, 0.4477, 0.9083)),
    lhandE: VmLayer('assets/vm/pistol_lhandE.png', Rect.fromLTWH(0.5086, 0.7917, 0.4477, 0.9083)),
    mag: VmLayer('assets/vm/pistol_mag.png', Rect.fromLTWH(0.5906, 0.6736, 0.0766, 0.3083)),
    muzzle: Offset(0.5489, 0.4402),
    magwell: Offset(0.6271, 0.9412),
    pivot: Offset(0.6147, 0.747),
    reloadShift: Offset(0.05, 0.2),
    reloadCant: 0.32,
  ),
  'rifle': Viewmodel(
    idle: VmLayer('assets/vm/rifle_idle.png', Rect.fromLTWH(0.518, 0.2528, 0.482, 1.4472)),
    lhand: VmLayer('assets/vm/rifle_lhand.png', Rect.fromLTWH(0.5234, 0.6889, 0.2898, 1.0111)),
    lhandE: VmLayer('assets/vm/rifle_lhandE.png', Rect.fromLTWH(0.5234, 0.8611, 0.2898, 0.8389)),
    nomag: VmLayer('assets/vm/rifle_nomag.png', Rect.fromLTWH(0.518, 0.2528, 0.482, 1.4472)),
    mag: VmLayer('assets/vm/rifle_mag.png', Rect.fromLTWH(0.5695, 0.6847, 0.0711, 0.3361)),
    muzzle: Offset(0.528, 0.4255),
    magwell: Offset(0.619, 0.7446),
    pivot: Offset(0.6449, 0.677),
    reloadShift: Offset(0.07, 0.2),
    reloadCant: 0.28,
  ),
  'shotgun': Viewmodel(
    idle: VmLayer('assets/vm/shotgun_idle.png', Rect.fromLTWH(0.5094, 0.4403, 0.4906, 1.2597)),
    lhand: VmLayer('assets/vm/shotgun_lhand.png', Rect.fromLTWH(0.5563, 0.7208, 0.3555, 0.9792)),
    lhandE: VmLayer('assets/vm/shotgun_lhandE.png', Rect.fromLTWH(0.5563, 0.7208, 0.3555, 0.9792)),
    muzzle: Offset(0.5185, 0.4677),
    magwell: Offset(0.6406, 0.7289),
    pivot: Offset(0.6737, 0.7191),
    reloadShift: Offset(0.05, 0.18),
    reloadCant: 0.24,
  ),
  'sniper': Viewmodel(
    idle: VmLayer('assets/vm/sniper_idle.png', Rect.fromLTWH(0.5, 0.3542, 0.5, 1.3458)),
    lhand: VmLayer('assets/vm/sniper_lhand.png', Rect.fromLTWH(0.5305, 0.6542, 0.3164, 1.0458)),
    lhandE: VmLayer('assets/vm/sniper_lhandE.png', Rect.fromLTWH(0.5305, 0.6569, 0.3164, 1.0431)),
    nomag: VmLayer('assets/vm/sniper_nomag.png', Rect.fromLTWH(0.5, 0.3542, 0.5, 1.3458)),
    mag: VmLayer('assets/vm/sniper_mag.png', Rect.fromLTWH(0.5734, 0.6139, 0.0586, 0.175)),
    muzzle: Offset(0.5089, 0.4641),
    magwell: Offset(0.6013, 0.6931),
    pivot: Offset(0.6742, 0.6925),
    reloadShift: Offset(0.05, 0.2),
    reloadCant: 0.26,
  ),
};
