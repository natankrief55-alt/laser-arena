import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'hud.dart';
import 'i18n.dart';
import 'geo.dart';
import 'match.dart';
import 'light.dart';
import 'motion.dart';
import 'sfx.dart';
import 'weapon_view.dart';
import 'bgm.dart';
import 'fx.dart';
import 'grenade.dart';
import 'store.dart';
import 'shot_fx.dart';
import 'drones.dart';
import 'drone_data.dart';
import 'world.dart';
import 'soldiers.dart';
import 'token.dart';
import 'turn.dart';
import 'settings.dart';
import 'wallet.dart';
import 'remote_config.dart';
import 'ui.dart';
import 'weapons.dart';

/// One detected person in camera-image coordinates, built from the pose
/// skeleton so a hit only counts on the actual body, not a loose box.
class _Limb {
  final Offset a, b;
  final double r;
  final HitZone zone;
  const _Limb(this.a, this.b, this.r, this.zone);
}

class Target {
  final Rect body; // bounding box (for sizes / colour sampling)
  final Rect head; // kept for compatibility
  final Rect torso;
  final Rect legs;
  final Offset headC;
  final double headR;
  final List<Offset> torsoPoly;
  final List<_Limb> limbs;
  List<double>? shirt; // average torso RGB, filled from the camera frame
  Target(this.body, this.head, this.torso, this.legs, this.headC, this.headR, this.torsoPoly, this.limbs);

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  static bool _inPoly(Offset p, List<Offset> poly) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final pi = poly[i], pj = poly[j];
      if ((pi.dy > p.dy) != (pj.dy > p.dy) && p.dx < (pj.dx - pi.dx) * (p.dy - pi.dy) / (pj.dy - pi.dy) + pi.dx) inside = !inside;
    }
    return inside;
  }

  /// Which part of the player a point falls on, or null if it misses.
  HitZone? zoneAt(Offset p) {
    if ((p - headC).distance <= headR) return HitZone.head;
    if (torsoPoly.length >= 3 && _inPoly(p, torsoPoly)) return HitZone.body;
    HitZone? best;
    for (final l in limbs) {
      if (_segDist(p, l.a, l.b) <= l.r) {
        if (l.zone == HitZone.legs || best == null) best = l.zone;
      }
    }
    return best;
  }
}

class GameScreen extends StatefulWidget {
  final String playerName;
  final int shirt;
  final MatchSession? session;
  final int startWeapon;
  final bool soldiers; // SOLO against soldiers instead of drones
  const GameScreen({super.key, required this.playerName, required this.shirt, this.session, this.startWeapon = 0, this.soldiers = false});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // camera + detection
  CameraController? _cam;
  String? _error;
  bool _busy = false;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  final _detector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.stream, model: PoseDetectionModel.base),
  );
  List<Target> _targets = [];
  Size _imgSize = Size.zero;
  double _maxZoom = 1;

  // sensors + weapon animation
  final _motion = Motion();
  final _wc = WeaponController();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  final _rng = math.Random();

  // weapon state
  late final int _wep = (widget.session?.weaponIndex ?? widget.startWeapon).clamp(0, weapons.length - 1);
  late final Map<String, int> _ammo = {for (final w in weapons) w.id: w.mag};
  // laser cells recharge without limit: no running out, no getting stuck
  late final Map<String, int> _reserve = {for (final w in weapons) w.id: 1 << 30};
  bool _reloading = false;
  bool _firing = false;
  bool _ads = false;
  DateTime _lastShot = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _autoTimer;

  // feedback
  double _spread = 0; // crosshair bloom px
  Offset _shake = Offset.zero;
  double _shakeAmt = 0;
  double _hitT = 1; // hit marker progress 0..1
  bool _hitKill = false;
  String _banner = '';
  Timer? _bannerTimer;

  // training stats
  int _shots = 0, _hits = 0, _heads = 0;

  // grenades (free while in beta, planned as a paid extra)
  int _grenades = Store.grenadesPerLife;
  Grenade? _grenade;
  bool _aiming = false; // the grenade button is held
  Landing? _landing; // SOLO: where it would land
  bool _wasAlive = true;

  // laser shots + impacts
  final List<Beam> _beams = [];
  final List<Impact> _impacts = [];
  bool _paused = false;
  bool _showResults = false;
  bool _recorded = false;

  // SOLO: waves of drones
  final _drill = DroneDrill(null, Settings.smallRoom);
  final Map<String, ui.Image> _droneArt = {};
  WorldView? _view; // where the phone looks in the room this frame
  Offset _smear = Offset.zero;
  final _humQuad = LoopSound('drone_quad'), _humHeavy = LoopSound('drone_heavy');
  int _bestWave = 0, _soundWave = 0;
  final _streak = PrecisionStreak();
  Offset? _bonusAt; // where the bonus coin was earned
  double _bonusT = 0;
  double _humIn = 0, _zoom = 1;
  bool get _dronesMode => _s == null && !widget.soldiers;
  final _troop = SoldierDrill(null, Settings.smallRoom);
  ui.Image? _solArt, _coverArt;
  bool get _sol => widget.soldiers && _s == null;
  bool get _solo => _s == null;
  String get _bestKey => _sol ? 'bestWaveSoldiers' : 'bestWave';
  double get _soloHp => _sol ? _troop.hp : _drill.hp;
  set _soloHp(double v) {
    if (_sol) {
      _troop.hp = v;
    } else {
      _drill.hp = v;
    }
  }
  int get _soloKilled => _sol ? _troop.killed : _drill.killed;
  int get _soloWave => _sol ? _troop.wave : _drill.wave;
  double _clockT = 0;
  // phones without a gyroscope: turning is seen by the camera
  final _turn = PictureTurn();
  final _light = RoomLight();
  DateTime _lightAt = DateTime(0);
  bool _watching = false;
  double _blindT = 0;

  // floating damage numbers
  final List<DamageNumber> _dmgNums = [];

  // out of ammo: point the phone at the floor to "pick up" a resupply
  double _scan = 0;

  // multiplayer
  MatchSession? get _s => widget.session;
  StreamSubscription<MatchEvent>? _evSub;
  double _hurtT = 1; // damage flash progress
  double _hurtAmt = 0.3;
  final List<({String text, DateTime at})> _feed = [];
  double _respawnPoll = 0;
  GeoTracker? _geo;
  double? _hitDir; // relative bearing of the last shooter, degrees
  double _hitDirT = 1;
  final Map<String, DateTime> _pings = {}; // enemies shown on radar after they fire
  final DateTime _openedAt = DateTime.now();
  bool get _countingDown => _s != null && DateTime.now().difference(_openedAt).inMilliseconds < 3200;

  Weapon get weapon => weapons[_wep];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    Sfx.instance.init();
    Bgm.instance.enter(this, _s == null ? Scene.training : Scene.battle);
    _motion.start();
    _loadDrone();
    if (_solo) SharedPreferences.getInstance().then((p) => _bestWave = p.getInt(_bestKey) ?? 0);
    _ticker = createTicker(_tick)..start();
    _startCamera();
    _s?.addListener(_onSession);
    _evSub = _s?.events.listen(_onEvent);
    if (_s != null) {
      _geo = GeoTracker(_s!.meRef)..start();
      for (final d in const [0, 1000, 2000]) {
        Future.delayed(Duration(milliseconds: d), () => mounted ? Sfx.instance.play('empty', volume: .9) : null);
      }
      Future.delayed(const Duration(milliseconds: 3000), () => mounted ? Sfx.instance.play('kill') : null);
    }
  }

  void _onSession() {
    if (!mounted) return;
    if (_s!.closed) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  String _nameOf(String id) => _s?.players[id]?.name ?? '?';

  void _onEvent(MatchEvent e) {
    final s = _s!;
    if (e.from != s.myId) _pings[e.from] = DateTime.now();
    if (e.to == s.myId) {
      _hurtT = 0;
      Buzz.hurt();
      _hurtAmt = (0.12 + e.dmg / 160).clamp(0.12, 0.45);
      final shooter = s.players[e.from], mine = _geo?.last;
      if (shooter != null && shooter.hasLoc && mine != null) {
        final b = Geo.bearing(mine.latitude, mine.longitude, shooter.lat!, shooter.lng!);
        _hitDir = Geo.angleDiff(b, _motion.heading);
        _hitDirT = 0;
      }
      Sfx.instance.play('hurt', volume: .8);
      HapticFeedback.heavyImpact();
      final gren = e.weapon == 'GRENADE' ? 'gren_' : '';
      if (e.weapon == 'GRENADE') Sfx.instance.play('explosion', volume: .6);
      _say(t('$gren${e.kill ? 'killed_by' : 'hit_by'}', [_nameOf(e.from)]), kHudRed);
    }
    if (e.kill) {
      _feed.insert(0, (text: '${_nameOf(e.from)}  ▸  ${_nameOf(e.to)}', at: DateTime.now()));
      if (_feed.length > 4) _feed.removeLast();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Bgm.instance.leave(this);
    _ticker.dispose();
    _autoTimer?.cancel();
    _bannerTimer?.cancel();
    _evSub?.cancel();
    _geo?.stop();
    _s?.removeListener(_onSession);
    _motion.dispose();
    _humQuad.dispose();
    _humHeavy.dispose();
    for (final i in _droneArt.values) {
      i.dispose();
    }
    _solArt?.dispose();
    _coverArt?.dispose();
    _stopCamera();
    _detector.close();
    WakelockPlus.disable();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // the permission prompt makes the app "inactive" for a moment: ignore that,
    // only release the camera when the app really goes to the background
    if (state == AppLifecycleState.paused) {
      if (!_starting) _stopCamera();
    } else if (state == AppLifecycleState.resumed && _cam == null && !_starting) {
      _startCamera();
    }
  }

  bool _starting = false;

  Future<void> _loadDrone() async {
    Future<ui.Image> load(String a) async {
      final data = await rootBundle.load(a);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      return (await codec.getNextFrame()).image;
    }

    try {
      if (_dronesMode) {
        for (final e in droneSprites.entries) {
          final img = await load(e.value.asset);
          if (!mounted) return img.dispose();
          _droneArt[e.key] = img;
        }
      }
    } catch (_) {}
    if (_sol) {
      try {
        final a = await load('assets/soldier/soldier.webp'), b = await load('assets/soldier/covers.webp');
        if (!mounted) {
          a.dispose();
          b.dispose();
          return;
        }
        _solArt = a;
        _coverArt = b;
      } catch (_) {}
    }
  }

  void _droneShot(Drone d) {
    if (!mounted) return;
    final view = _view;
    if (view == null) return;
    final rel = angleDiff(d.yaw, view.yaw);
    _hitDir = rel;
    _hitDirT = 0;
    final seen = _drill.muzzleOf(d, view);
    // an unseen drone fires from its side of the screen edge
    final o = view.toward(d.yaw, d.elev);
    final from = seen ?? Offset(view.size.width * (.5 + o.dx * .6), view.size.height * (.5 + o.dy * .6));
    _enemyShot(from, d.damage, pan: math.sin(rel * math.pi / 180) * .8);
  }

  void _soldierShot(Soldier sd, bool hit) {
    final view = _view;
    if (!mounted || view == null) return;
    final rel = angleDiff(sd.yaw, view.yaw), pan = math.sin(rel * math.pi / 180) * .8;
    final o = view.toward(sd.yaw, -4);
    final from = _troop.muzzleOf(sd, view) ?? Offset(view.size.width * (.5 + o.dx * .6), view.size.height * (.5 + o.dy * .6));
    if (!hit) {
      // passes beside you
      final left = _rng.nextBool();
      _beams.add(Beam(from, Offset(view.size.width * (left ? -.1 : 1.1), view.size.height * (.1 + _rng.nextDouble() * .7)), color: const Color(0xFFFF2E2E), width: 1.1, incoming: true));
      Sfx.instance.play('enemy_laser', volume: .3, pan: left ? -.7 : .7);
      return;
    }
    _hitDir = rel;
    _hitDirT = 0;
    _enemyShot(from, sd.damage, pan: pan);
  }

  void _boot(Soldier sd) {
    final view = _view;
    if (view == null) return;
    Sfx.instance.play('boot', volume: (2.6 / sd.dist).clamp(.15, .7), pan: math.sin(angleDiff(sd.yaw, view.yaw) * math.pi / 180) * .85);
  }

  void _enemyShot(Offset? muzzle, double damage, {double pan = 0}) {
    final size = MediaQuery.of(context).size;
    final from = muzzle ?? Offset(size.width / 2, size.height * 0.3);
    _beams.add(Beam(from, Offset(size.width * (0.42 + _rng.nextDouble() * 0.16), size.height * 1.05), color: const Color(0xFFFF2E2E), width: 1.4, incoming: true));
    Sfx.instance.play('enemy_laser', volume: .7, pan: pan);
    final dmg = damage;
    _soloHp = math.max(0, _soloHp - dmg);
    _hurtAmt = 0.55;
    _hurtT = 0;
    _shakeAmt = math.min(14, _shakeAmt + 5 + damage * .3);
    Buzz.hurt();
    Sfx.instance.play('hurt');
    if (_soloHp <= 0) {
      _stopFire();
      _showResults = true;
      Wallet.addCoins(_soloCoins);
      _saveBest();
    }
  }

  int get _soloCoins => (_solo
      // a long run pays, but slower than the short soldier drill per kill
      ? _soloKilled * 3 + _soloWave * 8 + _heads
      : 0).clamp(0, 400) + _streak.total;

  void _saveBest() {
    if (_soloWave <= _bestWave) return;
    _bestWave = _soloWave;
    SharedPreferences.getInstance().then((p) => p.setInt(_bestKey, _bestWave));
  }

  /// Rotors, warnings and wave signals, each from where it is in the room.
  void _droneSounds(double dt, bool playing) {
    final view = _view;
    if (view == null) return;
    for (final d in _drill.drones) {
      if (d.alive && d.charge >= 0 && !d.warned) {
        d.warned = true;
        Sfx.instance.play('drone_charge', volume: (3.2 / d.dist).clamp(.2, .7), pan: _panOf(d, view));
      } else if (d.charge < 0) {
        d.warned = false;
      }
    }
    if (_soloWave != _soundWave) {
      _soundWave = _soloWave;
      // one more grenade every third wave
      if (_soloWave % 3 == 0) _grenades = math.min(Store.grenadesPerLife, _grenades + 1);
      Sfx.instance.play('wave_start', volume: .6);
    }

    _humIn -= dt;
    if (_humIn > 0) return;
    _humIn = .1;
    for (final (sound, quad) in [(_humQuad, true), (_humHeavy, false)]) {
      Drone? near;
      for (final d in _drill.drones) {
        if (d.alive && (d.kind == DroneKind.quad) == quad && (near == null || d.dist < near.dist)) near = d;
      }
      if (near == null || !playing) {
        sound.set(0);
      } else {
        final speed = (near.vYaw * near.dist / 57).abs() + near.vDist.abs();
        sound.set((1.7 / near.dist).clamp(.04, .5), pan: _panOf(near, view), rate: (1 + speed * .03 - near.vDist * .02).clamp(.85, 1.25));
      }
    }
  }

  double _panOf(Drone d, WorldView v) => math.sin(angleDiff(d.yaw, v.yaw) * math.pi / 180) * .85;

  void _tick(Duration now) {
    final dt = math.min(0.05, (now - _lastTick).inMicroseconds / 1e6);
    _lastTick = now;
    _clockT += dt;
    if (_solo) {
      final size = MediaQuery.of(context).size;
      _zoom += ((_ads ? math.min(_maxZoom, weapon.adsZoom) : 1.0) - _zoom) * math.min(1, dt * 14);
      _light.tick(dt);
      if (_cam != null && !_watching) _watchPicture();
      if (_motion.steered) {
        final a = _motion.attitude;
        // glide between camera frames
        a.turned += (_turn.yaw - a.turned) * math.min(1, dt * 28);
        _blindT = _turn.blind ? _blindT + dt : 0;
      }
      final view = _motion.view(size, zoom: _zoom), old = _view;
      if (old != null && dt > 0) {
        final slide = Offset(angleDiff(view.yaw, old.yaw), view.elev - old.elev) * (view.focal * math.pi / 180 / dt * .010);
        _smear += (slide - _smear) * math.min(1, dt * 25);
      }
      _view = view;
    }
    final playing = _s == null && !_paused && !_showResults && _soloHp > 0 && _cam != null && _motionReady;
    if (_solo) _droneSounds(dt, playing);
    if (playing) {

      if (_sol) {
        _troop.tick(dt, _view!, _soldierShot, onStep: _boot);
      } else {
        _drill.tick(dt, _view!, _droneShot);
      }
    }
    _spread = math.max(0, _spread - dt * 60);
    _shakeAmt = math.max(0, _shakeAmt - dt * 40);
    _shake = _shakeAmt > 0.1
        ? Offset((_rng.nextDouble() - 0.5) * _shakeAmt, (_rng.nextDouble() - 0.5) * _shakeAmt)
        : Offset.zero;
    if (_hitT < 1) _hitT = math.min(1, _hitT + dt / 0.3);
    if (_hurtT < 1) _hurtT = math.min(1, _hurtT + dt / 0.38);
    if (_hitDirT < 1) _hitDirT = math.min(1, _hitDirT + dt / 1.6);
    _feed.removeWhere((f) => DateTime.now().difference(f.at).inSeconds > 5);
    _dmgNums.removeWhere((d) => d.t >= 1);
    _beams.removeWhere((b) => b.t >= 1);
    _impacts.removeWhere((b) => b.t >= 1);
    // ammo resupply: hold the camera on the floor for 2 s
    if (_outOfAmmo && _motion.pitch < -50) {
      _scan += dt / 2;
      if (_scan >= 1) {
        _scan = 0;
        _reserve[weapon.id] = weapon.reserve;
        Sfx.instance.play('rifle_in');
        HapticFeedback.mediumImpact();
        _say(t('ammo_plus', [weapon.reserve]), kHudGreen);
        _reload();
      }
    } else {
      _scan = math.max(0, _scan - dt);
    }
    if (_bonusAt != null && (_bonusT += dt) >= BonusPainter.life) _bonusAt = null;
    if (_aiming) _aimTick(dt);
    final g = _grenade;
    if (g != null) {
      if (g.phase.index >= GrenadePhase.boom.index && !g.exploded) _explode(g);
      if (g.phase == GrenadePhase.done) _grenade = null;
    }
    if (_s != null && _s!.state == 'ended' && !_recorded) {
      _recorded = true;
      final me = _s!.me;
      if (me != null) {
        final won = _s!.winner == _s!.myId || (_s!.teams && _s!.winner == me.team);
        Standings.record(name: me.name, kills: me.kills, hits: me.hits, won: won);
        Wallet.addCoins(me.kills * RC.coinsPerKill + me.hits * RC.coinsPerHit + (won ? RC.coinsWin : RC.coinsPlay));
      }
    }
    if (_s != null && _s!.state == 'playing') _recorded = false;
    final alive = _s?.me?.alive ?? true;
    if (alive && !_wasAlive) _grenades = Store.grenadesPerLife;
    _wasAlive = alive;
    _respawnPoll += dt;
    if (_respawnPoll > 0.5) {
      _respawnPoll = 0;
      _s?.respawnIfDue();
    }
    if (mounted) setState(() {});
  }

  /// AIM, grenade and FIRE stand at the sides: no enemy marker goes there.
  EdgeInsets _markerRoom(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return EdgeInsets.fromLTRB(pad.left + 118, 40, pad.right + 128, 40);
  }

  bool get _motionReady => !_solo || (_view != null && _motion.ready);

  Future<void> _startCamera() async {
    if (_starting) return;
    _starting = true;
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      CameraController? ctrl;
      Object? lastError;
      // some phones refuse the higher stream size together with analysis: fall back
      for (final preset in const [ResolutionPreset.high, ResolutionPreset.medium, ResolutionPreset.low]) {
        ctrl = CameraController(
          back,
          preset,
          enableAudio: false,
          imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
        );
        try {
          await ctrl.initialize();
          lastError = null;
          break;
        } catch (e) {
          lastError = e;
          await ctrl.dispose();
          ctrl = null;
          await Future.delayed(const Duration(milliseconds: 300));
        }
      }
      if (ctrl == null) throw lastError ?? 'camera';
      try {
        await ctrl.lockCaptureOrientation(DeviceOrientation.landscapeLeft);
      } catch (_) {}
      try {
        _maxZoom = await ctrl.getMaxZoomLevel();
      } catch (_) {}
      // only real players are looked for in the picture; training skips the
      // heaviest work of all
      if (!_solo) await ctrl.startImageStream(_onFrame);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _cam = ctrl;
        _error = null;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'CameraAccessDenied'
            ? t('cam_perm')
            : t('cam_err', [e.description ?? e.code]));
      }
    } catch (e) {
      if (mounted) setState(() => _error = t('cam_err', [e]));
    } finally {
      _starting = false;
    }
  }

  /// Solo reads two things from the picture: the light of the place, and on
  /// phones without a gyroscope also the turning.
  Future<void> _watchPicture() async {
    _watching = true;
    try {
      await _cam?.startImageStream((img) {
        final input = _cam?.description, p = img.planes.first;
        if (input == null) return;
        final now = DateTime.now();
        if (now.difference(_lightAt).inMilliseconds > 200) {
          _lightAt = now;
          (Platform.isAndroid ? _light.nv21 : _light.bgra)(p.bytes, img.width, img.height, p.bytesPerRow);
        }
        if (!_motion.steered) return;
        final flipped = (input.sensorOrientation - 90 + 360) % 360 == 180;
        _turn.frame(p.bytes, img.width, img.height, p.bytesPerRow, fov: cameraFov, flipped: flipped, zoom: _ads ? math.min(_maxZoom, weapon.adsZoom) : 1);
      });
    } catch (_) {
      // without it the enemies in front can still be played by tilting
    }
  }

  Future<void> _stopCamera() async {
    final c = _cam;
    _cam = null;
    _watching = false;
    _turn.reset();
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }

  // ---------------- detection ----------------

  Future<void> _onFrame(CameraImage img) async {
    final now = DateTime.now();

    if (_busy || now.difference(_lastFrame).inMilliseconds < 70) return;
    _busy = true;
    _lastFrame = now;
    try {
      final input = _toInputImage(img);
      if (input == null) return;
      final poses = await _detector.processImage(input);
      final rot = input.metadata!.rotation;
      final upright = (rot == InputImageRotation.rotation90deg || rot == InputImageRotation.rotation270deg)
          ? Size(img.height.toDouble(), img.width.toDouble())
          : Size(img.width.toDouble(), img.height.toDouble());
      final targets = <Target>[];
      for (final pose in poses) {
        final t = _targetFromPose(pose);
        if (t != null) {
          if (_s != null) t.shirt = _sampleColor(img, t.torso, rot);
          targets.add(t);
        }
      }
      _targets = targets;
      _imgSize = upright;
    } catch (_) {
      // a dropped frame is fine
    } finally {
      _busy = false;
    }
  }

  /// Average colour of a torso rect (upright image coords) from the raw frame.
  List<double>? _sampleColor(CameraImage img, Rect r, InputImageRotation rot) {
    if (r.isEmpty) return null;
    final w = img.width, h = img.height;
    final bytes = img.planes.first.bytes;
    final row = img.planes.first.bytesPerRow;
    double sr = 0, sg = 0, sb = 0;
    var n = 0;
    for (var iy = 0; iy < 6; iy++) {
      for (var ix = 0; ix < 6; ix++) {
        final ux = r.left + r.width * (0.25 + 0.5 * ix / 5);
        final uy = r.top + r.height * (0.15 + 0.5 * iy / 5);
        int x, y;
        switch (rot) {
          case InputImageRotation.rotation90deg:
            x = uy.toInt();
            y = (h - 1 - ux).toInt();
          case InputImageRotation.rotation180deg:
            x = (w - 1 - ux).toInt();
            y = (h - 1 - uy).toInt();
          case InputImageRotation.rotation270deg:
            x = (w - 1 - uy).toInt();
            y = ux.toInt();
          default:
            x = ux.toInt();
            y = uy.toInt();
        }
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        double R, G, B;
        if (Platform.isAndroid) {
          // NV21: Y plane, then interleaved V/U at half resolution
          final yy = bytes[y * row + x].toDouble();
          final uvIndex = h * row + (y >> 1) * row + (x & ~1);
          if (uvIndex + 1 >= bytes.length) continue;
          final v = bytes[uvIndex] - 128.0, u = bytes[uvIndex + 1] - 128.0;
          R = yy + 1.402 * v;
          G = yy - 0.344 * u - 0.714 * v;
          B = yy + 1.772 * u;
        } else {
          final i = y * row + x * 4;
          if (i + 2 >= bytes.length) continue;
          B = bytes[i].toDouble();
          G = bytes[i + 1].toDouble();
          R = bytes[i + 2].toDouble();
        }
        sr += R.clamp(0, 255);
        sg += G.clamp(0, 255);
        sb += B.clamp(0, 255);
        n++;
      }
    }
    if (n == 0) return null;
    return [sr / n, sg / n, sb / n];
  }

  static double _colorDist(List<double> a, Color c) {
    final b = [c.r * 255, c.g * 255, c.b * 255];
    final sa = a[0] + a[1] + a[2] + 1, sb = b[0] + b[1] + b[2] + 1;
    final chroma = math.sqrt(math.pow(a[0] / sa - b[0] / sb, 2) + math.pow(a[1] / sa - b[1] / sb, 2) + math.pow(a[2] / sa - b[2] / sb, 2)) * 600;
    return chroma + (sa - sb).abs() / 6;
  }

  /// Which enemy was hit. Uses where the phones are (GPS + compass) when
  /// available, then shirt colour to break ties. Returns null with a reason
  /// when nobody plausible is in the aim direction.
  ({String? id, String? reason}) _pickVictim(Target t) {
    final s = _s!;
    final me = s.me;
    final now = DateTime.now().millisecondsSinceEpoch;
    var enemies = s.players.values.where((p) => p.id != s.myId && p.alive && !(s.teams && me != null && p.team == me.team)).toList();
    if (enemies.isEmpty) return (id: null, reason: tr('no_enemies'));

    final mine = _geo?.last;
    final located = enemies.where((p) => p.hasLoc && (now - p.locTs).abs() < 8000).toList();
    final Map<String, double> angleScore = {};
    if (mine != null && located.isNotEmpty && _motion.hasCompass) {
      final inSight = <PlayerState>[];
      for (final p in located) {
        final d = Geo.distance(mine.latitude, mine.longitude, p.lat!, p.lng!);
        final err = mine.accuracy + (p.acc ?? 10) + 2;
        final diff = Geo.angleDiff(Geo.bearing(mine.latitude, mine.longitude, p.lat!, p.lng!), _motion.heading).abs();
        // allowed cone: GPS uncertainty seen from this distance + compass error
        final cone = d <= err ? 180.0 : (math.atan(err / d) * 180 / math.pi + 25).clamp(25.0, 90.0);
        if (diff <= cone) {
          inSight.add(p);
          angleScore[p.id] = diff / cone;
        }
      }
      // enemies without a fresh location can't be ruled out
      final unknown = enemies.where((p) => !located.contains(p)).toList();
      if (inSight.isEmpty && unknown.isEmpty) return (id: null, reason: tr('no_enemy_dir'));
      enemies = [...inSight, ...unknown];
    }
    if (enemies.length == 1) return (id: enemies.first.id, reason: null);
    double score(PlayerState p) {
      final a = angleScore[p.id] ?? 0.5;
      final c = t.shirt == null ? 0.5 : (_colorDist(t.shirt!, shirtColors[p.color].color) / 400).clamp(0.0, 1.0);
      return a * 0.6 + c * 0.4;
    }
    enemies.sort((x, y) => score(x).compareTo(score(y)));
    return (id: enemies.first.id, reason: null);
  }

  InputImage? _toInputImage(CameraImage img) {
    final cam = _cam?.description;
    if (cam == null) return null;
    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(cam.sensorOrientation);
    } else {
      const deviceDeg = 90; // locked to landscapeLeft
      final comp = (cam.sensorOrientation - deviceDeg + 360) % 360;
      rotation = InputImageRotationValue.fromRawValue(comp);
    }
    if (rotation == null) return null;
    final format = InputImageFormatValue.fromRawValue(img.format.raw);
    if (format == null) return null;
    if (Platform.isAndroid && format != InputImageFormat.nv21) return null;
    if (Platform.isIOS && format != InputImageFormat.bgra8888) return null;
    if (img.planes.length != 1) return null;
    final plane = img.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(img.width.toDouble(), img.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Target? _targetFromPose(Pose pose) {
    PoseLandmark? lm(PoseLandmarkType t) {
      final l = pose.landmarks[t];
      return (l != null && l.likelihood > 0.5) ? l : null;
    }

    Offset? pt(PoseLandmarkType t) {
      final l = lm(t);
      return l == null ? null : Offset(l.x, l.y);
    }

    final ls = pt(PoseLandmarkType.leftShoulder), rs = pt(PoseLandmarkType.rightShoulder);
    if (ls == null || rs == null) return null; // need at least the shoulders
    final shoulderW = math.max((ls - rs).distance, 10.0);
    final lh = pt(PoseLandmarkType.leftHip), rh = pt(PoseLandmarkType.rightHip);

    // head: centre of the face landmarks, radius from shoulder width
    final face = [
      PoseLandmarkType.nose, PoseLandmarkType.leftEye, PoseLandmarkType.rightEye,
      PoseLandmarkType.leftEar, PoseLandmarkType.rightEar,
    ].map(pt).whereType<Offset>().toList();
    final mid = (ls + rs) / 2;
    final headC = face.isNotEmpty
        ? face.reduce((a, b) => a + b) / face.length.toDouble() - Offset(0, shoulderW * 0.06)
        : mid - Offset(0, shoulderW * 0.75);
    final headR = shoulderW * 0.36;

    // torso quad, slightly inflated
    final hipL = lh ?? ls + Offset(0, shoulderW * 1.4), hipR = rh ?? rs + Offset(0, shoulderW * 1.4);
    final center = (ls + rs + hipL + hipR) / 4;
    final torsoPoly = [ls, rs, hipR, hipL].map((p) => center + (p - center) * 1.12).toList();

    final limbs = <_Limb>[];
    void limb(PoseLandmarkType a, PoseLandmarkType b, double r, HitZone z) {
      final pa = pt(a), pb = pt(b);
      if (pa != null && pb != null) limbs.add(_Limb(pa, pb, r, z));
    }

    final armR = shoulderW * 0.13, legR = shoulderW * 0.17;
    limb(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow, armR, HitZone.arms);
    limb(PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist, armR * 0.85, HitZone.arms);
    limb(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow, armR, HitZone.arms);
    limb(PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist, armR * 0.85, HitZone.arms);
    limb(PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, legR, HitZone.legs);
    limb(PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle, legR * 0.8, HitZone.legs);
    limb(PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, legR, HitZone.legs);
    limb(PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle, legR * 0.8, HitZone.legs);

    // bounding boxes
    final all = [headC - Offset(headR, headR), headC + Offset(headR, headR), ...torsoPoly, for (final l in limbs) ...[l.a, l.b]];
    var x0 = all.first.dx, x1 = x0, y0 = all.first.dy, y1 = y0;
    for (final p in all) {
      x0 = math.min(x0, p.dx);
      x1 = math.max(x1, p.dx);
      y0 = math.min(y0, p.dy);
      y1 = math.max(y1, p.dy);
    }
    final body = Rect.fromLTRB(x0, y0, x1, y1);
    var tx0 = torsoPoly.first.dx, tx1 = tx0, ty0 = torsoPoly.first.dy, ty1 = ty0;
    for (final p in torsoPoly) {
      tx0 = math.min(tx0, p.dx);
      tx1 = math.max(tx1, p.dx);
      ty0 = math.min(ty0, p.dy);
      ty1 = math.max(ty1, p.dy);
    }
    final torso = Rect.fromLTRB(tx0, ty0, tx1, ty1);
    final legs = Rect.fromLTRB(x0, ty1, x1, math.max(y1, ty1 + 1));
    return Target(body, Rect.fromCircle(center: headC, radius: headR), torso, legs, headC, headR, torsoPoly, limbs);
  }

  /// The person under the crosshair (screen centre = image centre).
  ({Target t, HitZone zone})? _aimed([Offset screenOffset = Offset.zero]) {
    if (_imgSize.isEmpty) return null;
    final sz = MediaQuery.of(context).size;
    final scale = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height);
    final c = Offset(_imgSize.width / 2, _imgSize.height / 2) + screenOffset / scale;
    ({Target t, HitZone zone})? best;
    for (final t in _targets) {
      final z = t.zoneAt(c);
      if (z == null) continue;
      if (z == HitZone.head) return (t: t, zone: z);
      if (best == null || t.body.width * t.body.height < best.t.body.width * best.t.body.height) best = (t: t, zone: z);
    }
    return best;
  }

  // ---------------- weapons ----------------

  void _startFire() {
    _firing = true;
    _shoot();
    _autoTimer?.cancel();
    if (weapon.auto) {
      _autoTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        if (_firing) _shoot();
      });
    }
  }

  void _stopFire() {
    _firing = false;
    _autoTimer?.cancel();
  }

  void _shoot() {
    if (_aiming) return; // the hand holds a grenade
    final w = weapon;
    final now = DateTime.now();
    if (_reloading || now.difference(_lastShot).inMilliseconds < w.fireMs) return;
    if (_s != null && (_s!.state != 'playing' || _s!.me?.alive == false || _countingDown)) return;
    if ((_ammo[w.id] ?? 0) <= 0) {
      Sfx.instance.play('empty', volume: .7);
      _reload();
      return;
    }
    _lastShot = now;
    _ammo[w.id] = _ammo[w.id]! - 1;
    _shots++;
    Sfx.instance.play(w.id);
    Buzz.gun(w.id);
    _wc.fire();
    if (w.boltAction) {
      Future.delayed(const Duration(milliseconds: 450), () => _work('bolt_open'));
      Future.delayed(const Duration(milliseconds: 780), () => _work('bolt_close'));
    }
    if (w.id == 'shotgun') {
      Future.delayed(const Duration(milliseconds: 380), () => _work('shotgun_pump'));
    }
    // accuracy: weapon base spread (hip / aimed) plus bloom from firing
    final radius = (_ads ? w.adsSpread : w.hipSpread) + _spread * 0.6;
    Offset rnd(double r) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final d = math.sqrt(_rng.nextDouble()) * r;
      return Offset(math.cos(ang) * d, math.sin(ang) * d);
    }

    _spread = math.min(28, _spread + (_ads ? 3 : 7) * (w.damage >= 50 ? 2 : 1));
    _shakeAmt = math.min(12, _shakeAmt + w.recoilKick * 80);

    // trace the shot (or each shotgun pellet) and draw a laser for each
    final Map<Target, List<HitZone>> hitsOn = {};
    final center = MediaQuery.of(context).size.center(Offset.zero);
    final Map<Drone, int> droneDmg = {};
    final Map<Soldier, int> solDmg = {};
    final Set<Soldier> solHead = {};
    var coverHit = false, precise = false;
    for (var i = 0; i < w.pellets; i++) {
      final off = rnd(w.pellets > 1 ? (_ads ? w.adsSpread : w.hipSpread) : radius);
      final dr = _s == null && !_sol ? _drill.at(center + off, _view!) : null;
      final met = _sol ? _troop.at(center + off, _view!) : null, so = met?.s;
      if (so != null) {
        final dmgS = (w.damage * (met!.head ? w.headMult : 1.0) * (w.pellets > 1 ? 1 : 2)).round();
        solDmg[so] = (solDmg[so] ?? 0) + dmgS;
        if (met.head) solHead.add(so);
      }
      if (met?.cover != null) coverHit = true;
      final a = _solo ? null : _aimed(off);
      if (dr != null && _drill.onEye(dr, center + off, _view!)) precise = true;
      if (dr != null) droneDmg[dr] = (droneDmg[dr] ?? 0) + w.damage * (w.pellets > 1 ? 1 : 2);
      if (a != null) hitsOn.putIfAbsent(a.t, () => []).add(a.zone);
      if (i < 4) {
        _beams.add(Beam(_wc.muzzle, center + off, color: Settings.laserColor, width: w.pellets > 1 ? 0.6 : (w.damage >= 50 ? 1.6 : 1.0)));
        _impacts.add(Impact(center + off, hit: a != null || dr != null || so != null || met?.cover != null, ring: dr != null || so != null, color: Settings.laserColor));
      }
    }
    if (_solo && _streak.shot(precise: precise || solHead.isNotEmpty)) {
      _bonusAt = center;
      _bonusT = 0;
      _say(t('precision', [PrecisionStreak.coins]), kHudGold);
      Sfx.instance.play('coin_get', volume: .8);
    }
    if (coverHit) Sfx.instance.play('cover_hit', volume: .5);
    if (solDmg.isNotEmpty) {
      _hits++;
      for (final e in solDmg.entries) {
        final sd = e.key;
        final head = solHead.contains(sd);
        if (head) _heads++;
        final killed = _troop.hurt(sd, e.value);
        if (killed) Buzz.kill();
        _hitMarker(killed, head);
      }
    }
    if (droneDmg.isNotEmpty) {
      _hits++;
      for (final e in droneDmg.entries) {
        final d = e.key;
        final killed = _drill.hurt(d, e.value);
        final pan = _panOf(d, _view!);
        Sfx.instance.play('drone_zap', volume: .55, pan: pan);
        if (killed) {
          Sfx.instance.play('drone_down', volume: (4 / d.dist).clamp(.45, 1), pan: pan);
          Buzz.kill();
        }
        _hitT = 0;
        _hitKill = killed;
      }
    }
    if (hitsOn.isNotEmpty) {
      // the target that took the most pellets
      final t = hitsOn.keys.reduce((x, y) => hitsOn[x]!.length >= hitsOn[y]!.length ? x : y);
      final zones = hitsOn[t]!;
      final dmg = zones.fold<int>(0, (sum, z) => sum + w.damageFor(z));
      final head = zones.contains(HitZone.head);
      final zone = head ? HitZone.head : (zones.contains(HitZone.body) ? HitZone.body : zones.first);
      _hits++;
      if (head) _heads++;
      if (_s != null) {
        final pick = _pickVictim(t);
        final victim = pick.id;
        if (victim == null) {
          _say(pick.reason ?? '', kHudDim);
        } else {
          _hitMarker(false, head);
          _addDmg(dmg, head: head);
          _say(zone.label, head ? kHudRed : kHudWhite);
          _s!.hit(to: victim, zone: zone, damage: dmg, weapon: w.code).then((kill) {
            if (kill && mounted) {
              _hitMarker(true, head);
              _say('${tr('eliminated')}  ${_nameOf(victim)}', kHudRed);
            }
          }).catchError((_) {});
        }
      } else {
        final kill = dmg >= 100;
        _hitMarker(kill, head);
        _addDmg(dmg, head: head, kill: kill);
        _say(kill ? tr('eliminated') : zone.label, head || kill ? kHudRed : kHudWhite);
      }
    }
    if (_ammo[w.id] == 0) {
      Future.delayed(const Duration(milliseconds: 250), _reload);
    }
  }

  void _reload() {
    final w = weapon;
    if (_reloading || _ammo[w.id] == w.mag || (_reserve[w.id] ?? 0) <= 0) return;
    _stopFire();
    _setAds(false);
    _reloading = true;
    final ms = w.reloadMs;
    if (w.id != 'shotgun') _wc.startReload(ms);
    final id = w.id;
    void at(double f, String snd, {double vol = 1, bool buzz = false}) {
      Future.delayed(Duration(milliseconds: (ms * f).round()), () {
        if (!mounted || !_reloading || weapon.id != id) return;
        Sfx.instance.play(snd, volume: vol);
        if (buzz) Buzz.click();
      });
    }

    Sfx.instance.play('reload', volume: .18); // cloth / handling
    if (w.id == 'shotgun') {
      _wc.startReload(ms);
      // times match the rendered animation (ci/reload/mkcfg.py): three shells, then the pump
      for (var i = 0; i < 3; i++) {
        at(0.06 + i * 0.215 + 0.075, 'shell_in', vol: .85, buzz: true);
      }
      at(0.80, 'shotgun_pump', buzz: true);
    } else {
      at(0.255, '${w.id}_out', vol: .9, buzz: true);
      at(w.id == 'pistol' ? 0.635 : 0.66, '${w.id}_in', buzz: true);
      if (w.boltAction) {
        at(0.74, 'bolt_open', vol: .9, buzz: true);
        at(0.80, 'bolt_close', buzz: true);
      } else {
        at(w.id == 'pistol' ? 0.80 : 0.805, w.id == 'pistol' ? 'pistol_rack' : 'rifle_bolt', buzz: true);
      }
    }
    Future.delayed(Duration(milliseconds: ms), () {
      if (!mounted) return;
      final need = w.mag - _ammo[w.id]!;
      final take = math.min(need, _reserve[w.id]!);
      _ammo[w.id] = _ammo[w.id]! + take;
      _reserve[w.id] = _reserve[w.id]! - take;
      _reloading = false;
      _wc.setReloading(false);
    });
  }

  /// Working the pump or bolt between shots: heard and felt.
  void _work(String sound) {
    if (!mounted || _reloading) return;
    Sfx.instance.play(sound, volume: .9);
    Buzz.click();
  }

  Future<void> _setAds(bool on) async {
    if (on == _ads) return;
    _ads = on;
    _wc.setAds(on);
    try {
      await _cam?.setZoomLevel(on ? math.min(_maxZoom, weapon.adsZoom) : 1.0);
    } catch (_) {}
  }

  void _hitMarker(bool kill, [bool head = false]) {
    Sfx.instance.play(head ? 'hit_head' : 'hit_body');
    if (kill) Future.delayed(const Duration(milliseconds: 120), () => Sfx.instance.play('kill', volume: .8));
    if (kill && !_solo) HapticFeedback.heavyImpact();
    _hitT = 0;
    _hitKill = kill;
  }

  double get _healthFrac {
    final s = _s, me = s?.me;
    if (s == null) return (_soloHp / DroneDrill.maxHp).clamp(0.0, 1.0);
    if (me == null) return 1;
    if (s.mode == GameMode.hp) return (me.hp / 100).clamp(0.0, 1.0);
    return (1 - me.hitsTaken / math.max(1, s.target)).clamp(0.0, 1.0);
  }

  String get _healthLabel {
    final s = _s, me = s?.me;
    if (s == null) return '${_soloHp.ceil()}';
    if (me == null) return '100';
    if (s.mode == GameMode.hp) return '${me.hp.round()}';
    return '${math.max(0, s.target - me.hitsTaken)}';
  }

  String get _clock {
    final ms = DateTime.now().difference(_openedAt).inMilliseconds - (_s != null ? 3200 : 0);
    final sec = math.max(0, ms ~/ 1000);
    return '${(sec ~/ 60).toString().padLeft(2, '0')}:${(sec % 60).toString().padLeft(2, '0')}';
  }

  bool get _outOfAmmo => false;

  void _addDmg(int v, {bool head = false, bool kill = false, Offset? at}) {
    final sz = MediaQuery.of(context).size;
    final c = at ?? sz.center(Offset((_rng.nextDouble() - 0.5) * 50, -30 - _rng.nextDouble() * 20));
    _dmgNums.add(DamageNumber(c, v, head: head, kill: kill));
    if (_dmgNums.length > 8) _dmgNums.removeAt(0);
  }

  // ---------------- grenades ----------------

  bool get _canAct => _s == null || (_s!.state == 'playing' && _s!.me?.alive != false && !_countingDown);

  bool get _canThrow => Store.grenadesUnlocked && _grenade == null && _grenades > 0 && _canAct && !_paused && !_showResults && (!_solo || (_view != null && _soloHp > 0));

  /// The button is held: show where it would land until it is let go.
  bool _holdGrenade() {
    if (!_canThrow) return false;
    _stopFire();
    _setAds(false);
    _aiming = true;
    _landing = null;
    _aimTick(0);
    Sfx.instance.play('pin');
    Buzz.click();
    return true;
  }

  void _aimTick(double dt) {
    if (!_canThrow) {
      _aiming = false;
      return;
    }
    if (!_solo) return;
    final troop = _sol ? _troop : null, drill = _sol ? null : _drill;
    var l = aimGrenade(_view!, troop: troop, drill: drill);
    final old = _landing;
    // glide between near and far instead of jumping
    if (old != null && !l.air && !old.air) l = floorLanding(l.yaw, old.dist + (l.dist - old.dist) * math.min(1, dt * 14), troop: troop, drill: drill);
    _landing = l;
  }

  /// Multiplayer: aiming higher throws further, onto the ground ~1.4 m below.
  ({double elev, double dist}) get _farThrow {
    final dist = throwRange(_motion.pitch);
    return (elev: -math.atan(1.4 / dist) * 180 / math.pi, dist: dist);
  }

  void _throwGrenade() {
    if (!_aiming) return;
    _aiming = false;
    if (!_canThrow) return;
    _grenades--;
    final seed = _rng.nextInt(1 << 30), l = _landing;
    if (_solo && l != null) {
      _grenade = Grenade(bearing: l.yaw, elev: l.elev, dist: l.dist, seed: seed, air: l.air, path: Throw.fromHand(_view!, landingPoint(l)));
    } else {
      final f = _farThrow;
      _grenade = Grenade(bearing: _motion.heading, elev: f.elev, dist: f.dist, seed: seed);
    }
    Sfx.instance.play('throw', volume: .8);
    Buzz.click();
  }

  CustomPainter _throwPainter(Size size) {
    final l = _landing;
    if (_solo && l != null) {
      return ThrowPainter.room(_view!, Throw.fromHand(_view!, landingPoint(l)), air: l.air, hot: l.hot, clock: _clockT);
    }
    final f = _farThrow, land = worldToScreen(size, _motion.heading, f.elev, _motion.heading, _motion.pitch);
    final w = (size.width * 10 / f.dist * .05).clamp(18.0, 90.0);
    return ThrowPainter(
      metres: f.dist,
      line: [for (var i = 0; i <= 48; i++) GrenadePainter.arc(size, land, i / 48)],
      ring: [for (var i = 0; i <= 32; i++) land + Offset(math.cos(i * math.pi / 16) * w, math.sin(i * math.pi / 16) * w * .32)],
      hot: false,
      clock: _clockT,
    );
  }

  void _soloExplode(Grenade g) {
    final view = _view!;
    Sfx.instance.play('explosion');
    Buzz.boom();
    _shakeAmt = math.min(34, 14 + 60 / g.dist);
    var down = false, any = false;
    if (_sol) {
      final a = g.bearing * math.pi / 180;
      for (final (s, dmg) in _troop.blast(math.sin(a) * g.dist, math.cos(a) * g.dist)) {
        any = true;
        final p = _troop.placeOf(s, view)?.fromMetres(const Offset(0, 1.6));
        final kill = _troop.hurt(s, dmg);
        down |= kill;
        if (p != null) _addDmg(dmg, kill: kill, at: p);
      }
    } else {
      for (final (d, dmg) in _drill.blast(g.bearing, g.elev, g.dist)) {
        any = true;
        final p = _drill.placeOf(d, view)?.center;
        final kill = _drill.hurt(d, dmg);
        down |= kill;
        if (p != null) _addDmg(dmg, kill: kill, at: p);
      }
    }
    if (any) _hitMarker(down);
  }

  void _explode(Grenade g) {
    if (_solo) {
      g.exploded = true;
      _soloExplode(g);
      return;
    }
    g.exploded = true;
    Sfx.instance.play('explosion');
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 120), HapticFeedback.heavyImpact);
    final near = (10 / g.dist).clamp(0.4, 1.5);
    _shakeAmt = math.min(40, 18 + 20 * near);
    final sz = MediaQuery.of(context).size;
    final land = worldToScreen(sz, g.bearing, g.elev, _motion.heading, _motion.pitch);
    const radiusM = 9.0;

    if (_s != null) {
      final s = _s!, mine = _geo?.last, me = s.me;
      final victims = <String, int>{};
      if (mine != null) {
        final (lat, lng) = Geo.destination(mine.latitude, mine.longitude, g.bearing, g.dist);
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final p in s.players.values) {
          if (p.id == s.myId || !p.alive || !p.hasLoc || (now - p.locTs).abs() > 10000) continue;
          if (s.teams && me != null && p.team == me.team) continue;
          final d = Geo.distance(lat, lng, p.lat!, p.lng!);
          final reach = radiusM + math.min(6.0, (p.acc ?? 8) * 0.5);
          if (d <= reach) victims[p.id] = (100 * math.pow(1 - d / (reach + 0.01), 0.7)).round().clamp(15, 100);
        }
      }
      // someone in view near the blast also counts, even without GPS
      if (victims.isEmpty) {
        final t = _targetNear(land, sz.width * 0.22);
        if (t != null) {
          final pick = _pickVictim(t);
          if (pick.id != null) victims[pick.id!] = 60;
        }
      }
      if (victims.isEmpty) {
        _say(t('nobody_hit'), kHudDim);
        return;
      }
      for (final e in victims.entries) {
        _hitMarker(false);
        _addDmg(e.value, at: land - const Offset(0, 40));
        s.hit(to: e.key, zone: HitZone.body, damage: e.value, weapon: 'GRENADE').then((kill) {
          if (kill && mounted) {
            _hitMarker(true);
            _say('${t('eliminated')}  ${_nameOf(e.key)}', kHudRed);
          }
        }).catchError((_) {});
      }
    } else {
      final t = _targetNear(land, sz.width * 0.22);
      if (t != null) {
        _hitMarker(true);
        _addDmg(100, kill: true, at: land - const Offset(0, 40));
        _say(tr('eliminated'), kHudRed);
      }
    }
  }

  /// A detected person whose body is within [r] screen px of [p].
  Target? _targetNear(Offset p, double r) {
    if (_imgSize.isEmpty) return null;
    final sz = MediaQuery.of(context).size;
    final scale = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height);
    Offset toScreen(Offset q) => (q - Offset(_imgSize.width / 2, _imgSize.height / 2)) * scale + sz.center(Offset.zero);
    Target? best;
    var bestD = double.infinity;
    for (final t in _targets) {
      final b = Rect.fromPoints(toScreen(t.body.topLeft), toScreen(t.body.bottomRight));
      final dx = math.max(0.0, math.max(b.left - p.dx, p.dx - b.right));
      final dy = math.max(0.0, math.max(b.top - p.dy, p.dy - b.bottom));
      final d = math.sqrt(dx * dx + dy * dy);
      if (d <= r && d < bestD) {
        bestD = d;
        best = t;
      }
    }
    return best;
  }

  void _say(String s, Color c) {
    _bannerTimer?.cancel();
    _banner = s;
    _bannerColor = c;
    _bannerTimer = Timer(const Duration(milliseconds: 1100), () => _banner = '');
  }

  Color _bannerColor = kHudWhite;

  // ---------------- UI ----------------

  void _exitGame() {
    if (_s == null && _shots > 0 && !_showResults) {
      setState(() => _showResults = true);
      Wallet.addCoins(_soloCoins);
      _saveBest();
      return;
    }
    Navigator.of(context).pop();
  }

  Widget _pauseMenu() {
    return Container(
      color: const Color(0x99000000),
      alignment: Alignment.center,
      child: Container(
        width: 420,
        padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
        decoration: BoxDecoration(
          color: const Color(0xFF16263A),
          border: const Border(top: BorderSide(color: kHudGreen, width: 3)),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 30)],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_s == null ? t('end_drill') : t('leave_match'), textAlign: TextAlign.center, style: teko(34 * Lang.k).copyWith(fontStyle: FontStyle.italic)),
          const SizedBox(height: 4),
          Text(_s == null ? t('see_results') : t('can_return'), style: rubik(13, color: kHudDim, w: FontWeight.w400)),
          const SizedBox(height: 12),
          SoundRow(
            label: t('ambience'),
            on: Settings.ambience,
            level: Settings.ambienceLevel,
            onSwitch: (v) => setState(() {
              Settings.ambience = v;
              Bgm.instance.refresh();
            }),
            onLevel: (v) => setState(() {
              Settings.ambienceLevel = v;
              Bgm.instance.refresh();
            }),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: SlantButton(label: t('stay'), color: const Color(0xFF1E9B4B), onTap: () => setState(() => _paused = false))),
            const SizedBox(width: 12),
            Expanded(child: SlantButton(label: t('leave'), color: const Color(0xFF223449), textColor: const Color(0xFFFF8A80), onTap: _exitGame)),
          ]),
        ]),
      ),
    );
  }

  /// One dark message at the top, only when there is something to say.
  Widget _wavePill() {
    final view = _view;
    var text = '';
    if ((_sol ? _troop.waveBanner : _drill.waveBanner) > 0) {
      text = t((_sol ? _troop.bossWave : _drill.bossWave) ? 'boss_wave' : 'wave', [_soloWave]);
    } else if (view != null) {
      final h = _sol ? _troop.hint(view) : _drill.hint(view);
      if (h != null) text = t('look_${h.name}');
    }
    return AnimatedOpacity(
      opacity: text.isEmpty ? 0 : 1,
      duration: const Duration(milliseconds: 180),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 4, 16, 3),
        decoration: const BoxDecoration(color: Color(0xE620262D), border: Border(left: BorderSide(color: kHudGreen, width: 3))),
        child: Text(text.isEmpty ? ' ' : text, textDirection: Lang.direction, style: teko(19 * Lang.k).copyWith(fontStyle: FontStyle.italic, height: 1.1)),
      ),
    );
  }

  Widget _resultsScreen() {
    final acc = _shots == 0 ? 0 : (_hits * 100 / _shots).round();
    final secs = DateTime.now().difference(_openedAt).inSeconds;
    return Container(
      decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0E2A5C), Color(0xFF173B7A)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
      padding: const EdgeInsets.fromLTRB(40, 30, 40, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t('drill_done'), style: teko(46 * Lang.k).copyWith(fontStyle: FontStyle.italic)),
        const SizedBox(height: 10),
        Expanded(
          child: Row(children: [
            Expanded(
              flex: 3,
              child: Container(
                decoration: BoxDecoration(color: const Color(0x33000000), border: Border.all(color: const Color(0x33FFFFFF))),
                child: Image.asset(weapon.thumb, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              flex: 2,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                _stat(Icons.gps_fixed, '$_hits', t('hits')),
                _stat(Icons.percent, '$acc%', t('accuracy')),
                _stat(Icons.whatshot, '$_heads', t('headshots')),
                _stat(Icons.timer_outlined, '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', t('time')),
                _stat(_sol ? Icons.person : Icons.flight, '$_soloKilled', t(_sol ? 'soldiers_down' : 'waves_down', [_soloWave, _bestWave])),
                _stat(Icons.toll, '+$_soloCoins', t('coins')),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          SizedBox(width: 200, child: SlantButton(label: t('continue'), color: const Color(0xFF1E9B4B), onTap: () => Navigator.of(context).pop())),
        ]),
      ]),
    );
  }

  Widget _stat(IconData i, String v, String l) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(textDirection: TextDirection.ltr, children: [
          Icon(i, color: kHudDim, size: 18),
          const SizedBox(width: 10),
          Text(v, style: teko(26).copyWith(fontStyle: FontStyle.italic, height: 1)),
          const SizedBox(width: 10),
          Text(l, style: rubik(12, color: kHudDim, w: FontWeight.w400)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final aim = _aimed();
    final size = MediaQuery.of(context).size;
    final pad = MediaQuery.of(context).padding;
    final sniperScope = _ads && weapon.id == 'sniper';

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // camera with recoil shake
          Transform.translate(
            offset: _shake,
            child: Stack(fit: StackFit.expand, children: [
              if (cam != null && cam.value.isInitialized)
                ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: math.max(cam.value.previewSize!.width, cam.value.previewSize!.height),
                      height: math.min(cam.value.previewSize!.width, cam.value.previewSize!.height),
                      child: CameraPreview(cam),
                    ),
                  ),
                ),

            ]),
          ),

          // soft vignette
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.15,
                  colors: [Color(0x00000000), Color(0x00000000), Color(0x66000000)],
                  stops: [0, 0.65, 1],
                ),
              ),
            ),
          ),

          if (_sol && _view != null)
            IgnorePointer(child: Transform.translate(offset: _shake, child: CustomPaint(size: size, painter: SoldierPainter(_troop, _view!, _solArt, _coverArt, _clockT, smear: _smear, light: _light, keep: _markerRoom(context))))),
          if (_dronesMode && _view != null)
            IgnorePointer(child: Transform.translate(offset: _shake, child: CustomPaint(size: size, painter: DronePainter(_drill, _view!, _droneArt, _clockT, smear: _smear, light: _light, keep: _markerRoom(context))))),
          if (!sniperScope) IgnorePointer(child: WeaponView(weapon: weapon, controller: _wc, motion: _motion)),
          if (sniperScope) const IgnorePointer(child: _SniperScope()),
          IgnorePointer(child: CustomPaint(size: size, painter: ShotPainter(_beams, _impacts))),

          // solo: only a pin-point, the gun itself does the aiming
          if (!sniperScope && _solo)
            Center(
              child: IgnorePointer(
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _view != null && (_sol ? _troop.at(size.center(Offset.zero), _view!).s : _drill.at(size.center(Offset.zero), _view!)) != null ? kHudRed : const Color(0xB3FFFFFF),
                    boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 2)],
                  ),
                ),
              ),
            )
          else if (!sniperScope)
            Center(
              child: IgnorePointer(
                child: CustomPaint(
                  size: const Size(120, 120),
                  painter: CrosshairPainter(spread: _spread, locked: aim != null, ads: _ads),
                ),
              ),
            ),
          if (_hitT < 1)
            Center(child: IgnorePointer(child: CustomPaint(size: const Size(60, 60), painter: HitMarkerPainter(_hitKill ? kHudRed : kHudWhite, _hitT)))),
          if (_aiming && (!_solo || _landing != null)) IgnorePointer(child: CustomPaint(size: size, painter: _throwPainter(size))),
          if (_grenade != null)
            IgnorePointer(child: CustomPaint(size: size, painter: GrenadePainter(_grenade!, _motion.heading, _motion.pitch, view: _solo ? _view : null))),
          if (_bonusAt != null) IgnorePointer(child: CustomPaint(size: size, painter: BonusPainter(_bonusAt!, _bonusT))),
          IgnorePointer(child: DamageNumbers(items: _dmgNums)),
          if (_banner.isNotEmpty)
            Align(alignment: const Alignment(0, 0.2), child: IgnorePointer(child: Text(_banner, style: teko(28 * Lang.k, color: _bannerColor)))),

          // ---------- HUD: as little as possible ----------
          // top left: pause + clock
          Positioned(
            top: 10 + pad.top,
            left: 14 + pad.left,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Tap(
                onTap: () => setState(() {
                  _paused = true;
                  _stopFire();
                }),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xCCFFFFFF), width: 1.6)),
                  child: const Icon(Icons.pause, color: kHudWhite, size: 18),
                ),
              ),
              const SizedBox(width: 10),
              if (!_solo) IgnorePointer(child: Text(_clock, style: teko(20).copyWith(fontStyle: FontStyle.italic, shadows: const [Shadow(color: Color(0x99000000), blurRadius: 4)]))),
            ]),
          ),
          // top centre: score pill / mode
          Positioned(
            top: 10 + pad.top,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Column(children: [
                if (_solo) _wavePill() else Container(
                  padding: const EdgeInsets.fromLTRB(10, 2, 12, 2),
                  decoration: BoxDecoration(
                    color: const Color(0xCC1C2733),
                    borderRadius: BorderRadius.circular(3),
                    border: const Border(left: BorderSide(color: kHudGreen, width: 3)),
                  ),
                  child: _ScoreBoard(session: _s!),
                ),
                for (final f in _feed.take(2))
                  Padding(padding: const EdgeInsets.only(top: 3), child: Text(f.text, style: rubik(11, color: kHudWhite).copyWith(shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 3)]))),
              ]),
            ),
          ),
          // left edge: health
          Positioned(
            left: 16 + pad.left,
            top: size.height * 0.14,
            child: IgnorePointer(
              child: VBar(
                value: _healthFrac,
                label: _healthLabel,
                color: _healthFrac < 0.3 ? kHudRed : kHudWhite,
                height: size.height * 0.32,
              ),
            ),
          ),
          // right edge: ammo cells
          Positioned(
            right: 16 + pad.right,
            top: size.height * 0.14,
            child: IgnorePointer(
              child: VBar(
                value: _ammo[weapon.id]! / weapon.mag,
                label: '${_ammo[weapon.id]}',
                sub: '/${weapon.mag}',
                color: _ammo[weapon.id]! <= weapon.mag ~/ 4 ? (_solo ? kHudGold : kHudRed) : kHudWhite,
                alignRight: true,
                segments: math.min(weapon.mag, 20),
                height: size.height * 0.32,
              ),
            ),
          ),
          // bottom right: FIRE (+ reload above it when the magazine isn't full)
          // The keys matter: widgets above come and go while a finger is on FIRE.
          // Without them the pressed button could turn into RELOAD, and letting
          // go of the trigger reloaded a magazine that wasn't empty.
          Positioned(
            key: const ValueKey('fire'),
            right: 34 + pad.right,
            bottom: size.height * 0.1,
            child: HudButton(size: 78, ring: const Color(0xDDFFFFFF), onDown: _startFire, onUp: _stopFire, child: Text(t('fire'), style: teko(17 * Lang.k).copyWith(fontStyle: FontStyle.italic))),
          ),
          if (!_reloading && _ammo[weapon.id]! < weapon.mag && _reserve[weapon.id]! > 0)
            Positioned(
              key: const ValueKey('reload'),
              right: 50 + pad.right,
              bottom: size.height * 0.1 + 96,
              child: HudButton(size: 46, ring: const Color(0xDDFFFFFF), onTap: _reload, child: const Icon(Icons.refresh, color: kHudWhite, size: 22)),
            ),
          // bottom left: AIM
          Positioned(
            key: const ValueKey('aim'),
            left: 34 + pad.left,
            bottom: size.height * 0.1,
            child: HudButton(size: 66, ring: const Color(0xDDFFFFFF), active: _ads, onTap: () {
              Tap.click();
              _setAds(!_ads);
            }, child: Text(t('aim'), style: teko(16 * Lang.k).copyWith(fontStyle: FontStyle.italic))),
          ),
          if (_s?.grenades ?? true)
            Positioned(
              key: const ValueKey('grenade'),
              left: 37 + pad.left,
              bottom: size.height * 0.1 + 82,
              child: GrenadeButton(
                count: _grenades,
                locked: !Store.grenadesUnlocked,
                ready: _grenades > 0 && _grenade == null && Store.grenadesUnlocked,
                aiming: _aiming,
                icon: CustomPaint(size: const Size(26, 31), painter: _GrenadeIcon()),
                onHold: _holdGrenade,
                onThrow: _throwGrenade,
                onCancel: () => _aiming = false,
                onTap: () => _say(t(Store.grenadesUnlocked ? 'gren_hold' : 'gren_off'), kHudGold),
              ),
            ),
          if (_solo && _motion.steered && _blindT > 1.5 && !_aiming)
            Align(
              alignment: const Alignment(0, -.5),
              child: IgnorePointer(
                child: Text(t('need_light'), textAlign: TextAlign.center, style: teko(22 * Lang.k).copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 5)])),
              ),
            ),
          if (_aiming)
            Align(
              alignment: const Alignment(0, -.62),
              child: IgnorePointer(
                child: Text(t('gren_aim'), style: teko(20 * Lang.k).copyWith(shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 5)])),
              ),
            ),
          // centre prompts
          if (_outOfAmmo)
            Align(
              alignment: const Alignment(0, -0.35),
              child: IgnorePointer(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                    CustomPaint(size: const Size(22, 22), painter: RingProgress(_scan, kHudGreen)),
                    const SizedBox(width: 8),
                    Text(t('scan_floor'), style: teko(20 * Lang.k, color: kHudWhite).copyWith(fontStyle: FontStyle.italic)),
                  ]),
                ]),
              ),
            )
          else if (!_reloading && _ammo[weapon.id]! <= weapon.mag ~/ 4)
            // beside the ammo number, away from the fight
            Positioned(
              right: 84 + pad.right,
              top: size.height * 0.14 + 1,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.55 + 0.45 * math.sin(DateTime.now().millisecondsSinceEpoch / 140).abs(),
                  child: Text(t('low_ammo'), style: teko(16 * Lang.k, color: _solo ? kHudWhite : kHudRed).copyWith(fontStyle: FontStyle.italic)),
                ),
              ),
            ),
          if (_s != null && _s!.mode == GameMode.hp && (_s!.me?.hp ?? 100) < 30 && _s!.me?.alive != false)
            IgnorePointer(
              child: Opacity(
                opacity: 0.25 + 0.2 * math.sin(DateTime.now().millisecondsSinceEpoch / 180),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(radius: 1.05, colors: [Color(0x00FF0000), Color(0x88A00000)], stops: [0.6, 1]),
                  ),
                ),
              ),
            ),
          if (_hitDirT < 1 && _hitDir != null)
            IgnorePointer(child: CustomPaint(size: size, painter: _HitDirPainter(_hitDir!, 1 - _hitDirT))),
          if (_countingDown)
            IgnorePointer(
              child: Container(
                color: const Color(0x66000000),
                alignment: Alignment.center,
                child: Text(
                  '${math.max(1, 3 - DateTime.now().difference(_openedAt).inMilliseconds ~/ 1000)}',
                  style: teko(140, color: kHudGold),
                ),
              ),
            ),
          if (_hurtT < 1)
            IgnorePointer(child: CustomPaint(size: size, painter: HurtPainter(_hurtAmt * (1 - _hurtT)))),
          if (_s != null && _s!.state == 'playing' && _s!.me?.alive == false)
            Container(
              color: const Color(0x99300000),
              alignment: Alignment.center,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(t('eliminated'), style: teko(64 * Lang.k, color: kHudRed)),
                Text(t('respawn', [math.max(0, ((_s!.me!.respawnAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil())]), style: rubik(18)),
              ]),
            ),
          if (_s != null && _s!.state == 'ended') _EndOverlay(session: _s!),
          if (_paused && !_showResults) _pauseMenu(),
          if (_showResults) _resultsScreen(),
          if (_error != null || cam == null)
            Container(
              color: Colors.black87,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error ?? t('opening_cam'), textAlign: TextAlign.center, style: rubik(18)),
                  const SizedBox(height: 16),
                  if (_error != null)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      FilledButton(
                        onPressed: () {
                          setState(() => _error = null);
                          _startCamera();
                        },
                        child: Text(t('retry')),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: Text(t('back'))),
                    ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SniperScope extends StatelessWidget {
  const _SniperScope();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _ScopePainter(), size: Size.infinite);
}

class _ScopePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.height * 0.46;
    final outer = Path()..addRect(Offset.zero & size);
    final hole = Path()..addOval(Rect.fromCircle(center: c, radius: r));
    canvas.drawPath(Path.combine(PathOperation.difference, outer, hole), Paint()..color = Colors.black);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: const [Color(0x00000000), Color(0x00000000), Color(0xCC000000)], stops: const [0, 0.85, 1])
            .createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = 1.6;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), p);
    final thick = Paint()
      ..color = Colors.black
      ..strokeWidth = 6;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx - r * 0.35, c.dy), thick);
    canvas.drawLine(Offset(c.dx + r * 0.35, c.dy), Offset(c.dx + r, c.dy), thick);
    canvas.drawLine(Offset(c.dx, c.dy + r * 0.35), Offset(c.dx, c.dy + r), thick);
    for (var i = 1; i <= 4; i++) {
      final d = r * 0.07 * i;
      canvas.drawLine(Offset(c.dx - 5, c.dy + d), Offset(c.dx + 5, c.dy + d), p);
      canvas.drawLine(Offset(c.dx + d, c.dy - 5), Offset(c.dx + d, c.dy + 5), p);
      canvas.drawLine(Offset(c.dx - d, c.dy - 5), Offset(c.dx - d, c.dy + 5), p);
    }
    canvas.drawCircle(c, 2.5, Paint()..color = const Color(0xFFFF3B47));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


/// Top-right live score in a match.
class _ScoreBoard extends StatelessWidget {
  final MatchSession session;
  const _ScoreBoard({required this.session});

  @override
  Widget build(BuildContext context) {
    final s = session;
    if (s.teams) {
      int sum(String t) => s.players.values.where((p) => p.team == t).fold(0, (a, p) => a + p.score(s.mode));
      return Text.rich(
        TextSpan(children: [
          TextSpan(text: '${sum('A')}', style: teko(20, color: kHudRed)),
          TextSpan(text: ' : ', style: teko(18, color: kHudDim)),
          TextSpan(text: '${sum('B')}', style: teko(20, color: const Color(0xFF3D8BFF))),
          TextSpan(text: '  / ${s.target}', style: teko(14, color: kHudDim, w: FontWeight.w500)),
        ]),
        textDirection: TextDirection.ltr,
      );
    }
    final list = s.players.values.toList()..sort((a, b) => b.score(s.mode).compareTo(a.score(s.mode)));
    final rank = list.indexWhere((p) => p.id == s.myId) + 1;
    final mine = s.me?.score(s.mode) ?? 0;
    final lead = list.isEmpty ? null : list.first;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '#$rank ', style: teko(18, color: kHudGold).copyWith(fontStyle: FontStyle.italic)),
        TextSpan(text: '$mine/${s.target}', style: teko(18).copyWith(fontStyle: FontStyle.italic)),
        if (lead != null && lead.id != s.myId) TextSpan(text: '   ${lead.name} ${lead.score(s.mode)}', style: teko(14, color: kHudDim, w: FontWeight.w500)),
      ]),
      textDirection: TextDirection.ltr,
    );
  }
}

class _EndOverlay extends StatelessWidget {
  final MatchSession session;
  const _EndOverlay({required this.session});

  @override
  Widget build(BuildContext context) {
    final s = session;
    final w = s.winner;
    final me = s.me;
    final won = w != null && (w == s.myId || (s.teams && me != null && w == me.team));
    final title = won ? t('victory') : t('defeat');
    final who = w == null
        ? ''
        : s.teams
            ? (w == 'A' ? t('reds_won') : t('blues_won'))
            : t('won', [s.players[w]?.name ?? '']);
    final list = s.players.values.toList()..sort((a, b) => b.score(s.mode).compareTo(a.score(s.mode)));
    return Container(
      color: const Color(0xDD000000),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: teko(80 * Lang.k, color: won ? kHudGold : kHudRed)),
          Text(who, style: rubik(20)),
          const SizedBox(height: 12),
          for (final p in list.take(6))
            Text(t('score_row', [p.name, p.hits, p.kills, p.deaths]), style: rubik(15, color: p.id == s.myId ? kHudGold : kHudWhite, w: FontWeight.w400)),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (s.isHost)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FilledButton(onPressed: s.start, child: Text(t('rematch'))),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: OutlinedButton(
                onPressed: () {
                  if (s.isHost) s.backToLobby();
                  Navigator.of(context).pop();
                },
                child: Text(t('back_room')),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}


/// Red arc around the crosshair pointing to where the last shot came from.
class _HitDirPainter extends CustomPainter {
  final double rel; // degrees, 0 = straight ahead
  final double strength;
  _HitDirPainter(this.rel, this.strength);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.height * 0.30;
    final a = (rel - 90) * math.pi / 180;
    final p = Paint()
      ..color = kHudRed.withValues(alpha: strength.clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), a - 0.3, 0.6, false, p);
  }

  @override
  bool shouldRepaint(covariant _HitDirPainter old) => true;
}


class _GrenadeIcon extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = Rect.fromLTWH(w * 0.12, h * 0.28, w * 0.76, h * 0.7);
    canvas.drawOval(body, Paint()..color = const Color(0xFFE8E8E0));
    final line = Paint()
      ..color = const Color(0x66000000)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(body.left + 2, body.center.dy), Offset(body.right - 2, body.center.dy), line);
    canvas.drawLine(Offset(body.center.dx, body.top + 2), Offset(body.center.dx, body.bottom - 2), line);
    canvas.drawRect(Rect.fromLTWH(w * 0.34, h * 0.12, w * 0.32, h * 0.18), Paint()..color = const Color(0xFFE8E8E0));
    canvas.drawLine(Offset(w * 0.62, h * 0.16), Offset(w * 0.95, h * 0.55),
        Paint()
          ..color = const Color(0xFFE8E8E0)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round);
    canvas.drawCircle(Offset(w * 0.2, h * 0.14), w * 0.12,
        Paint()
          ..color = const Color(0xFFE8E8E0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
