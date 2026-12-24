import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/hud.dart';

/// Same layout as the game: a hit marker appears before FIRE and the reload
/// button after it, in the same frame, while the finger is still down.
Widget _hud({required bool shot, required bool keys, required VoidCallback onReload, required VoidCallback onUp}) {
  Key? k(String s) => keys ? ValueKey(s) : null;
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(children: [
      const Center(child: SizedBox(width: 10, height: 10)),
      if (shot) const Center(child: SizedBox(width: 5, height: 5)),
      const Positioned(left: 0, top: 0, child: SizedBox(width: 10, height: 10)),
      Positioned(key: k('fire'), right: 30, bottom: 30, child: HudButton(size: 78, onDown: () {}, onUp: onUp, child: const Text('F'))),
      if (shot) Positioned(key: k('reload'), right: 40, bottom: 140, child: HudButton(size: 46, onTap: onReload, child: const Text('R'))),
      Positioned(key: k('aim'), left: 30, bottom: 30, child: HudButton(size: 66, onTap: () {}, child: const Text('A'))),
    ]),
  );
}

Future<({int reloads, int ups})> _pressAndRelease(WidgetTester tester, {required bool keys}) async {
  var reloads = 0, ups = 0;
  Widget w(bool shot) => _hud(shot: shot, keys: keys, onReload: () => reloads++, onUp: () => ups++);
  await tester.pumpWidget(w(false));
  final g = await tester.startGesture(tester.getCenter(find.text('F')));
  await tester.pumpWidget(w(true));
  await g.up();
  await tester.pump();
  return (reloads: reloads, ups: ups);
}

void main() {
  testWidgets('releasing the trigger never reloads', (tester) async {
    final r = await _pressAndRelease(tester, keys: true);
    expect(r.reloads, 0);
    expect(r.ups, 1);
  });

  testWidgets('without keys the old bug comes back', (tester) async {
    final r = await _pressAndRelease(tester, keys: false);
    expect(r.reloads, 1);
  });
}
