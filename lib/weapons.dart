import 'package:flutter/material.dart';

/// Where a shot landed on a player. Damage = weapon damage x multiplier.
enum HitZone { head, body, arms, legs }

extension HitZoneInfo on HitZone {
  double get multiplier => switch (this) {
        HitZone.head => 2.0,
        HitZone.body => 1.0,
        HitZone.arms => 0.75,
        HitZone.legs => 0.6,
      };
  String get label => switch (this) {
        HitZone.head => 'HEADSHOT',
        HitZone.body => 'BODY',
        HitZone.arms => 'ARM',
        HitZone.legs => 'LEG',
      };
}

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
  final bool boltAction;
  final double adsZoom;

  // sprite layout inside a 16:9 frame (from the Blender render)
  final double left, top, width, height;
  final double muzzleX, muzzleY; // fraction of the sprite
  final Offset ejectPort; // fraction of the sprite
  final double flashSize; // fraction of frame width
  final double recoilKick;
  final double recoilRot;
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
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.muzzleX,
    required this.muzzleY,
    required this.ejectPort,
    required this.flashSize,
    required this.recoilKick,
    required this.recoilRot,
    required this.recoilMs,
    this.auto = false,
    this.closeRange = false,
    this.boltAction = false,
    this.adsZoom = 1.6,
    this.shotgunShell = false,
  });

  String get sprite => 'assets/weapons/$id.png';
}

const weapons = <Weapon>[
  Weapon(
    id: 'pistol', name: 'אקדח', code: 'P-17', damage: 20, fireMs: 230, mag: 15, reserve: 60, reloadMs: 1300,
    left: 0.4766, top: 0.5069, width: 0.2055, height: 0.4931, muzzleX: 0.1535, muzzleY: 0.0944,
    ejectPort: Offset(0.6, 0.15), flashSize: 0.035,
    recoilKick: 0.05, recoilRot: 0.12, recoilMs: 150, adsZoom: 1.4,
  ),
  Weapon(
    id: 'rifle', name: 'רובה סער', code: 'M4', damage: 14, fireMs: 105, mag: 30, reserve: 120, reloadMs: 2100,
    left: 0.0719, top: 0.4889, width: 0.6094, height: 0.5111, muzzleX: 0.6802, muzzleY: 0.1145,
    ejectPort: Offset(0.85, 0.35), flashSize: 0.035,
    recoilKick: 0.022, recoilRot: 0.035, recoilMs: 95, auto: true, adsZoom: 1.8,
  ),
  Weapon(
    id: 'shotgun', name: 'שוטגן', code: 'R-870', damage: 55, fireMs: 950, mag: 6, reserve: 24, reloadMs: 2600,
    left: 0.1211, top: 0.5042, width: 0.5461, height: 0.4958, muzzleX: 0.6631, muzzleY: 0.0301,
    ejectPort: Offset(0.85, 0.3), flashSize: 0.055,
    recoilKick: 0.06, recoilRot: 0.11, recoilMs: 380, closeRange: true, adsZoom: 1.3, shotgunShell: true,
  ),
  Weapon(
    id: 'sniper', name: 'צלף', code: 'AWR', damage: 100, fireMs: 1500, mag: 5, reserve: 20, reloadMs: 2900,
    left: 0.1305, top: 0.5028, width: 0.525, height: 0.4972, muzzleX: 0.658, muzzleY: 0.0274,
    ejectPort: Offset(0.85, 0.3), flashSize: 0.045,
    recoilKick: 0.05, recoilRot: 0.12, recoilMs: 480, adsZoom: 4.0, boltAction: true,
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
