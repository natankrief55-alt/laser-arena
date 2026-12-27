import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'eye.dart';
import 'hud.dart';
import 'match.dart';

/// A small line of numbers for play-tests: how smoothly the game draws, how
/// often it looks for players, and how long a hit takes to reach the server.
class SpeedView extends StatefulWidget {
  const SpeedView({super.key});

  @override
  State<SpeedView> createState() => _SpeedViewState();
}

class _SpeedViewState extends State<SpeedView> {
  int _frames = 0, _last = 0, _looks = Eye.looks;
  double _worst = 0;
  String _text = '';
  Timer? _timer;

  void _timed(List<FrameTiming> l) {
    for (final f in l) {
      final at = f.timestampInMicroseconds(FramePhase.rasterFinish);
      if (_last > 0) _worst = math.max(_worst, (at - _last) / 1000);
      _last = at;
      _frames++;
    }
  }

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_timed);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final looks = Eye.looks - _looks;
      _looks = Eye.looks;
      setState(() => _text = 'FPS $_frames  max ${_worst.round()}ms   EYE $looks/s ${Eye.age}ms   NET ${MatchSession.lastHitMs}ms');
      _frames = 0;
      _worst = 0;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_timed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Text(_text, textDirection: TextDirection.ltr, style: rubik(11, color: Colors.white70).copyWith(shadows: const [Shadow(blurRadius: 3)])),
      );
}
