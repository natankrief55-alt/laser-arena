import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';

import 'settings.dart';

/// Every sound in the game comes from one of these. By itself a player asks the
/// phone where it is in the sound at every frame. Short sounds never report
/// their end, so it went on for good, and a sound started again before it was
/// stopped added one more asker: after a few minutes of shooting there were so
/// many that the game choked.
AudioPlayer newPlayer() => AudioPlayer()..positionUpdater = null;

/// Round-robin sound player so rapid fire can overlap.
/// Gunshots are real recordings; each weapon has two takes for variety.
class Sfx {
  static final Sfx instance = Sfx._();
  Sfx._();

  final List<AudioPlayer> _players = List.generate(12, (_) => newPlayer());
  final _rng = math.Random();
  int _next = 0;
  bool _ready = false;

  /// Reload sounds must land exactly on the animation, so each one keeps its
  /// own player with the file already loaded.
  static const _timed = ['pistol_out', 'pistol_in', 'pistol_rack', 'rifle_out', 'rifle_in', 'rifle_bolt', 'sniper_out', 'sniper_in', 'bolt_open', 'bolt_close', 'shell_in', 'shotgun_pump', 'ui_tap', 'enemy_laser', 'drone_charge', 'drone_zap', 'drone_down', 'coin_get', 'wave_start', 'boot', 'cover_hit', 'gear_shield', 'gear_medkit', 'sig_phoenix', 'sig_storm', 'sig_void', 'sig_venom', 'kill_venom', 'reveal', 'reveal_big', 'kill_phoenix', 'kill_storm', 'kill_void'];
  final Map<String, AudioPlayer> _loaded = {};

  static const _guns = {'pistol', 'rifle', 'shotgun', 'sniper'};

  /// Shots wait fully loaded, eight per gun (four takes, twice), so each one
  /// sounds the instant the trigger is pulled and its tail rings on.
  final Map<String, List<AudioPlayer>> _shots = {};
  final Map<String, int> _shotAt = {};

  Future<void> init() async {
    if (_ready) return;
    _ready = true;
    for (final p in _players) {
      try {
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setReleaseMode(ReleaseMode.stop);
      } catch (_) {}
    }
    for (final g in _guns) {
      final pool = <AudioPlayer>[];
      for (var i = 0; i < 8; i++) {
        try {
          final p = newPlayer();
          await p.setPlayerMode(PlayerMode.lowLatency);
          await p.setReleaseMode(ReleaseMode.stop);
          await p.setSource(AssetSource('sfx/$g${i % 4 == 0 ? '' : i % 4 + 1}.wav'));
          pool.add(p);
        } catch (_) {}
      }
      _shots[g] = pool;
    }
    for (final n in _timed) {
      try {
        final p = newPlayer();
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setReleaseMode(ReleaseMode.stop);
        await p.setSource(AssetSource('sfx/$n.wav'));
        _loaded[n] = p;
      } catch (_) {}
    }
  }

  Future<void> _replay(AudioPlayer p, double volume, double pan) async {
    try {
      await p.stop();
      await p.setBalance(pan);
      await p.setVolume(volume);
      await p.resume();
    } catch (_) {}
  }

  /// [pan]: -1 left ear, 1 right ear.
  void play(String name, {double volume = 1.0, double pan = 0}) {
    final ready = _loaded[name];
    if (ready != null) {
      _replay(ready, (volume * Settings.effects).clamp(0.0, 1.0), pan);
      return;
    }
    final pool = _shots[name];
    if (pool != null && pool.isNotEmpty) {
      // never the same take twice in a row
      final at = ((_shotAt[name] ?? 0) + 1 + _rng.nextInt(2)) % pool.length;
      _shotAt[name] = at;
      _replay(pool[at], (volume * Settings.effects).clamp(0.0, 1.0), pan);
      return;
    }
    final file = name;
    final p = _players[_next];
    _next = (_next + 1) % _players.length;
    p.play(AssetSource('sfx/$file.wav'), volume: (volume * Settings.effects).clamp(0.0, 1.0), balance: pan, mode: PlayerMode.lowLatency).catchError((_) {});
  }

  Future<void> dispose() async {
    for (final p in [..._players, ..._loaded.values, for (final s in _shots.values) ...s]) {
      await p.dispose();
    }
  }
}

/// A looping engine sound that follows something around the player: louder
/// when close, in the ear it is on, higher when it hurries.
class LoopSound {
  final String name;
  LoopSound(this.name);

  AudioPlayer? _p;
  bool _busy = false, _on = false, _dead = false;
  double _v = -1, _pan = 9, _rate = 9;

  Future<void> set(double volume, {double pan = 0, double rate = 1}) async {
    if (_busy || _dead) return;
    final v = (volume * Settings.effects).clamp(0.0, 1.0);
    if (v < .01 && !_on) return;
    if (_on && (v - _v).abs() < .015 && (pan - _pan).abs() < .05 && (rate - _rate).abs() < .015) return;
    _busy = true;
    try {
      var p = _p;
      if (p == null) {
        p = _p = newPlayer();
        await p.setPlayerMode(PlayerMode.lowLatency);
        await p.setReleaseMode(ReleaseMode.loop);
        await p.setSource(AssetSource('sfx/$name.wav'));
      }
      if (v < .01) {
        _on = false;
        await p.stop();
      } else {
        await p.setBalance(pan.clamp(-1.0, 1.0));
        await p.setVolume(v);
        if (!_on) {
          _on = true;
          await p.resume();
        }
        await p.setPlaybackRate(rate);
      }
      _v = v;
      _pan = pan;
      _rate = rate;
    } catch (_) {}
    _busy = false;
    if (_dead) _p?.dispose();
  }

  void dispose() {
    _dead = true;
    if (!_busy) _p?.dispose();
  }
}
