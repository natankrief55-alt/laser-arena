import 'package:audioplayers/audioplayers.dart';

/// Small round-robin sound player so rapid fire can overlap.
class Sfx {
  static final Sfx instance = Sfx._();
  Sfx._();

  final List<AudioPlayer> _players = List.generate(6, (_) => AudioPlayer());
  int _next = 0;
  bool _ready = false;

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
    final p = _players[_next];
    _next = (_next + 1) % _players.length;
    p.play(AssetSource('sfx/$name.wav'), volume: volume, mode: PlayerMode.lowLatency).catchError((_) {});
  }

  Future<void> dispose() async {
    for (final p in _players) {
      await p.dispose();
    }
  }
}
