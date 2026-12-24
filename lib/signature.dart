import 'dart:ui';

import 'i18n.dart';
import 'weapons.dart';

/// How a shot looks to everyone in the match.
enum BeamStyle { laser, fire, storm, dark, acid }

/// A rare gun: one of the four, in its own finish, with its own beam, kill
/// effect and sound, and a slight edge that grows with five levels.
class Signature {
  final String id, code, base;
  final Color color;
  final BeamStyle style;
  const Signature(this.id, this.code, this.base, this.color, this.style);

  static const all = [
    Signature('phoenix', 'PHOENIX', 'rifle', Color(0xFFFF6A1A), BeamStyle.fire),
    Signature('storm', 'STORM', 'sniper', Color(0xFF45B4FF), BeamStyle.storm),
    Signature('void', 'VOID', 'pistol', Color(0xFFA04BFF), BeamStyle.dark),
    Signature('venom', 'VENOM', 'shotgun', Color(0xFF8CFF2E), BeamStyle.acid),
  ];
  static const maxLevel = 5;

  static final Map<String, int> prices = {'phoenix': 1800, 'storm': 2000, 'void': 1400, 'venom': 0};

  /// 0 coins: not for sale, only from a season pass.
  bool get forSale => price > 0;

  /// Coins from level 1 to 2, 2 to 3, and so on.
  static List<int> upgrades = [150, 250, 350, 500];

  static void apply(Map m) {
    for (final s in all) {
      if (m[s.id] is num) prices[s.id] = (m[s.id] as num).toInt().clamp(s.id == 'venom' ? 0 : 1, 1000000);
    }
    for (var i = 0; i < upgrades.length; i++) {
      final v = m['up${i + 2}'];
      if (v is num) upgrades[i] = v.toInt().clamp(1, 1000000);
    }
  }

  static Signature? byId(String? id) => all.where((s) => s.id == id).firstOrNull;
  static Signature? byCode(String code) => all.where((s) => s.code == code).firstOrNull;

  int get price => prices[id]!;
  int get weaponIndex => weapons.indexWhere((w) => w.id == base);
  String get title => t('sig_$id');
  String get about => t('sd_$id');

  // the edge: small, and never enough to drop someone with one magazine
  static double reload(int level) => 1 - (.04 + .02 * level);
  static double spread(int level) => 1 - (.05 + .03 * level);
  static int extraRounds(int mag, int level) => (mag * .1 * level / maxLevel).floor();

  Weapon at(int level) {
    final w = weapons[weaponIndex], l = level.clamp(1, maxLevel);
    return w.copy(
      skin: id,
      code: code,
      mag: w.mag + extraRounds(w.mag, l),
      reloadMs: (w.reloadMs * reload(l)).round(),
      hipSpread: w.hipSpread * spread(l),
      adsSpread: w.adsSpread * spread(l),
    );
  }
}
