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
    idle: VmLayer('assets/vm/pistol_idle.png', Rect.fromLTWH(0.5225, 0.3844, 0.4775, 1.3156)),
    lhand: VmLayer('assets/vm/pistol_lhand.png', Rect.fromLTWH(0.5088, 0.7922, 0.4481, 0.9078)),
    lhandE: VmLayer('assets/vm/pistol_lhandE.png', Rect.fromLTWH(0.5088, 0.7922, 0.4481, 0.9078)),
    mag: VmLayer('assets/vm/pistol_mag.png', Rect.fromLTWH(0.5906, 0.6733, 0.0762, 0.3089)),
    muzzle: Offset(0.5489, 0.4402),
    magwell: Offset(0.6271, 0.9412),
    pivot: Offset(0.6147, 0.747),
    reloadShift: Offset(0.05, 0.2),
    reloadCant: 0.32,
  ),
  'rifle': Viewmodel(
    idle: VmLayer('assets/vm/rifle_idle.png', Rect.fromLTWH(0.5181, 0.2522, 0.4819, 1.4478)),
    lhand: VmLayer('assets/vm/rifle_lhand.png', Rect.fromLTWH(0.5231, 0.6889, 0.29, 1.0111)),
    lhandE: VmLayer('assets/vm/rifle_lhandE.png', Rect.fromLTWH(0.5231, 0.8611, 0.29, 0.8389)),
    nomag: VmLayer('assets/vm/rifle_nomag.png', Rect.fromLTWH(0.5181, 0.2522, 0.4819, 1.4478)),
    mag: VmLayer('assets/vm/rifle_mag.png', Rect.fromLTWH(0.5694, 0.6844, 0.0712, 0.3356)),
    muzzle: Offset(0.528, 0.4255),
    magwell: Offset(0.619, 0.7446),
    pivot: Offset(0.6449, 0.677),
    reloadShift: Offset(0.07, 0.2),
    reloadCant: 0.28,
  ),
  'shotgun': Viewmodel(
    idle: VmLayer('assets/vm/shotgun_idle.png', Rect.fromLTWH(0.5094, 0.4411, 0.4906, 1.2589)),
    lhand: VmLayer('assets/vm/shotgun_lhand.png', Rect.fromLTWH(0.5563, 0.72, 0.3556, 0.98)),
    lhandE: VmLayer('assets/vm/shotgun_lhandE.png', Rect.fromLTWH(0.5563, 0.72, 0.3556, 0.98)),
    muzzle: Offset(0.5185, 0.4677),
    magwell: Offset(0.6406, 0.7289),
    pivot: Offset(0.6737, 0.7191),
    reloadShift: Offset(0.05, 0.18),
    reloadCant: 0.24,
  ),
  'sniper': Viewmodel(
    idle: VmLayer('assets/vm/sniper_idle.png', Rect.fromLTWH(0.5, 0.3544, 0.5, 1.3456)),
    lhand: VmLayer('assets/vm/sniper_lhand.png', Rect.fromLTWH(0.5306, 0.6556, 0.3156, 1.0444)),
    lhandE: VmLayer('assets/vm/sniper_lhandE.png', Rect.fromLTWH(0.5306, 0.6578, 0.3156, 1.0422)),
    nomag: VmLayer('assets/vm/sniper_nomag.png', Rect.fromLTWH(0.5, 0.3544, 0.5, 1.3456)),
    mag: VmLayer('assets/vm/sniper_mag.png', Rect.fromLTWH(0.5731, 0.6133, 0.0594, 0.1756)),
    muzzle: Offset(0.5089, 0.4641),
    magwell: Offset(0.6013, 0.6931),
    pivot: Offset(0.6742, 0.6925),
    reloadShift: Offset(0.05, 0.2),
    reloadCant: 0.26,
  ),
};
