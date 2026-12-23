import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';

import 'settings.dart';

/// Round-robin sound player so rapid fire can overlap.
/// Gunshots are real recordings; each weapon has two takes for variety.
class Sfx {
  static final Sfx instance = Sfx._();
  Sfx._();

  final List<AudioPlayer> _players = List.generate(12, (_) => AudioPlayer());
  final _rng = math.Random();
  int _next = 0;
  bool _ready = false;

  static const _variants = {'pistol', 'rifle', 'shotgun', 'sniper'};

  Future<void> init() async {
    if (_ready) return;
    _ready = true;
    for (final p in _players) {
      try {
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setReleaseMode(ReleaseMode.stop);
      } catch (_) {}
    }
  }

  void play(String name, {double volume = 1.0}) {
    var file = name;
    if (_variants.contains(name) && _rng.nextBool()) file = '${name}2';
    final p = _players[_next];
    _next = (_next + 1) % _players.length;
    p.play(AssetSource('sfx/$file.wav'), volume: (volume * Settings.volume).clamp(0.0, 1.0), mode: PlayerMode.lowLatency).catchError((_) {});
  }

  Future<void> dispose() async {
    for (final p in _players) {
      await p.dispose();
    }
  }
}
