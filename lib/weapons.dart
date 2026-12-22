import 'package:flutter/material.dart';

class Weapon {
  final String id;
  final String name;
  final int damage;
  final int fireMs;
  final int mag;
  final int reloadMs;
  final bool auto;
  final bool closeRange;
  final bool scope;
  final Color glow;

  const Weapon({
    required this.id,
    required this.name,
    required this.damage,
    required this.fireMs,
    required this.mag,
    required this.reloadMs,
    required this.glow,
    this.auto = false,
    this.closeRange = false,
    this.scope = false,
  });
}

const weapons = <Weapon>[
  Weapon(id: 'pistol', name: 'אקדח', damage: 20, fireMs: 280, mag: 12, reloadMs: 1200, glow: Color(0xFF00E5FF)),
  Weapon(id: 'rifle', name: 'רובה', damage: 12, fireMs: 110, mag: 30, reloadMs: 2000, glow: Color(0xFF00E5FF), auto: true),
  Weapon(id: 'shotgun', name: 'שוטגן', damage: 50, fireMs: 850, mag: 6, reloadMs: 2400, glow: Color(0xFFFFB02E), closeRange: true),
  Weapon(id: 'sniper', name: 'צלף', damage: 95, fireMs: 1400, mag: 5, reloadMs: 2600, glow: Color(0xFF3CFF8F), scope: true),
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
