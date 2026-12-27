import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'settings.dart';
import 'sfx.dart';

/// What plays in the background: a theme in the menus, a tenser one in the
/// waiting room, a distant battle
/// during a match and a score without gunfire while training.
enum Scene {
  menu('music_menu', .7),
  room('music_pursuit', .56),
  training('tension', .6), // quiet suspense that leaves room for the shots
  battle('battle', .3);

  final String file;
  final double loudest; // at full slider
  const Scene(this.file, this.loudest);

  bool get inGame => this == battle || this == training;
  double get level => loudest * (inGame ? Settings.ambienceLevel : Settings.musicLevel);
}

/// Screens call [enter] when they open and [leave] when they close; the last
/// one still open decides what plays.
class Bgm with WidgetsBindingObserver {
  static final Bgm instance = Bgm._();
  Bgm._();

  final List<(Object, Scene)> _open = [];
  AudioPlayer? _player;
  Scene? _playing;
  bool _background = false;
  bool _observing = false;
  bool _busy = false, _again = false;

  /// Game sounds must mix. By default every shot would take the audio focus
  /// and pause the music. Call before any player is created.
  static Future<void> setup() async {
    try {
      await AudioPlayer.global.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
    } catch (_) {}
  }

  /// The scene that should be heard now, null for silence.
  Scene? get wanted {
    if (_background || _open.isEmpty) return null;
    final s = _open.last.$2;
    final on = s.inGame ? Settings.ambience : Settings.music;
    return on && Settings.volume > 0 ? s : null;
  }

  void enter(Object owner, Scene s) {
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _open.removeWhere((e) => identical(e.$1, owner));
    _open.add((owner, s));
    refresh();
  }

  void leave(Object owner) {
    _open.removeWhere((e) => identical(e.$1, owner));
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _background = true;
    } else if (state == AppLifecycleState.resumed) {
      _background = false;
    } else {
      return;
    }
    refresh();
  }

  /// Applies the current screen and settings. Calls never overlap.
  Future<void> refresh() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    do {
      _again = false;
      try {
        await _apply();
      } catch (_) {}
    } while (_again);
    _busy = false;
  }

  Future<void> _apply() async {
    final w = wanted;
    if (w == _playing) {
      if (w != null) await _player?.setVolume(w.level * Settings.volume);
      return;
    }
    final old = _playing, p = _player ??= newPlayer();
    if (old != null) {
      // short fade, skipped when the app is leaving the screen
      for (var i = 4; i > 0 && !_background; i--) {
        await p.setVolume(old.level * Settings.volume * i / 5);
        await Future<void>.delayed(const Duration(milliseconds: 45));
      }
      await p.stop();
      _playing = null;
    }
    if (w == null) return;
    await p.setReleaseMode(ReleaseMode.loop);
    await p.play(AssetSource('music/${w.file}.${defaultTargetPlatform == TargetPlatform.iOS ? 'm4a' : 'ogg'}'), volume: w.level * Settings.volume);
    _playing = w;
  }
}
