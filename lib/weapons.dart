import 'package:flutter/material.dart';

class Weapon {
  final String id;
  final String name;
  final String code; // short HUD label
  final int damage;
  final int fireMs;
  final int mag;
  final int reserve;
  final int reloadMs;
  final bool auto;
  final bool closeRange;
  final double adsZoom;

  // sprite layout (from the Blender render, 16:9 frame)
  final double spriteWidth; // fraction of screen width
  final double aspect; // sprite width / height
  final double muzzleY; // muzzle height as fraction of sprite height
  final double flashSize; // flash size relative to sprite height
  final double recoilKick; // how far the gun jumps back
  final double recoilRot; // muzzle climb (radians)
  final int recoilMs;
  final bool shotgunShell;

  const Weapon({
    required this.id,
    required this.name,
    required this.code,
    required this.damage,
    required this.fireMs,
    required this.mag,
    required this.reserve,
    required this.reloadMs,
    required this.spriteWidth,
    required this.aspect,
    required this.muzzleY,
    required this.flashSize,
    required this.recoilKick,
    required this.recoilRot,
    required this.recoilMs,
    this.auto = false,
    this.closeRange = false,
    this.adsZoom = 1.6,
    this.shotgunShell = false,
  });

  String get sprite => 'assets/weapons/$id.png';
}

const weapons = <Weapon>[
  Weapon(
    id: 'pistol', name: 'אקדח', code: 'P-17', damage: 20, fireMs: 230, mag: 15, reserve: 60, reloadMs: 1300,
    spriteWidth: 0.382, aspect: 1.6747, muzzleY: 0.2507, flashSize: 0.75,
    recoilKick: 0.06, recoilRot: 0.10, recoilMs: 150, adsZoom: 1.4,
  ),
  Weapon(
    id: 'rifle', name: 'רובה סער', code: 'M4', damage: 14, fireMs: 105, mag: 30, reserve: 120, reloadMs: 2100,
    spriteWidth: 0.4391, aspect: 1.9582, muzzleY: 0.2305, flashSize: 0.7,
    recoilKick: 0.035, recoilRot: 0.045, recoilMs: 95, auto: true, adsZoom: 1.8,
  ),
  Weapon(
    id: 'shotgun', name: 'שוטגן', code: 'R-870', damage: 55, fireMs: 900, mag: 6, reserve: 24, reloadMs: 2600,
    spriteWidth: 0.4461, aspect: 2.0839, muzzleY: 0.0633, flashSize: 1.15,
    recoilKick: 0.09, recoilRot: 0.16, recoilMs: 380, closeRange: true, adsZoom: 1.3, shotgunShell: true,
  ),
  Weapon(
    id: 'sniper', name: 'צלף', code: 'AWR', damage: 100, fireMs: 1500, mag: 5, reserve: 20, reloadMs: 2900,
    spriteWidth: 0.4555, aspect: 2.0601, muzzleY: 0.1413, flashSize: 1.1,
    recoilKick: 0.08, recoilRot: 0.2, recoilMs: 480, adsZoom: 4.0,
  ),
];

/// Shirt colors players pick so a hit can be matched to the right player.
class ShirtColor {
  final String name;
  final Color color;
  const ShirtColor(this.name, this.color);
}

const shirtColors = <ShirtColor>[
  ShirtColor('אדום', Color(0xFFC8282D)),
  ShirtColor('כחול', Color(0xFF2350BE)),
  ShirtColor('ירוק', Color(0xFF289646)),
  ShirtColor('צהוב', Color(0xFFE1C828)),
  ShirtColor('כתום', Color(0xFFEB781E)),
  ShirtColor('סגול', Color(0xFF7832A0)),
  ShirtColor('שחור', Color(0xFF19191C)),
  ShirtColor('לבן', Color(0xFFE6E6E6)),
  ShirtColor('אפור', Color(0xFF78787D)),
];
