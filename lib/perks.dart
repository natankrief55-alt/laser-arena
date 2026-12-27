import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hud.dart';
import 'i18n.dart';
import 'ui.dart';

/// Survival: what the player gets stronger in between the waves. It lasts
/// until the run is over, and the same one can be taken again and again.
enum Perk {
  power('job_clear'),
  heads('job_sniper'),
  armor('job_boss'),
  medic('job_escort'),
  leech('job_timed'),
  plate('job_defend'),
  calm('job_stealth', 4);

  final String pic;
  final int most;
  const Perk(this.pic, [this.most = 99]);

  String get title => t('pk_$name');
  String get text => t('pk_${name}_d');
}

class Perks {
  final Map<Perk, int> _have = {};
  int of(Perk p) => _have[p] ?? 0;
  int get total => _have.values.fold(0, (a, n) => a + n);
  void take(Perk p) => _have[p] = of(p) + 1;

  /// Times the damage of a shot.
  double damage(bool head) => (1 + .20 * of(Perk.power)) * (head ? 1 + .30 * of(Perk.heads) : 1);

  /// The part of an enemy hit that still hurts.
  double get taken => math.pow(.90, of(Perk.armor)).toDouble();
  double get perKill => 8.0 * of(Perk.leech); // health back
  double get perWave => 40.0 * of(Perk.medic);
  double get plate => .10 * of(Perk.plate); // armour at the start of a wave, part of full health
  double get calm => 1 + .10 * of(Perk.calm); // enemies aim this much longer

  /// After these waves the player chooses.
  static bool after(int wave) => wave > 0 && const {0, 2, 4}.contains(wave % 5);

  /// Three different ones.
  List<Perk> offer(math.Random rng) => (Perk.values.where((p) => of(p) < p.most).toList()..shuffle(rng)).take(3).toList();
}

/// Three cards, one tap. The fight waits.
class PerkPicker extends StatelessWidget {
  final int wave;
  final List<Perk> offer;
  final Perks have;
  final String? note; // what else the wave brought
  final void Function(Perk p) onPick;
  const PerkPicker({super.key, required this.wave, required this.offer, required this.have, required this.onPick, this.note});

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: Lang.direction,
        child: Container(
          color: const Color(0xD90A0D11),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 40),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(t('pk_done', [wave]), style: title(36 * Lang.k))),
            FittedBox(fit: BoxFit.scaleDown, child: Text(note ?? t('pk_pick'), style: rubik(14, color: note == null ? Colors.white70 : kHudGold, w: FontWeight.w400))),
            const SizedBox(height: 12),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720, maxHeight: 250),
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, p) in offer.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: _card(p)),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      );

  Widget _card(Perk p) {
    final n = have.of(p);
    return Tap(
      onTap: () => onPick(p),
      child: Container(
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(border: Border.all(color: const Color(0x66FFFFFF)), color: const Color(0xFF161B21)),
        child: Stack(fit: StackFit.expand, children: [
          Image.asset('assets/ops/${p.pic}.webp', fit: BoxFit.cover),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x66000000), Color(0xF2000000)], stops: [.2, .5, .85]))),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (n > 0) Text('\u200E×$n', style: teko(22, color: kHudGold)),
              const Spacer(),
              FittedBox(fit: BoxFit.scaleDown, child: Text(p.title, style: title(25 * Lang.k))),
              Text(p.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: rubik(12.5, color: Colors.white70, w: FontWeight.w400).copyWith(height: 1.25)),
            ]),
          ),
        ]),
      ),
    );
  }
}
