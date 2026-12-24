import 'package:flutter/material.dart';

import 'i18n.dart';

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
        HitZone.head => t('headshot'),
        HitZone.body => t('body'),
        HitZone.arms => t('arm'),
        HitZone.legs => t('leg'),
      };
}

class Weapon {
  final String id;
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
  final double scopeZoom; // the big scope; 0: this gun has none

  // sprite layout inside a 16:9 frame (from the Blender render)
  final double left, top, width, height;
  final double muzzleX, muzzleY; // fraction of the sprite
  final Offset ejectPort; // fraction of the sprite
  final double flashSize; // fraction of frame width
  final double recoilKick;
  final double recoilRot;
  final int recoilMs;
  final bool shotgunShell;
  final double headMult; // headshot multiplier for this weapon
  final double range; // 0..1, for the loadout screen
  final double hipSpread; // px radius when firing from the hip
  final double adsSpread; // px radius when aiming
  final int pellets;
  final int? baseMag; // rounds the damage is worked out from, when a rare gun holds more
  final String? skin; // the finish of a rare gun

  const Weapon({
    required this.id,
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
    this.scopeZoom = 0,
    this.shotgunShell = false,
    this.headMult = 2.0,
    this.range = 0.6,
    this.hipSpread = 10,
    this.adsSpread = 2,
    this.pellets = 1,
    this.baseMag,
    this.skin,
  });

  /// A rare version of this gun.
  Weapon copy({required String skin, required String code, required int mag, required int reloadMs, required double hipSpread, required double adsSpread}) => Weapon(
        id: id, code: code, damage: damage, fireMs: fireMs, mag: mag, reserve: reserve, reloadMs: reloadMs,
        left: left, top: top, width: width, height: height, muzzleX: muzzleX, muzzleY: muzzleY,
        ejectPort: ejectPort, flashSize: flashSize, recoilKick: recoilKick, recoilRot: recoilRot, recoilMs: recoilMs,
        auto: auto, closeRange: closeRange, boltAction: boltAction, adsZoom: adsZoom, scopeZoom: scopeZoom,
        shotgunShell: shotgunShell, headMult: headMult, range: range, hipSpread: hipSpread, adsSpread: adsSpread,
        pellets: pellets, baseMag: this.mag, skin: skin,
      );

  /// Which pictures to draw.
  String get art => skin ?? id;

  String get name => t(skin == null ? 'w_$id' : 'sig_$skin');
  String get desc => t(skin == null ? 'd_$id' : 'sd_$skin');
  String get sprite => 'assets/weapons/$id.png';
  String get thumb => 'assets/weapons/thumb_$art.png';

  /// Damage for a hit on [zone].
  int damageFor(HitZone zone) => (damage * (zone == HitZone.head ? headMult : zone.multiplier)).round();
  int get shotDamage => damage * pellets;
  double get roundsPerMinute => 60000 / fireMs;
}

const weapons = <Weapon>[
  Weapon(
    id: 'rifle', code: 'M4', damage: 9, fireMs: 115, mag: 30, reserve: 150, reloadMs: 2600,
    left: 0.5422, top: 0.5014, width: 0.1734, height: 0.4986, muzzleX: 0.0531, muzzleY: 0.1482,
    ejectPort: Offset(0.75, 0.35), flashSize: 0.03,
    recoilKick: 0.02, recoilRot: 0.03, recoilMs: 90, auto: true, adsZoom: 1.6, scopeZoom: 4,
    headMult: 1.8, range: 0.7, hipSpread: 14, adsSpread: 3,
  ),
  Weapon(
    id: 'pistol', code: 'P-17', damage: 16, fireMs: 250, mag: 15, reserve: 60, reloadMs: 1900,
    left: 0.5312, top: 0.5819, width: 0.1250, height: 0.4181, muzzleX: 0.2212, muzzleY: 0.1142,
    ejectPort: Offset(0.7, 0.2), flashSize: 0.03,
    recoilKick: 0.04, recoilRot: 0.1, recoilMs: 150, adsZoom: 1.4,
    headMult: 2.0, range: 0.5, hipSpread: 9, adsSpread: 2,
  ),
  Weapon(
    id: 'shotgun', code: 'R-870', damage: 12, fireMs: 950, mag: 6, reserve: 24, reloadMs: 3300,
    left: 0.5359, top: 0.5583, width: 0.1172, height: 0.4417, muzzleX: 0.0867, muzzleY: 0.0362,
    ejectPort: Offset(0.75, 0.3), flashSize: 0.05,
    recoilKick: 0.06, recoilRot: 0.11, recoilMs: 380, closeRange: true, adsZoom: 1.3, shotgunShell: true,
    headMult: 2.5, range: 0.25, pellets: 8, hipSpread: 60, adsSpread: 40,
  ),
  Weapon(
    id: 'sniper', code: 'AWR', damage: 75, fireMs: 1500, mag: 5, reserve: 20, reloadMs: 3200,
    left: 0.5297, top: 0.5569, width: 0.1523, height: 0.4431, muzzleX: 0.0519, muzzleY: 0.0310,
    ejectPort: Offset(0.75, 0.3), flashSize: 0.04,
    recoilKick: 0.05, recoilRot: 0.12, recoilMs: 480, adsZoom: 1.8, scopeZoom: 7, boltAction: true,
    headMult: 2.0, range: 1.0, hipSpread: 40, adsSpread: 0.5,
  ),
];

/// Shirt colors players pick so a hit can be matched to the right player.
class ShirtColor {
  final String key;
  final Color color;
  const ShirtColor(this.key, this.color);
  String get name => t(key);
}

const shirtColors = <ShirtColor>[
  ShirtColor('red', Color(0xFFC8282D)),
  ShirtColor('blue', Color(0xFF2350BE)),
  ShirtColor('green', Color(0xFF289646)),
  ShirtColor('yellow', Color(0xFFE1C828)),
  ShirtColor('orange', Color(0xFFEB781E)),
  ShirtColor('purple', Color(0xFF7832A0)),
  ShirtColor('black', Color(0xFF19191C)),
  ShirtColor('white', Color(0xFFE6E6E6)),
  ShirtColor('gray', Color(0xFF78787D)),
];
