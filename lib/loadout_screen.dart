import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hud.dart';
import 'weapons.dart';

/// The weapon the player starts each game with.
class Loadout {
  static int selected = 0;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    selected = (p.getInt('weapon') ?? 0).clamp(0, weapons.length - 1);
  }

  static Future<void> save(int i) async {
    selected = i;
    final p = await SharedPreferences.getInstance();
    await p.setInt('weapon', i);
  }
}

const _gold = Color(0xFFF2A900);

class LoadoutScreen extends StatefulWidget {
  const LoadoutScreen({super.key});

  @override
  State<LoadoutScreen> createState() => _LoadoutScreenState();
}

class _LoadoutScreenState extends State<LoadoutScreen> {
  int _i = Loadout.selected;

  @override
  Widget build(BuildContext context) {
    final w = weapons[_i];
    // normalise stats against the best weapon in each category
    final maxBody = weapons.map((x) => x.damageFor(HitZone.body) * x.pellets).reduce((a, b) => a > b ? a : b);
    final maxHead = weapons.map((x) => x.damageFor(HitZone.head) * x.pellets).reduce((a, b) => a > b ? a : b);
    final maxRpm = weapons.map((x) => x.roundsPerMinute).reduce((a, b) => a > b ? a : b);
    final maxMag = weapons.map((x) => x.mag).reduce((a, b) => a > b ? a : b);
    final minReload = weapons.map((x) => x.reloadMs).reduce((a, b) => a < b ? a : b);

    return Scaffold(
      backgroundColor: const Color(0xFF0B0D11),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward, color: kHudWhite)),
                Text('נשקים', style: rubik(24, w: FontWeight.w900)),
                const SizedBox(width: 10),
                Text('LOADOUT', style: teko(22, color: kHudDim, w: FontWeight.w500)),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // weapon list
                    SizedBox(
                      width: 220,
                      child: ListView(
                        children: [
                          for (var i = 0; i < weapons.length; i++)
                            GestureDetector(
                              onTap: () => setState(() => _i = i),
                              child: Container(
                                height: 78,
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: i == _i ? const Color(0x33F2A900) : const Color(0xFF151920),
                                  border: Border(
                                    right: BorderSide(color: i == _i ? _gold : Colors.transparent, width: 3),
                                  ),
                                ),
                                child: Row(children: [
                                  Expanded(child: Image.asset(weapons[i].thumb, fit: BoxFit.contain)),
                                  const SizedBox(width: 8),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(weapons[i].code, style: teko(24, color: i == _i ? _gold : kHudWhite)),
                                      Text(weapons[i].name, style: rubik(12, color: kHudDim, w: FontWeight.w400)),
                                    ],
                                  ),
                                ]),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    // details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Row(children: [
                              Expanded(
                                flex: 5,
                                child: Container(
                                  decoration: const BoxDecoration(
                                    gradient: RadialGradient(colors: [Color(0x33FF7A1A), Color(0x00FF7A1A)]),
                                  ),
                                  padding: const EdgeInsets.all(8),
                                  child: Image.asset(w.thumb, fit: BoxFit.contain),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                flex: 6,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${w.code}  ·  ${w.name}', style: rubik(20, w: FontWeight.w900)),
                                    const SizedBox(height: 4),
                                    Text(w.desc, style: rubik(13, color: kHudDim, w: FontWeight.w400)),
                                    const SizedBox(height: 10),
                                    _stat('נזק לגוף', '${w.damageFor(HitZone.body) * w.pellets}', w.damageFor(HitZone.body) * w.pellets / maxBody),
                                    _stat('נזק לראש', '${w.damageFor(HitZone.head) * w.pellets}', w.damageFor(HitZone.head) * w.pellets / maxHead),
                                    _stat('קצב ירי', '${w.roundsPerMinute.round()}/דק\'', w.roundsPerMinute / maxRpm),
                                    _stat('מחסנית', '${w.mag}', w.mag / maxMag),
                                    _stat('טווח', w.range >= 0.9 ? 'ארוך' : (w.range <= 0.3 ? 'קצר' : 'בינוני'), w.range),
                                    _stat('מהירות טעינה', '${(w.reloadMs / 1000).toStringAsFixed(1)} שנ\'', minReload / w.reloadMs),
                                  ],
                                ),
                              ),
                            ]),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: SizedBox(
                              width: 220,
                              height: 52,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: _gold,
                                  foregroundColor: Colors.black,
                                  shape: const BeveledRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8))),
                                ),
                                onPressed: () async {
                                  await Loadout.save(_i);
                                  if (context.mounted) Navigator.of(context).pop();
                                },
                                child: Text(_i == Loadout.selected ? 'נבחר ✓' : 'בחר נשק', style: rubik(18, color: Colors.black, w: FontWeight.w900).copyWith(shadows: [])),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String label, String value, double v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 100, child: Text(label, style: rubik(13, w: FontWeight.w400))),
          Expanded(
            child: Container(
              height: 7,
              color: const Color(0x22FFFFFF),
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(widthFactor: v.clamp(0.04, 1.0), child: Container(color: kHudWhite)),
            ),
          ),
          SizedBox(width: 70, child: Text(value, textAlign: TextAlign.end, style: teko(20))),
        ]),
      );
}
