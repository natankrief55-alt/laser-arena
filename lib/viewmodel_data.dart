// Generated from the Blender renders (ci/hand_render.py + ci/anim_hook.py).
// Rects are fractions of the 16:9 render frame (y may run past 1: the arms).
import 'package:flutter/material.dart';

class VmLayer {
  final String asset;
  final Rect r;
  const VmLayer(this.asset, this.r);
}

/// The reload as real 3D animation frames.
class ReloadSeq {
  final String dir;
  final int frames;
  final Rect rect;
  const ReloadSeq(this.dir, this.frames, this.rect);
  String frame(int i) => '$dir/${i.toString().padLeft(2, '0')}.webp';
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
  'pistol': Viewmodel(
    idle: VmLayer('assets/anim/pistol/00.webp', Rect.fromLTWH(0.0, 0.2484, 1.0, 1.4516)),
    reload: ReloadSeq('assets/anim/pistol', 24, Rect.fromLTWH(0.0, 0.2484, 1.0, 1.4516)),
    muzzle: Offset(0.5489, 0.4405),
    pivot: Offset(0.6147, 0.747),
  ),
  'rifle': Viewmodel(
    idle: VmLayer('assets/anim/rifle/00.webp', Rect.fromLTWH(0.0, 0.1766, 1.0, 1.5234)),
    reload: ReloadSeq('assets/anim/rifle', 24, Rect.fromLTWH(0.0, 0.1766, 1.0, 1.5234)),
    muzzle: Offset(0.528, 0.4258),
    pivot: Offset(0.6449, 0.6771),
  ),
  'shotgun': Viewmodel(
    idle: VmLayer('assets/anim/shotgun/00.webp', Rect.fromLTWH(0.0, 0.3344, 1.0, 1.3656)),
    reload: ReloadSeq('assets/anim/shotgun', 24, Rect.fromLTWH(0.0, 0.3344, 1.0, 1.3656)),
    muzzle: Offset(0.5185, 0.4679),
    pivot: Offset(0.6737, 0.7192),
  ),
  'sniper': Viewmodel(
    idle: VmLayer('assets/anim/sniper/00.webp', Rect.fromLTWH(0.0, 0.2266, 1.0, 1.4734)),
    reload: ReloadSeq('assets/anim/sniper', 24, Rect.fromLTWH(0.0, 0.2266, 1.0, 1.4734)),
    muzzle: Offset(0.5089, 0.4644),
    pivot: Offset(0.6742, 0.6926),
  ),
};
