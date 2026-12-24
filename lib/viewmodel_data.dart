// Generated from the Blender renders (ci/reload/).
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
  'pistol': Viewmodel(
    idle: VmLayer('assets/anim/pistol/00.webp', Rect.fromLTWH(0.4469, 0.7398, 0.2188, 0.5602)),
    reload: ReloadSeq('assets/anim/pistol', [
      ReloadFrame(0.0, Rect.fromLTWH(0.4469, 0.7398, 0.2188, 0.5602)),
      ReloadFrame(0.0467, Rect.fromLTWH(0.4422, 0.7204, 0.2141, 0.5796)),
      ReloadFrame(0.0767, Rect.fromLTWH(0.4359, 0.6880, 0.2083, 0.6120)),
      ReloadFrame(0.1067, Rect.fromLTWH(0.4224, 0.6630, 0.1984, 0.6370)),
      ReloadFrame(0.1367, Rect.fromLTWH(0.4135, 0.6546, 0.1964, 0.6454)),
      ReloadFrame(0.1667, Rect.fromLTWH(0.2385, 0.6556, 0.3693, 0.6444)),
      ReloadFrame(0.256, Rect.fromLTWH(0.2802, 0.6583, 0.3250, 0.6417)),
      ReloadFrame(0.2973, Rect.fromLTWH(0.3068, 0.6602, 0.2969, 0.6398)),
      ReloadFrame(0.3327, Rect.fromLTWH(0.3094, 0.6565, 0.2969, 0.6435)),
      ReloadFrame(0.3627, Rect.fromLTWH(0.4125, 0.6556, 0.1932, 0.6444)),
      ReloadFrame(0.4227, Rect.fromLTWH(0.4109, 0.6519, 0.1953, 0.6481)),
      ReloadFrame(0.5147, Rect.fromLTWH(0.4094, 0.6500, 0.1958, 0.6500)),
      ReloadFrame(0.5447, Rect.fromLTWH(0.4089, 0.6500, 0.1958, 0.6500)),
      ReloadFrame(0.5747, Rect.fromLTWH(0.3453, 0.6509, 0.2589, 0.6491)),
      ReloadFrame(0.6453, Rect.fromLTWH(0.2786, 0.6546, 0.3250, 0.6454)),
      ReloadFrame(0.6873, Rect.fromLTWH(0.2719, 0.6509, 0.3370, 0.6491)),
      ReloadFrame(0.734, Rect.fromLTWH(0.2578, 0.6602, 0.3438, 0.6398)),
      ReloadFrame(0.7787, Rect.fromLTWH(0.2651, 0.6593, 0.3771, 0.6407)),
      ReloadFrame(0.8193, Rect.fromLTWH(0.3036, 0.6546, 0.4234, 0.6454)),
      ReloadFrame(0.8587, Rect.fromLTWH(0.0891, 0.6704, 0.5214, 0.6296)),
      ReloadFrame(0.892, Rect.fromLTWH(0.0797, 0.6704, 0.5458, 0.6296)),
      ReloadFrame(0.922, Rect.fromLTWH(0.4375, 0.6907, 0.2104, 0.6093)),
      ReloadFrame(0.952, Rect.fromLTWH(0.4427, 0.7222, 0.2146, 0.5778)),
      ReloadFrame(1.0, Rect.fromLTWH(0.4469, 0.7398, 0.2182, 0.5602)),
    ]),
    muzzle: Offset(0.4993, 0.7699),
    pivot: Offset(0.5, 0.9982),
  ),
  'rifle': Viewmodel(
    idle: VmLayer('assets/anim/rifle/00.webp', Rect.fromLTWH(0.3318, 0.5546, 0.2464, 0.7454)),
    reload: ReloadSeq('assets/anim/rifle', [
      ReloadFrame(0.0, Rect.fromLTWH(0.3318, 0.5546, 0.2464, 0.7454)),
      ReloadFrame(0.0447, Rect.fromLTWH(0.3172, 0.5380, 0.2573, 0.7620)),
      ReloadFrame(0.074, Rect.fromLTWH(0.3229, 0.5111, 0.2641, 0.7889)),
      ReloadFrame(0.1027, Rect.fromLTWH(0.3453, 0.4898, 0.2604, 0.8102)),
      ReloadFrame(0.1313, Rect.fromLTWH(0.3578, 0.4815, 0.2625, 0.8185)),
      ReloadFrame(0.172, Rect.fromLTWH(0.3344, 0.4815, 0.2875, 0.8185)),
      ReloadFrame(0.2693, Rect.fromLTWH(0.3286, 0.4815, 0.2906, 0.8185)),
      ReloadFrame(0.314, Rect.fromLTWH(0.3177, 0.4824, 0.3000, 0.8176)),
      ReloadFrame(0.3427, Rect.fromLTWH(0.2682, 0.4815, 0.3479, 0.8185)),
      ReloadFrame(0.3713, Rect.fromLTWH(0.3901, 0.4806, 0.2250, 0.8194)),
      ReloadFrame(0.4553, Rect.fromLTWH(0.3875, 0.4778, 0.2255, 0.8222)),
      ReloadFrame(0.5173, Rect.fromLTWH(0.3859, 0.4778, 0.2271, 0.8222)),
      ReloadFrame(0.546, Rect.fromLTWH(0.2490, 0.4778, 0.3646, 0.8222)),
      ReloadFrame(0.5753, Rect.fromLTWH(0.3208, 0.4787, 0.2938, 0.8213)),
      ReloadFrame(0.644, Rect.fromLTWH(0.3229, 0.4806, 0.2943, 0.8194)),
      ReloadFrame(0.684, Rect.fromLTWH(0.3245, 0.4870, 0.2953, 0.8130)),
      ReloadFrame(0.728, Rect.fromLTWH(0.2938, 0.4833, 0.3255, 0.8167)),
      ReloadFrame(0.7813, Rect.fromLTWH(0.2667, 0.4833, 0.3542, 0.8167)),
      ReloadFrame(0.8233, Rect.fromLTWH(0.3359, 0.5000, 0.2854, 0.8000)),
      ReloadFrame(0.8673, Rect.fromLTWH(0.3682, 0.4796, 0.2484, 0.8204)),
      ReloadFrame(0.8967, Rect.fromLTWH(0.3615, 0.4935, 0.2411, 0.8065)),
      ReloadFrame(0.9253, Rect.fromLTWH(0.3036, 0.5157, 0.2802, 0.7843)),
      ReloadFrame(0.954, Rect.fromLTWH(0.3141, 0.5398, 0.2609, 0.7602)),
      ReloadFrame(1.0, Rect.fromLTWH(0.3312, 0.5546, 0.2474, 0.7454)),
    ]),
    muzzle: Offset(0.4994, 0.5934),
    pivot: Offset(0.5, 1.0288),
  ),
  'shotgun': Viewmodel(
    idle: VmLayer('assets/anim/shotgun/00.webp', Rect.fromLTWH(0.3729, 0.5398, 0.2000, 0.7602)),
    reload: ReloadSeq('assets/anim/shotgun', [
      ReloadFrame(0.0, Rect.fromLTWH(0.3729, 0.5398, 0.2000, 0.7602)),
      ReloadFrame(0.0433, Rect.fromLTWH(0.3667, 0.5111, 0.2010, 0.7889)),
      ReloadFrame(0.076, Rect.fromLTWH(0.3901, 0.4750, 0.1885, 0.8250)),
      ReloadFrame(0.1093, Rect.fromLTWH(0.3594, 0.4639, 0.2161, 0.8361)),
      ReloadFrame(0.1773, Rect.fromLTWH(0.3510, 0.4648, 0.2094, 0.8352)),
      ReloadFrame(0.2267, Rect.fromLTWH(0.3120, 0.4648, 0.2484, 0.8352)),
      ReloadFrame(0.2593, Rect.fromLTWH(0.4531, 0.4657, 0.1062, 0.8343)),
      ReloadFrame(0.3073, Rect.fromLTWH(0.4526, 0.4657, 0.1062, 0.8343)),
      ReloadFrame(0.3407, Rect.fromLTWH(0.3120, 0.4648, 0.2458, 0.8352)),
      ReloadFrame(0.404, Rect.fromLTWH(0.3474, 0.4639, 0.2208, 0.8361)),
      ReloadFrame(0.452, Rect.fromLTWH(0.2734, 0.4611, 0.2823, 0.8389)),
      ReloadFrame(0.4907, Rect.fromLTWH(0.3875, 0.4620, 0.1677, 0.8380)),
      ReloadFrame(0.5333, Rect.fromLTWH(0.3021, 0.4630, 0.2531, 0.8370)),
      ReloadFrame(0.5787, Rect.fromLTWH(0.3281, 0.4630, 0.2276, 0.8370)),
      ReloadFrame(0.6387, Rect.fromLTWH(0.3229, 0.4694, 0.2516, 0.8306)),
      ReloadFrame(0.678, Rect.fromLTWH(0.4500, 0.4648, 0.1078, 0.8352)),
      ReloadFrame(0.7193, Rect.fromLTWH(0.4510, 0.4657, 0.1073, 0.8343)),
      ReloadFrame(0.752, Rect.fromLTWH(0.3109, 0.4815, 0.2396, 0.8185)),
      ReloadFrame(0.8013, Rect.fromLTWH(0.3849, 0.4972, 0.1714, 0.8028)),
      ReloadFrame(0.8387, Rect.fromLTWH(0.3958, 0.5083, 0.1609, 0.7917)),
      ReloadFrame(0.8807, Rect.fromLTWH(0.3802, 0.4907, 0.1776, 0.8093)),
      ReloadFrame(0.916, Rect.fromLTWH(0.3510, 0.5056, 0.2109, 0.7944)),
      ReloadFrame(0.9487, Rect.fromLTWH(0.3552, 0.5259, 0.2130, 0.7741)),
      ReloadFrame(1.0, Rect.fromLTWH(0.3724, 0.5417, 0.2005, 0.7583)),
    ]),
    muzzle: Offset(0.5, 0.5531),
    pivot: Offset(0.5, 1.0351),
  ),
  'sniper': Viewmodel(
    idle: VmLayer('assets/anim/sniper/00.webp', Rect.fromLTWH(0.3885, 0.6083, 0.1740, 0.6917)),
    reload: ReloadSeq('assets/anim/sniper', [
      ReloadFrame(0.0, Rect.fromLTWH(0.3885, 0.6083, 0.1740, 0.6917)),
      ReloadFrame(0.0473, Rect.fromLTWH(0.3786, 0.5843, 0.1792, 0.7157)),
      ReloadFrame(0.0787, Rect.fromLTWH(0.3766, 0.5444, 0.1766, 0.7556)),
      ReloadFrame(0.1093, Rect.fromLTWH(0.3901, 0.5130, 0.1589, 0.7870)),
      ReloadFrame(0.1407, Rect.fromLTWH(0.3536, 0.5019, 0.1969, 0.7981)),
      ReloadFrame(0.2033, Rect.fromLTWH(0.3552, 0.5028, 0.1953, 0.7972)),
      ReloadFrame(0.2807, Rect.fromLTWH(0.4167, 0.5000, 0.1339, 0.8000)),
      ReloadFrame(0.3267, Rect.fromLTWH(0.3448, 0.5028, 0.2047, 0.7972)),
      ReloadFrame(0.358, Rect.fromLTWH(0.4458, 0.5028, 0.1031, 0.7972)),
      ReloadFrame(0.396, Rect.fromLTWH(0.4448, 0.5019, 0.1036, 0.7981)),
      ReloadFrame(0.5093, Rect.fromLTWH(0.4427, 0.5009, 0.1042, 0.7991)),
      ReloadFrame(0.5407, Rect.fromLTWH(0.4427, 0.5000, 0.1042, 0.8000)),
      ReloadFrame(0.5713, Rect.fromLTWH(0.3453, 0.5009, 0.2016, 0.7991)),
      ReloadFrame(0.6427, Rect.fromLTWH(0.3859, 0.5028, 0.1615, 0.7972)),
      ReloadFrame(0.6847, Rect.fromLTWH(0.3552, 0.5111, 0.1927, 0.7889)),
      ReloadFrame(0.722, Rect.fromLTWH(0.3547, 0.5037, 0.2536, 0.7963)),
      ReloadFrame(0.7613, Rect.fromLTWH(0.3552, 0.5028, 0.2880, 0.7972)),
      ReloadFrame(0.7953, Rect.fromLTWH(0.3615, 0.4963, 0.2990, 0.8037)),
      ReloadFrame(0.8267, Rect.fromLTWH(0.3870, 0.5241, 0.2469, 0.7759)),
      ReloadFrame(0.858, Rect.fromLTWH(0.4130, 0.4991, 0.1958, 0.8009)),
      ReloadFrame(0.8893, Rect.fromLTWH(0.4057, 0.5176, 0.1682, 0.7824)),
      ReloadFrame(0.9207, Rect.fromLTWH(0.3703, 0.5519, 0.1891, 0.7481)),
      ReloadFrame(0.952, Rect.fromLTWH(0.3740, 0.5870, 0.1839, 0.7130)),
      ReloadFrame(1.0, Rect.fromLTWH(0.3880, 0.6083, 0.1745, 0.6917)),
    ]),
    muzzle: Offset(0.5, 0.6251),
    pivot: Offset(0.5, 1.0869),
  ),
};
