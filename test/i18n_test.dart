import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laser_arena/i18n.dart';

void main() {
  test('every text exists in all languages with the same placeholders', () {
    final slot = RegExp(r'\{\d\}');
    for (final k in Lang.keys) {
      final cols = Lang.columns(k);
      expect(cols.length, Lang.codes.length, reason: k);
      final want = slot.allMatches(cols[1]).map((m) => m[0]).toSet();
      for (var i = 0; i < cols.length; i++) {
        expect(cols[i].trim(), isNotEmpty, reason: '$k/${Lang.codes[i]}');
        expect(slot.allMatches(cols[i]).map((m) => m[0]).toSet(), want, reason: '$k/${Lang.codes[i]}');
      }
    }
  });

  test('every key used in the code is in the table', () {
    final use = RegExp(r"\btr?\('([a-z0-9_]+)'");
    for (final f in Directory('lib').listSync().whereType<File>()) {
      for (final m in use.allMatches(f.readAsStringSync())) {
        expect(Lang.keys, contains(m[1]), reason: f.path);
      }
    }
  });

  test('no untranslated Hebrew left in the live screens', () {
    final heb = RegExp('[\u0590-\u05FF]');
    const skip = {'i18n.dart', 'lobby_screen.dart', 'loadout_screen.dart', 'main.dart', 'geo.dart'};
    for (final f in Directory('lib').listSync().whereType<File>()) {
      if (skip.contains(f.uri.pathSegments.last)) continue;
      for (final line in f.readAsLinesSync()) {
        expect(heb.hasMatch(line.split('//').first), isFalse, reason: '${f.path}: $line');
      }
    }
  });
}
