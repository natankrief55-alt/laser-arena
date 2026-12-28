import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart' hide FocusMode;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'hud.dart';
import 'i18n.dart';
import 'insights.dart';
import 'combat.dart';
import 'geo.dart';
import 'progress.dart';
import 'target.dart';
import 'victory.dart';
import 'match.dart';
import 'near.dart';
import 'light.dart';
import 'motion.dart';
import 'sfx.dart';
import 'speed_view.dart';
import 'weapon_view.dart';
import 'bgm.dart';
import 'focus_mode.dart';
import 'fx.dart';
import 'gear.dart';
import 'honour.dart';
import 'perks.dart';
import 'loadout_screen.dart';
import 'signature.dart';
import 'tactics.dart';
import 'grenade.dart';
import 'store.dart';
import 'shot_fx.dart';
import 'ad_view.dart';
import 'ads.dart';
import 'drones.dart';
import 'eye.dart';
import 'drone_data.dart';
import 'world.dart';
import 'surround.dart';
import 'who.dart';
import 'season.dart';
import 'season_screen.dart' show SeasonLine;
import 'soldiers.dart';
import 'operations.dart';
import 'op_run.dart';
import 'op_view.dart';
import 'props.dart';
import 'reveal.dart';
import 'token.dart';
import 'turn.dart';
import 'settings.dart';
import 'wallet.dart';
import 'remote_config.dart';
import 'ui.dart';
import 'weapons.dart';

class GameScreen extends StatefulWidget {
  final String playerName;
  final int shirt;
  final MatchSession? session;
  final int startWeapon;
  final bool soldiers; // SOLO against soldiers instead of drones
  final Weapon? trial; // SOLO: a gun from the store, to feel it before buying
  final Op? op; // SOLO: a mission of the campaign
  const GameScreen({super.key, required this.playerName, required this.shirt, this.session, this.startWeapon = 0, this.soldiers = false, this.trial, this.op});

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
  final _track = TargetTrack();
  /// Only those who are surely people; nothing else can be hit.
  List<Target> get _targets => _track.real(DateTime.now().millisecondsSinceEpoch);
  Size _imgSize = Size.zero;
  Outline? _outline; // of whoever is near the crosshair, in the same picture
  int _takenAt = 0; // when the last searched picture was taken
  double _maxZoom = 1;

  // sensors + weapon animation
  final _motion = Motion();
  final _wc = WeaponController();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  final _rng = math.Random();

  // weapon state
  late final int _wep = (widget.session?.weaponIndex ?? widget.op?.weapon ?? widget.startWeapon).clamp(0, weapons.length - 1);
  late final Weapon weapon = widget.trial ?? Loadout.gun(_wep);
  late final Signature? _rare = Signature.byId(weapon.skin);
  BeamStyle get _style => _rare?.style ?? BeamStyle.laser;
  Color get _beamColor => _rare?.color ?? Settings.laserColor;
  late final Map<String, int> _ammo = {weapon.id: weapon.mag};
  // laser cells recharge without limit: no running out, no getting stuck
  late final Map<String, int> _reserve = {for (final w in weapons) w.id: 1 << 30};
  bool _reloading = false;
  bool _firing = false;
  // held: a small zoom on every gun (AIM), a big one on guns with a scope
  _Look _look = _Look.hip, _held = _Look.hip;
  bool get _ads => _look != _Look.hip;
  bool get _scoped => _look == _Look.scope;
  double get _zoomTo => switch (_look) {
        _Look.hip => 1.0,
        _Look.aim => math.min(_maxZoom, weapon.adsZoom),
        _Look.scope => math.min(_maxZoom, weapon.scopeZoom),
      };
  // through the scope the hands' small tremble shows
  Offset get _sway => _scoped ? Offset(math.sin(_clockT * 1.15) * 4.2 + math.sin(_clockT * 2.9) * 1.1, math.sin(_clockT * 1.7 + .6) * 3.4 + math.cos(_clockT * 3.7) * .8) : Offset.zero;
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
  Gear _throwing = Gear.frag; // what that button throws
  final _tac = Tactics();
  bool _tray = false;
  double _trayT = 0; // seconds the bag has been open
  int _seasonWon = 0;
  ui.Image? _cloud, _helper;
  final List<KillFx> _killFx = [];
  Landing? _landing; // SOLO: where it would land
  bool _wasAlive = true;

  // laser shots + impacts
  final List<Beam> _beams = [];
  final List<Impact> _impacts = [];
  bool _paused = false;
  bool _showResults = false;
  bool _recorded = false;

  // SOLO: waves of drones
  late final _drill = DroneDrill(null, true, widget.op?.orders, _mercy);
  final Map<String, ui.Image> _droneArt = {};
  WorldView? _view; // where the phone looks in the room this frame
  Offset _smear = Offset.zero;
  final _humQuad = LoopSound('drone_quad'), _humHeavy = LoopSound('drone_heavy');
  int _bestWave = 0, _soundWave = 0;
  final _streak = PrecisionStreak();
  Offset? _bonusAt; // where the bonus coin was earned
  double _bonusT = 0;
  double _humIn = 0, _zoom = 1;
  bool get _dronesMode => _s == null && !_sol;
  late final _troop = SoldierDrill(null, true, widget.op?.orders, _mercy);
  double get _mercy => widget.op == null ? 1 : Ops.mercy(widget.op!);
  late final OpRun? _run = widget.op == null ? null : OpRun(widget.op!, small: true, troop: _sol ? _troop : null, drill: _sol ? null : _drill);
  final Map<String, ui.Image> _pics = {}; // hostages, medic, radio post, elite soldier
  OpPay? _opPay;
  OpResult? _opEnd;
  bool get _covered => _run?.covered ?? false;
  ui.Image? _solArt, _coverArt, _place;
  ui.FragmentShader? _placeDraw;

  /// SOLO without the camera: a real place is drawn around the player. Phones
  /// that cannot feel turning still need the camera to see it.
  bool get _camOff => _solo && !Settings.soloCamera && !_motion.steered;
  bool get _sol => (widget.op?.soldiers ?? widget.soldiers) && _s == null;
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
  int _lookAt = 0, _looks = 0; // when the light is read next, in ticker time
  double _blindT = 0;

  // floating damage numbers
  final List<DamageNumber> _dmgNums = [];

  // out of ammo: point the phone at the floor to "pick up" a resupply
  double _scan = 0;

  // multiplayer
  final _book = HitBook();
  int _quietSince = 0; // the last time I was hit
  double _healIn = 1;
  int _xpWon = 0, _coinsWon = 0, _bonusPaid = 0;
  bool _left = false;
  String? _nemesis; // who took me down last
  MatchSession? get _s => widget.session;
  StreamSubscription<MatchEvent>? _evSub;
  double _hurtT = 1; // damage flash progress
  double _hurtAmt = 0.3;
  final List<({String from, String to, String weapon, DateTime at, bool revenge, int run, bool mine})> _feed = [];
  final _feats = Feats();
  double _respawnPoll = 0;
  GeoTracker? get _geo => _s?.geo; // the room's own
  double? _hitDir; // relative bearing of the last shooter, degrees
  double _hitDirT = 1;
  final Map<String, DateTime> _pings = {}; // enemies shown on radar after they fire
  DateTime _openedAt = DateTime.now();
  bool get _countingDown => _s != null && DateTime.now().difference(_openedAt).inMilliseconds < 3200;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    Sfx.instance.init();
    Bgm.instance.enter(this, _s == null ? Scene.training : Scene.battle);
    _motion.start();
    _loadDrone();
    _loadGear();
    if (_solo) SharedPreferences.getInstance().then((p) => _bestWave = p.getInt(_bestKey) ?? 0);
    _ticker = createTicker(_tick)..start();
    _startCamera();
    _s?.addListener(_onSession);
    _evSub = _s?.events.listen(_onEvent);
    if (_s != null) {
      if (_s!.mode == GameMode.hp && Ads.useShield()) _s!.plate(_s!.maxHp * Gear.shield.rule.power).catchError((_) {});
      for (final d in const [0, 1000, 2000]) {
        Future.delayed(Duration(milliseconds: d), () => mounted ? Sfx.instance.play('empty', volume: .9) : null);
      }
      Future.delayed(const Duration(milliseconds: 3000), () => mounted ? Sfx.instance.play('kill') : null);
    }
  }

  void _onSession() {
    if (!mounted) return;
    if (_s!.closed) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    } else if (_s!.state == 'lobby') {
      _toRoom();
    }
  }

  /// Hits worth coins and points: a health bar takes many more of them.
  int _paidHits(PlayerState me) => _s!.mode == GameMode.hp ? me.hits ~/ 5 : me.hits;
  int _paid(PlayerState me, bool won) => me.kills * RC.coinsPerKill + _paidHits(me) * RC.coinsPerHit + (won ? RC.coinsWin : RC.coinsPlay);

  void _toRoom() {
    if (_left) return;
    _left = true;
    Navigator.of(context).pop();
  }

  String _nameOf(String id) => _s?.players[id]?.name ?? '?';

  void _onEvent(MatchEvent e) {
    final s = _s!, thrown = e.gear;
    if (thrown != null) {
      if (e.to == s.myId) _struck(thrown, e);
      return;
    }
    final rare = Signature.byCode(e.weapon);
    if (e.kill && rare != null) _rareKill(rare, e);
    if (e.from != s.myId) _pings[e.from] = DateTime.now();
    if (e.to == s.myId) {
      _hurtT = 0;
      _quietSince = DateTime.now().millisecondsSinceEpoch;
      if (e.kill) _nemesis = e.from;
      Buzz.hurt();
      _hurtAmt = (0.2 + e.dmg / s.maxHp * 2).clamp(0.2, 0.55);
      final shooter = s.players[e.from], mine = _geo?.last;
      if (shooter != null && shooter.hasLoc && mine != null) {
        final b = Geo.bearing(mine.latitude, mine.longitude, shooter.lat!, shooter.lng!);
        _hitDir = Geo.angleDiff(b, _motion.heading);
        _hitDirT = 0;
      }
      if (e.weapon != 'GRENADE') _incoming(rare, e, located: shooter != null && shooter.hasLoc && mine != null);
      Sfx.instance.play('hurt', volume: .8);
      HapticFeedback.heavyImpact();
      final gren = e.weapon == 'GRENADE' ? 'gren_' : '';
      if (e.weapon == 'GRENADE') Sfx.instance.play('explosion', volume: .6);
      _say(t('$gren${e.kill ? 'killed_by' : 'hit_by'}', [_nameOf(e.from)]), kHudRed);
    }
    if (e.kill) {
      final f = _feats.kill(e.from, e.to, s.myId);
      _feed.insert(0, (from: _nameOf(e.from), to: _nameOf(e.to), weapon: e.weapon, at: DateTime.now(), revenge: f.revenge, run: f.run, mine: e.from == s.myId || e.to == s.myId));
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
    _s?.removeListener(_onSession);
    _motion.dispose();
    _humQuad.dispose();
    _humHeavy.dispose();
    for (final i in _droneArt.values) {
      i.dispose();
    }
    _solArt?.dispose();
    _place?.dispose();
    _placeDraw?.dispose();
    for (final i in _pics.values) {
      i.dispose();
    }
    _pics.clear();
    _cloud?.dispose();
    _helper?.dispose();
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
    // SOLO waits while a call or the notification shade covers the game
    if (state != AppLifecycleState.resumed && _s == null && (_cam != null || _camOff) && !_starting && !_showResults && !_paused && !_chance && _soloHp > 0) {
      _stopFire();
      setState(() => _paused = true);
    }
    if (state == AppLifecycleState.paused) {
      if (!_starting) _stopCamera();
    } else if (state == AppLifecycleState.resumed && _cam == null && !_starting && !(_solo && _showResults)) {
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
    if (_solo && !Settings.soloCamera) {
      try {
        final op = widget.op, draw = await SurroundPainter.load();
        mounted ? _placeDraw = draw : draw.dispose();
        final p = await _image(Surround.asset(op == null ? (_sol ? 0 : 5) : op.chapter - 1));
        mounted ? _place = p : p.dispose();
      } catch (_) {}
    }
    if (_sol) {
      try {
        final a = await _image('assets/soldier/soldier.webp', 3412), b = await load('assets/soldier/covers.webp');
        if (!mounted) {
          a.dispose();
          b.dispose();
          return;
        }
        _troop.onBoom = _boom;
        _solArt = a;
        _coverArt = b;
      } catch (_) {}
    }
    final run = _run;
    if (_sol && run == null) {
      try {
        final f = await _image(Gear.frag.image);
        mounted ? _pics['frag'] = f : f.dispose();
      } catch (_) {}
    }
    for (final a in {for (final p in run?.props ?? const <Prop>[]) p.art, if (_sol && (run == null || run.op.job == Job.boss)) 'elite'}) {
      try {
        final img = await load('assets/ops/$a.webp');
        if (!mounted) return img.dispose();
        _pics[a] = img;
      } catch (_) {}
    }
  }

  /// [wide]: decoded at this width, to save memory.
  Future<ui.Image> _image(String a, [int? wide]) async {
    final data = await rootBundle.load(a);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: wide);
    return (await codec.getNextFrame()).image;
  }

  Future<void> _loadGear() async {
    _throwing = [Gear.frag, Gear.smoke, Gear.flash, Gear.emp].firstWhere((g) => _count(g) > 0, orElse: () => Gear.frag);
    try {
      final i = await _image('assets/fx/smoke.webp');
      mounted ? _cloud = i : i.dispose();
      if (Wallet.stock(Gear.drone) == 0) return;
      final d = await _image(droneSprites['quad']!.asset);
      mounted ? _helper = d : d.dispose();
    } catch (_) {}
  }

  void _droneShot(Drone d) {
    if (!mounted) return;
    final view = _view;
    if (view == null) return;
    final rel = angleDiff(d.yaw, view.yaw);
    _hitDir = rel;
    _hitDirT = 0;
    final seen = _drill.muzzleOf(d, view);
    if (_tac.blind.on) return _wildShot(seen ?? Offset(view.size.width / 2, 0));
    // an unseen drone fires from its side of the screen edge
    final o = view.toward(d.yaw, d.elev);
    final from = seen ?? Offset(view.size.width * (.5 + o.dx * .6), view.size.height * (.5 + o.dy * .6));
    if (_atOurs(from, d.damage)) return;
    _enemyShot(from, d.damage, pan: math.sin(rel * math.pi / 180) * .8);
  }

  void _soldierShot(Soldier sd, bool hit) {
    final view = _view;
    if (!mounted || view == null) return;
    final rel = angleDiff(sd.yaw, view.yaw), pan = math.sin(rel * math.pi / 180) * .8;
    final o = view.toward(sd.yaw, -4);
    final from = _troop.muzzleOf(sd, view) ?? Offset(view.size.width * (.5 + o.dx * .6), view.size.height * (.5 + o.dy * .6));
    if (!hit || _tac.blind.on || _covered) return _wildShot(from);
    if (_atOurs(from, sd.damage * sd.burst / 1.15)) return;
    _hitDir = rel;
    _hitDirT = 0;
    _enemyShot(from, sd.damage, pan: pan);
  }

  /// Campaign: some of the fire goes to whom we guard. True when this did.
  bool _atOurs(Offset from, double damage) {
    final run = _run, view = _view, p = run?.pick();
    if (run == null || view == null || p == null) return false;
    final o = view.toward(p.yaw, -6);
    final to = p.aimPoint(view) ?? Offset(view.size.width * (.5 + o.dx * .7), view.size.height * (.5 + o.dy * .7));
    _beams.add(Beam(from, to, color: const Color(0xFFFF2E2E), width: 1.1));
    _impacts.add(Impact(to, hit: true, ring: false, color: const Color(0xFFFF5A3C)));
    Sfx.instance.play('enemy_laser', volume: .45, pan: math.sin(angleDiff(p.yaw, view.yaw) * math.pi / 180) * .7);
    run.struck(p, damage);
    return true;
  }

  /// Passes beside you.
  void _wildShot(Offset from) {
    final left = _rng.nextBool(), size = _view!.size;
    _beams.add(Beam(from, Offset(size.width * (left ? -.1 : 1.1), size.height * (.1 + _rng.nextDouble() * .7)), color: const Color(0xFFFF2E2E), width: 1.1, incoming: true));
    Sfx.instance.play('enemy_laser', volume: .3, pan: left ? -.7 : .7);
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
    _suffer(damage);
  }

  void _suffer(double damage) {
    damage *= _perks.taken;
    final stopped = math.min(_tac.shield, damage);
    _tac.shield -= stopped;
    _soloHp = math.max(0, _soloHp - (damage - stopped));
    _hurtAmt = 0.55;
    _hurtT = 0;
    _shakeAmt = math.min(14, _shakeAmt + 5 + damage * .3);
    Buzz.hurt();
    Sfx.instance.play('hurt');
    if (_soloHp <= 0) {
      if (_offerChance()) return;
      _soloDown();
    }
  }

  // ---- a second chance for an ad, once in a game of training
  // ---- survival: upgrades between waves, a crate for every boss
  final _perks = Perks();
  List<Perk>? _upgrades;
  int _restWave = 0;
  double _restT = 0;
  final List<Reward> _loot = []; // already in the wallet; shown at the end
  bool get _survival => _solo && widget.op == null && widget.trial == null;

  /// A wave was beaten: after some of them the player chooses an upgrade.
  void _rest(double dt) {
    if (!_survival || !(_sol ? _troop.resting : _drill.resting) || _soloWave == _restWave) return;
    if ((_restT += dt) < .9) return; // let the last one fall
    _restT = 0;
    _restWave = _soloWave;
    if (_soloWave % 5 == 0) {
      Ads.crate(_rng).then((p) => _loot.add(p == null ? xpReward(Ads.chestXp) : Reward.of(p)));
    }
    if (!Perks.after(_soloWave)) return;
    _stopFire();
    _aiming = false;
    Sfx.instance.play('reveal', volume: .6);
    setState(() => _upgrades = _perks.offer(_rng));
  }

  void _take(Perk p) {
    Sfx.instance.play('coin_get', volume: .7);
    setState(() {
      _perks.take(p);
      if (p == Perk.medic) _soloHp = math.min(DroneDrill.maxHp, _soloHp + DroneDrill.maxHp * .4);
      _troop.calm = _drill.calm = _perks.calm;
      _upgrades = null;
    });
  }

  int _dealt(num damage, {bool head = false}) => (damage * _perks.damage(head)).round();
  void _soloKill() {
    if (_perks.perKill > 0 && _soloHp > 0) _soloHp = math.min(DroneDrill.maxHp, _soloHp + _perks.perKill);
    _soloRareKill();
  }

  /// What is worth going on for: only things that are true.
  List<String> get _facts {
    if (!_survival) return const [];
    final w = _soloWave, crate = 5 - (w - 1) % 5; // waves to beat, this one too
    return [
      crate == 1 ? t('sv_boss_now') : t('sv_boss_in', [crate]),
      if (w > _bestWave) t('sv_record', [w]) else t('sv_best', [w, _bestWave]),
      if (_perks.total > 0) t('sv_keep', [_perks.total]),
    ];
  }

  void _boom(Nade n, bool shot) {
    final view = _view;
    if (view == null || !mounted) return;
    final p = n.at, at = n.on(view), rel = angleDiff(math.atan2(p.x, p.z) * 180 / math.pi, view.yaw);
    Sfx.instance.play('explosion', volume: shot ? .7 : 1, pan: math.sin(rel * math.pi / 180) * .7);
    if (at != null) _nadeFx.add((at: at, r: view.pixels(shot ? .8 : 1.1, math.max(1, n.dist)).clamp(40.0, 420.0), born: _clockT));
    if (!shot) {
      _hitDir = rel;
      _hitDirT = 0;
      if (_tac.blind.on || _covered) return;
      Buzz.boom();
      _shakeAmt = 30;
      return _suffer(n.damage);
    }
    _shakeAmt = math.min(14, _shakeAmt + 6);
    _hits++;
    for (final (s, dmg) in _troop.blast(p.x, p.z)) {
      final kill = _troop.hurt(s, dmg), q = _troop.placeOf(s, view)?.fromMetres(const Offset(0, 1.6));
      if (q != null) _addDmg(dmg, kill: kill, at: q);
      if (kill) _soloKill();
    }
  }

  final List<({Offset at, double r, double born})> _nadeFx = [];

  bool _chance = false, _revived = false;
  double _backIn = 0; // seconds until the fight goes on
  double _played = 0; // seconds of real fighting, without pauses and ads

  bool _offerChance() {
    if (_revived || widget.trial != null || !Ads.offers(AdSpot.revive)) return false;
    _stopFire();
    _aiming = false;
    setState(() => _chance = true);
    return true;
  }

  void _endChance() {
    setState(() => _chance = false);
    _run != null && _run.lost != null ? _endOp() : _soloDown();
  }

  Future<void> _getUp() async {
    if (!mounted) return;
    final part = Ads.rules[AdSpot.revive]!.reward.clamp(1, 100) / 100;
    setState(() {
      _revived = true;
      _chance = false;
      _soloHp = math.max(_soloHp, DroneDrill.maxHp * part);
      _run?.save(part);
      _backIn = 3;
      _tac.blind.start(2.5); // a moment to find them again
    });
  }

  /// SOLO: the game is over.
  void _soloDown() {
    if (_showResults) return;
    if (_run != null) {
      _run.lost = Loss.down;
      return _endOp();
    }
    _stopFire();
    _coinsWon = _paySolo();
    _saveBest();
    setState(() => _showResults = true);
    _stopCamera();
    if (_loot.isNotEmpty) Future.delayed(const Duration(milliseconds: 1200), () => mounted ? showReveal(context, _loot) : null);
  }

  /// Campaign: the mission is over, one way or the other.
  void _endOp() {
    final run = _run!, op = run.op;
    if (_showResults) return;
    _stopFire();
    _aiming = false;
    final r = _opEnd = OpResult(
      hp: _soloHp / DroneDrill.maxHp, guarded: run.guarded?.hp ?? 1, secs: run.time, heads: _heads, hits: _hits, shots: _shots, hostagesHit: run.hostagesHit, killed: _soloKilled);
    final pay = run.lost == null ? Ops.won(op, r) : null;
    if (pay == null) Ops.lost(op);
    Insights.event('mission_end', {'mission': op.id, 'won': pay == null ? 0 : 1});
    _seasonWon = Season.played({'solo': _soloKilled, 'head': _heads, if (pay != null) 'ops': 1}, _soloKilled * 4 + (pay == null ? 0 : 30), solo: true) + (Season.on ? pay?.xp ?? 0 : 0);
    Season.bonus(pay?.xp ?? 0);
    _coinsWon = _bonusPaid + (pay?.coins ?? 0) + Season.missionCoins;
    _opPay = pay;
    Sfx.instance.play(pay != null ? 'reveal' : 'hurt', volume: .8);
    setState(() => _showResults = true);
    _stopCamera();
    if (pay != null && pay.prizes.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 1700), () => mounted ? showReveal(context, Reward.all(pay.prizes)) : null);
    }
  }

  int get _soloCoins => (_solo
      // a long run pays, but slower than the short soldier drill per kill
      ? _soloKilled * 3 + _soloWave * 8 + _heads
      : 0).clamp(0, 400);

  /// What the run paid in the end, with the bonuses already given on the way.
  int _paySolo() {
    if (widget.trial == null) _seasonWon = Season.played({'solo': _soloKilled, 'wave': _soloWave, 'head': _heads}, Season.forSolo(_soloKilled, _soloWave), solo: true);
    return widget.trial == null ? _bonusPaid + Season.missionCoins + Wallet.earn(_soloCoins) : 0;
  }

  void _saveBest() {
    Insights.event('survival_end', {'kind': _sol ? 'soldiers' : 'drones', 'wave': _sol ? _troop.wave : _drill.wave});
    if (widget.trial != null || widget.op != null) return;
    // also sent when it is only as good: the last time there may have been no network
    if (_soloWave > 0 && _soloWave >= _bestWave) Standings.survived(name: widget.playerName, wave: _soloWave, soldiers: _sol);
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
      _tac.newWave();
      if (_soloWave > 1 && _soloHp > 0) _soloHp = math.min(DroneDrill.maxHp, _soloHp + _perks.perWave);
      _tac.shield = math.max(_tac.shield, DroneDrill.maxHp * _perks.plate);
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
      _zoom += (_zoomTo - _zoom) * math.min(1, dt * 14);
      _light.tick(dt);
      // found out only now that this phone cannot feel turning
      if (_cam == null && !_starting && _error == null && !Settings.soloCamera && _motion.steered && !_paused && !_chance && !_showResults && _soloHp > 0) _startCamera();
      if (_cam != null && !_watching && (_motion.steered || (_looks < 3 && now.inMilliseconds >= _lookAt))) {
        // a few looks when the game opens; more would only heat the phone
        _looks++;
        _lookAt = now.inMilliseconds + 1500;
        _watchPicture();
      }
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
    var playing = _s == null && !_paused && !_chance && _upgrades == null && !_showResults && _soloHp > 0 && (_cam != null || _camOff) && _motionReady;
    if (playing && _backIn > 0) {
      _backIn = math.max(0, _backIn - dt);
      playing = false;
    }
    if (playing && widget.trial == null && Ads.useShield()) _tac.shield = DroneDrill.maxHp * Gear.shield.rule.power;
    if (_solo) _droneSounds(dt, playing);
    if (_tray && (_trayT += dt) > 5) _tray = false;
    _tacTick(dt, playing);
    if (playing && !_tac.stun.on) {
      if (_sol) {
        _troop.tick(dt, _view!, _soldierShot, onStep: _boot);
      } else {
        _drill.tick(dt, _view!, _droneShot);
      }
    }
    if (playing) {
      _played += dt;
      _rest(dt);
    }
    if (_nadeFx.isNotEmpty) _nadeFx.removeWhere((b) => _clockT - b.born > .7);
    if (playing && _run != null) {
      _run.tick(dt, _view!);
      if (_run.over) {
        final saved = const {Loss.post, Loss.medic}.contains(_run.lost) && _offerChance();
        if (!saved) _endOp();
      }
      if (_covered) _stopFire();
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
        Insights.event('match_end', {'mode': _s!.mode.name, 'players': _s!.players.length, 'won': won ? 1 : 0});
        _stopFire();
        _xpWon = Progress.forMatch(kills: me.kills, hits: _paidHits(me), won: won, revenges: _feats.revenges);
        final before = Progress.rankOf(Progress.xp.value);
        Progress.add(_xpWon);
        Honour.ended(won: won, others: [for (final p in _s!.players.values) if (p.id != me.id) p.id]);
        Standings.record(name: me.name, kills: me.kills, hits: me.hits, won: won);
        if (Progress.rankOf(Progress.xp.value) > before) _promoted();
        _seasonWon = Season.played({'match': 1, 'kill': me.kills, 'win': won ? 1 : 0, 'hit': _hits, 'head': _heads}, _xpWon);
        _s!.finish(shots: _shots, landed: _hits, heads: _heads).catchError((_) {});
        _coinsWon = Season.missionCoins + Wallet.earn(_paid(me, won));
      }
    }
    if (_s != null && _s!.state == 'playing' && _recorded) {
      _recorded = false;
      _freshMatch();
    }
    _sendHits();
    _heal(dt);
    final alive = _s?.me?.alive ?? true;
    if (alive != _wasAlive) _tac.newLife();
    if (alive && !_wasAlive) _grenades = Store.grenadesPerLife;
    _wasAlive = alive;
    _respawnPoll += dt;
    if (_respawnPoll > 0.5) {
      _respawnPoll = 0;
      _s?.respawnIfDue();
    }
    // the solo results cover everything: nothing below them has to be drawn
    if (mounted && !(_solo && _showResults)) setState(() {});
  }

  /// AIM, grenade and FIRE stand at the sides: no enemy marker goes there.
  EdgeInsets _markerRoom(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return EdgeInsets.fromLTRB(pad.left + (weapon.scopeZoom > 0 ? 198 : 118), 40, pad.right + 128, 40);
  }

  bool get _motionReady => !_solo || (_view != null && _motion.ready);

  Future<void> _startCamera() async {
    if (_starting) return;
    if (_camOff) {
      _maxZoom = 8;
      return;
    }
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
      if (!_solo && !await Eye.start(_onSighting)) await ctrl.startImageStream(_onFrame);
      // closed meanwhile, or the solo game is over and its results cover everything
      if (!mounted || (_solo && _showResults)) {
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
  /// phones without a gyroscope also the turning. Every picture costs the
  /// phone a lot, so for the light alone one is taken now and then.
  Future<void> _watchPicture() async {
    final cam = _cam;
    if (cam == null) return;
    _watching = true;
    var enough = false;
    final open = Stopwatch()..start();
    try {
      await cam.startImageStream((img) {
        if (enough || !identical(cam, _cam)) return;
        // A picture left over from the last look can come before this one is
        // really open. Closing then would be too early, and it would stay open.
        if (!_motion.steered && open.elapsedMilliseconds < 500) return;
        final input = cam.description, p = img.planes.first;
        if (!_motion.steered) {
          enough = true;
          _restPicture(cam);
        }
        final now = DateTime.now();
        if (now.difference(_lightAt).inMilliseconds > 200) {
          _lightAt = now;
          (Platform.isAndroid ? _light.nv21 : _light.bgra)(p.bytes, img.width, img.height, p.bytesPerRow);
        }
        if (!_motion.steered) return;
        final flipped = (input.sensorOrientation - 90 + 360) % 360 == 180;
        _turn.frame(p.bytes, img.width, img.height, p.bytesPerRow, fov: cameraFov, flipped: flipped, zoom: _zoomTo);
      });
    } catch (_) {
      // without it the enemies in front can still be played by tilting
      if (!_motion.steered) _watching = false;
    }
  }

  Future<void> _restPicture(CameraController cam) async {
    try {
      if (cam.value.isStreamingImages) await cam.stopImageStream();
    } catch (_) {}
    if (identical(cam, _cam)) _watching = false;
    FocusMode.tidy();
  }

  Future<void> _stopCamera() async {
    final c = _cam;
    _cam = null;
    _watching = false;
    _turn.reset();
    if (!_solo) await Eye.stop();
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }

  // ---------------- detection ----------------

  void _onSighting(Sighting s) {
    if (mounted) _seen(s.people, s.size, s.ageMs, s.outline);
  }

  void _seen(List<Target> people, Size size, int ageMs, [Outline? outline]) {
    final now = DateTime.now().millisecondsSinceEpoch, taken = now - ageMs;
    final slid = _takenAt == 0 ? Offset.zero : _motion.slide(size, now - _takenAt, ageMs, zoom: _zoomTo);
    _track.update(people, now, taken: taken, slid: slid, outline: outline, high: size.height);
    _imgSize = size;
    _outline = outline;
    _takenAt = taken;
  }

  /// The picture that was searched is older than the one on the screen: how far
  /// everything has moved since, and for how long people went on walking.
  ({Offset slid, double walked}) _since() {
    final ago = DateTime.now().millisecondsSinceEpoch - _takenAt;
    return (slid: _motion.slide(_imgSize, ago, 50, zoom: _zoomTo), walked: ((ago - 50) / 1000).clamp(0.0, .2));
  }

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
        final t = Target.fromPose(pose, upright);
        if (t != null) {
          if (_s != null && t.torso != null) t.shirt = _sampleColor(img, t.torso!, rot);
          if (_s != null && t.thigh != null) t.legs = _sampleColor(img, t.thigh!, rot);
          targets.add(t);
        }
      }
      if (mounted) _seen(targets, upright, DateTime.now().difference(now).inMilliseconds + 45);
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

  /// Who the person in the picture is, out of everybody on the field: by where
  /// the phones are (GPS and compass) and by shirt colour.
  ({String? id, Sure sure}) _who(Target t) {
    final s = _s!, me = s.me, mine = _geo?.last;
    final all = <Suspect>[];
    for (final p in s.players.values) {
      if (p.id == s.myId) continue;
      final ours = s.teams && me != null && p.team == me.team;
      if (!p.online && (ours || !p.alive)) continue; // gone home
      if (s.reach(p.id).near == Near.far) continue; // not in this place at all
      double? off;
      if (mine != null && _motion.hasCompass && p.hasLoc && (Net.now() - p.locTs).abs() < 8000) {
        final d = Geo.distance(mine.latitude, mine.longitude, p.lat!, p.lng!);
        final err = mine.accuracy + (p.acc ?? 10) + 2;
        final diff = Geo.angleDiff(Geo.bearing(mine.latitude, mine.longitude, p.lat!, p.lng!), _motion.heading).abs();
        // allowed cone: GPS uncertainty seen from this distance + compass error
        final cone = d <= err ? 180.0 : (math.atan(err / d) * 180 / math.pi + 25).clamp(25.0, 90.0);
        if (diff > cone) continue; // cannot be there
        off = diff / cone;
      }
      all.add(Suspect(p.id, p.shirt, ours: ours, out: !ours && !p.alive, off: off, legs: p.legs, shoes: p.shoes));
    }
    return Who.of(t.shirt, all, legs: t.legs, shoes: t.shoes);
  }

  /// The enemy to hurt, or why nobody is.
  ({String? id, String? reason}) _pickVictim(Target t) {
    final w = _who(t);
    if (w.sure == Sure.enemy && _s!.reach(w.id!).near != Near.close) return (id: null, reason: tr('why_noloc', [_nameOf(w.id!)]));
    if (w.sure == Sure.nobody) {
      for (final p in _s!.players.values) {
        final r = _s!.reach(p.id);
        if (p.id != _s!.myId && p.online && r.near == Near.far) return (id: null, reason: tr('why_far', [far(r.metres)]));
      }
    }
    return switch (w.sure) {
      Sure.enemy => (id: w.id, reason: null),
      Sure.ours => (id: null, reason: tr('friendly')),
      Sure.out => (id: null, reason: tr('already_out')),
      Sure.unsure => (id: null, reason: tr('not_sure')),
      Sure.nobody => (id: null, reason: tr('no_enemy_dir')),
    };
  }

  /// Everybody to mark on the screen: people in the picture by name, and rivals
  /// the camera does not see over the place their phone reports.
  List<Mark> _marks(Size sz) {
    final s = _s;
    if (s == null || s.state != 'playing' || _tac.smoke.on || _tac.blind.on || _tac.emp.on) return const [];
    final out = <Mark>[], seen = <String>{};
    if (!_imgSize.isEmpty) {
      final k = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height), mid = Offset(_imgSize.width / 2, _imgSize.height / 2), since = _since();
      for (final t in _targets) {
        final w = _who(t), moved = since.slid + t.speed * since.walked;
        Offset at(Offset p) => (p + moved - mid) * k + sz.center(Offset.zero);
        if (w.id == null || w.sure == Sure.out) continue;
        seen.add(w.id!);
        out.add(Mark.seen(Rect.fromPoints(at(t.body.topLeft), at(t.body.bottomRight)), w.id == _feats.owed(s.myId) ? tr('pay_back', [_nameOf(w.id!)]) : _nameOf(w.id!), enemy: w.sure == Sure.enemy));
      }
    }
    final mine = _geo?.last;
    if (mine == null || !_motion.hasCompass) return out;
    final focal = _zoom * sz.width / 2 / math.tan(cameraFov / 2 * math.pi / 180);
    for (final p in s.players.values) {
      if (p.id == s.myId || !p.alive || !p.online || !p.hasLoc || seen.contains(p.id)) continue;
      if ((s.teams && p.team == s.me?.team) || (Net.now() - p.locTs).abs() > 8000 || s.reach(p.id).near != Near.close) continue;
      final d = Geo.distance(mine.latitude, mine.longitude, p.lat!, p.lng!);
      // so near, the two positions say nothing about the direction
      if (d < (mine.accuracy + (p.acc ?? 10)) * 1.2) continue;
      final rel = Geo.angleDiff(Geo.bearing(mine.latitude, mine.longitude, p.lat!, p.lng!), _motion.heading);
      if (rel.abs() > cameraFov / 2 / _zoom) continue;
      out.add(Mark.near(sz.width / 2 + focal * math.tan(rel * math.pi / 180), '~${d.round()}m'));
    }
    return out;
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

  /// The person under the crosshair (screen centre = image centre).
  ({Target t, HitZone zone})? _aimed([Offset screenOffset = Offset.zero]) {
    if (_imgSize.isEmpty) return null;
    final since = _since();
    final sz = MediaQuery.of(context).size;
    final scale = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height);
    final c = Offset(_imgSize.width / 2, _imgSize.height / 2) + screenOffset / scale - since.slid;
    ({Target t, HitZone zone})? best;
    for (final t in _targets) {
      final z = t.zoneAt(c - t.speed * since.walked, _outline);
      if (z == null) continue;
      if (z == HitZone.head) return (t: t, zone: z);
      if (best == null || t.body.width * t.body.height < best.t.body.width * best.t.body.height) best = (t: t, zone: z);
    }
    return best;
  }

  /// For play-tests: what a shot at nobody met.
  String _missed() {
    if (_targets.isNotEmpty) return t('why_beside');
    return t(_track.at(DateTime.now().millisecondsSinceEpoch).isNotEmpty ? 'why_unsure' : 'why_none');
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
    final w = weapon;
    final now = DateTime.now();
    if (_covered || _reloading || now.difference(_lastShot).inMilliseconds < w.fireMs) return;
    if (_s != null && (_s!.state != 'playing' || _s!.me?.alive == false || _countingDown)) return;
    if ((_ammo[w.id] ?? 0) <= 0) {
      Sfx.instance.play('empty', volume: .7);
      _reload();
      return;
    }
    _lastShot = now;
    _ammo[w.id] = _ammo[w.id]! - 1;
    _shots++;
    _tray = false; // out of the way of the fight
    Sfx.instance.play(w.id);
    if (_rare != null) Sfx.instance.play('sig_${_rare.id}', volume: w.auto ? .4 : .75);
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
    final radius = (_scoped ? .5 : (_ads ? w.adsSpread : w.hipSpread)) + _spread * (_scoped ? .3 : .6);
    Offset rnd(double r) {
      final ang = _rng.nextDouble() * math.pi * 2;
      final d = math.sqrt(_rng.nextDouble()) * r;
      return Offset(math.cos(ang) * d, math.sin(ang) * d);
    }

    _spread = math.min(28, _spread + (_ads ? 3 : 7) * (w.damage >= 50 ? 2 : 1));
    _shakeAmt = math.min(12, _shakeAmt + w.recoilKick * 80);

    // trace the shot (or each shotgun pellet) and draw a laser for each
    final Map<Target, List<HitZone>> hitsOn = {};
    final sway = _sway, center = MediaQuery.of(context).size.center(sway);
    final Map<Drone, int> droneDmg = {};
    final Map<Soldier, int> solDmg = {};
    final Set<Soldier> solHead = {};
    var coverHit = false, precise = false;
    Prop? ours; // one of our people in the way of the shot
    for (var i = 0; i < w.pellets; i++) {
      final off = rnd(w.pellets > 1 ? (_ads ? w.adsSpread : w.hipSpread) : radius);
      final own = _run?.props.where((p) => p.at(center + off, _view!)).firstOrNull;
      var dr = _s == null && !_sol ? _drill.at(center + off, _view!) : null;
      var met = _sol ? _troop.at(center + off, _view!) : null;
      if (own != null && own.dist < (dr?.dist ?? met?.s?.dist ?? met?.cover?.dist ?? 99)) {
        ours = own;
        dr = null;
        met = null;
      }
      if (met?.nade case final n?) {
        _troop.pop(n);
        precise = true;
        _impacts.add(Impact(center + off, hit: true, ring: true, color: _beamColor, style: _style));
        break;
      }
      final so = met?.s;
      if (so != null) {
        final dmgS = (w.damage * (met!.head ? w.headMult : 1.0) * (w.pellets > 1 ? 1 : 2)).round();
        solDmg[so] = (solDmg[so] ?? 0) + dmgS;
        if (met.head) solHead.add(so);
      }
      if (met?.cover != null) coverHit = true;
      final a = _solo ? null : _aimed(off + sway);
      if (dr != null && _drill.onEye(dr, center + off, _view!)) precise = true;
      if (dr != null) droneDmg[dr] = (droneDmg[dr] ?? 0) + w.damage * (w.pellets > 1 ? 1 : 2);
      if (a != null) hitsOn.putIfAbsent(a.t, () => []).add(a.zone);
      if (i < 4) {
        _beams.add(Beam(_wc.muzzle, center + off, color: _beamColor, style: _style, width: w.pellets > 1 ? 0.6 : (w.damage >= 50 ? 1.6 : 1.0)));
        _impacts.add(Impact(center + off, hit: a != null || dr != null || so != null || met?.cover != null, ring: dr != null || so != null, color: _beamColor, style: _style));
      }
    }
    if (ours != null && _run!.friendly(ours)) {
      _say(t('friendly'), kHudRed);
      Buzz.hurt();
      Sfx.instance.play('hurt', volume: .7);
    }
    if (_solo && _streak.shot(precise: precise || solHead.isNotEmpty)) {
      // paid on the spot, and only what the free coin limit still allows is shown
      final got = widget.trial == null ? Wallet.earn(PrecisionStreak.coins) : 0;
      _bonusPaid += got;
      if (got > 0) {
        _bonusAt = center;
        _bonusT = 0;
        Sfx.instance.play('coin_get', volume: .8);
      }
      _say(got > 0 ? t('precision', [got]) : t('precision', ['']).replaceAll('+', '').trim(), kHudGold);
    }
    if (coverHit) Sfx.instance.play('cover_hit', volume: .5);
    if (solDmg.isNotEmpty) {
      _hits++;
      for (final e in solDmg.entries) {
        final sd = e.key;
        final head = solHead.contains(sd);
        if (head) _heads++;
        final killed = _troop.hurt(sd, _dealt(e.value, head: head));
        if (killed) {
          Buzz.kill();
          _soloKill();
        }
        _hitMarker(killed, head);
      }
    }
    if (droneDmg.isNotEmpty) {
      _hits++;
      for (final e in droneDmg.entries) {
        final d = e.key;
        final killed = _drill.hurt(d, _dealt(e.value, head: precise));
        final pan = _panOf(d, _view!);
        Sfx.instance.play('drone_zap', volume: .55, pan: pan);
        if (killed) {
          Sfx.instance.play('drone_down', volume: (4 / d.dist).clamp(.45, 1), pan: pan);
          _soloKill();
          Buzz.kill();
        }
        _hitT = 0;
        _hitKill = killed;
      }
    }
    if (Settings.why && !_solo && hitsOn.isEmpty) ShotLog.add(_missed());
    if (hitsOn.isNotEmpty) {
      // the target that took the most pellets
      final t = hitsOn.keys.reduce((x, y) => hitsOn[x]!.length >= hitsOn[y]!.length ? x : y);
      final zones = hitsOn[t]!;
      final now = DateTime.now().millisecondsSinceEpoch, full = _s?.maxHp ?? Combat.hp;
      final near = Combat.nearness(t.shoulders / _imgSize.height, _zoomTo);
      final dmg = zones.fold<double>(0, (sum, z) => sum + Combat.damage(w, z, near: near, full: full));
      final head = zones.contains(HitZone.head);
      final zone = head ? HitZone.head : (zones.contains(HitZone.body) ? HitZone.body : zones.first);
      final pick = _s == null ? null : _pickVictim(t);
      if (pick == null || pick.id != null) {
        _hits++;
        if (head) _heads++;
      }
      if (pick != null) {
        final victim = pick.id;
        if (Settings.why) ShotLog.add(victim == null ? pick.reason ?? '' : '${tr('why_hit', [_nameOf(victim), zone.label])}  ${(t.sure * 100).round()}%  ~${_s!.reach(victim).metres.round()}m');
        if (victim == null) {
          _say(pick.reason ?? '', kHudDim);
        } else {
          _hitMarker(false, head);
          if (_s!.mode == GameMode.hits) {
            if (_book.count(victim, now)) _book.add(victim, dmg, zone, now, sure: t.sure);
          } else {
            final through = _book.allow(victim, dmg, full, now);
            if (through > 0) {
              _addDmg(math.max(1, through.round()), head: head);
              _book.add(victim, through, zone, now, sure: t.sure);
            }
          }
          _say(zone.label, head ? kHudRed : kHudWhite);
        }
      }
    }
    if (_ammo[w.id] == 0) {
      Future.delayed(const Duration(milliseconds: 250), _reload);
    }
  }

  void _reload() {
    final w = weapon;
    if (_tac.emp.on) return _say(t('fx_jam'), const Color(0xFF7CC8FF));
    if (_reloading || _ammo[w.id] == w.mag || (_reserve[w.id] ?? 0) <= 0) return;
    _stopFire();
    _setLook(_Look.hip);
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
      if (!_aiming) _setLook(_held); // still holding the button
    });
  }

  /// Working the pump or bolt between shots: heard and felt.
  void _work(String sound) {
    if (!mounted || _reloading) return;
    Sfx.instance.play(sound, volume: .9);
    Buzz.click();
  }

  /// The AIM or SCOPE button went down, or was let go (hip).
  void _hold(_Look l) {
    _held = l;
    if (l != _Look.hip) Tap.click();
    if (!_reloading && !_aiming) _setLook(l);
  }

  Future<void> _setLook(_Look l) async {
    if (l == _look) return;
    _look = l;
    _wc.setAds(l == _Look.aim);
    try {
      await _cam?.setZoomLevel(_zoomTo);
    } catch (_) {}
  }

  /// Sends what was gathered, a few times a second.
  void _sendHits() {
    final s = _s;
    if (s == null) return;
    for (final e in _book.due(DateTime.now().millisecondsSinceEpoch).entries) {
      final b = e.value;
      s.hit(to: e.key, sure: b.sure, zone: b.zone, damage: b.damage, hits: b.hits, weapon: weapon.code, beam: Settings.laser).then((kill) {
        if (kill && mounted) {
          _hitMarker(true, b.zone == HitZone.head);
          _tookDown(e.key);
        }
      }).catchError((_) {});
    }
  }

  /// I took somebody down: more than a kill when it pays back, or goes on.
  void _tookDown(String id) {
    final f = _feats.mine, name = _nameOf(id);
    if (f.revenge) {
      _say(t('revenge_kill', [name]), kHudGold);
      Sfx.instance.play('reveal', volume: .7);
    } else if (f.run >= 3) {
      _say(t('kill_run', [f.run]), kHudGold);
    } else {
      _say('${tr('eliminated')}  $name', kHudRed);
    }
  }

  /// Out of the line of fire for a while: health comes back slowly.
  void _heal(double dt) {
    final s = _s, me = s?.me;
    if (s == null || me == null || s.state != 'playing' || s.mode != GameMode.hp || !me.alive || Combat.healPerSecond <= 0) return;
    if ((DateTime.now().millisecondsSinceEpoch - _quietSince) / 1000 < Combat.healAfter || me.hp >= s.maxHp * Combat.healUpTo) return;
    _healIn -= dt;
    if (_healIn > 0) return;
    _healIn = 1;
    s.heal(s.maxHp * Combat.healPerSecond).catchError((_) {});
  }

  /// A rematch in the same screen: start clean, with the countdown.
  void _freshMatch() {
    _openedAt = DateTime.now();
    _nemesis = null;
    _feats.clear();
    _shots = _hits = _heads = 0;
    _grenades = Store.grenadesPerLife;
    _book.clear();
    _feed.clear();
    _pings.clear();
    _ammo[weapon.id] = weapon.mag;
    _tac.clear();
    _killFx.clear();
    for (final d in const [0, 1000, 2000]) {
      Future.delayed(Duration(milliseconds: d), () => mounted ? Sfx.instance.play('empty', volume: .9) : null);
    }
    Future.delayed(const Duration(milliseconds: 3000), () => mounted ? Sfx.instance.play('kill') : null);
  }

  /// A new rank is shown like any other thing that was won.
  void _promoted() => Future.delayed(const Duration(milliseconds: 2600), () {
        if (mounted && _s?.state == 'ended') showReveal(context, [rankReward(Progress.xp.value)]);
      });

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
    if (s.mode == GameMode.hp) return (me.hp / s.maxHp).clamp(0.0, 1.0);
    return (1 - me.hitsTaken / math.max(1, s.target)).clamp(0.0, 1.0);
  }

  /// Damage the armour plate still takes, and that as a part of a new one.
  double get _plateHp => _solo ? _tac.shield : (_s!.me?.shield ?? 0).toDouble();
  double get _plate => (_plateHp / math.max(1, (_solo ? DroneDrill.maxHp : _s!.maxHp) * Gear.shield.rule.power)).clamp(0.0, 1.0);

  String get _healthLabel {
    final s = _s, me = s?.me;
    if (s == null) return '${_soloHp.ceil()}';
    if (me == null) return '100';
    if (s.mode == GameMode.hp) return '${me.hp.ceil()}';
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

  /// Grenades of the old unlock come free every life; the rest is bought.
  bool get _freeFrag => Store.grenadesUnlocked && _grenades > 0;
  int _count(Gear g) => g == Gear.frag && Store.grenadesUnlocked ? _grenades + Wallet.stock(g) : Wallet.stock(g);
  bool _mayUse(Gear g) => _count(g) > 0 && (_tac.canUse || (g == Gear.frag && _freeFrag));

  String get _limitText => t(_solo ? 'gear_wave' : 'gear_limit', [GearRule.perLife]);

  bool _spend(Gear g) {
    if (g == Gear.frag && _freeFrag) {
      _grenades--;
      Season.played(const {'gear': 1}, 0);
      return true;
    }
    if (!_tac.canUse || !Wallet.take(g)) return false;
    _tac.used++;
    Season.played(const {'gear': 1}, 0);
    return true;
  }

  Map<Gear, int> get _bag => {
        for (final g in Gear.values)
          if (_count(g) > 0) g: _count(g),
      };

  bool get _canGear => _canAct && !_paused && !_showResults && (!_solo || (_view != null && _soloHp > 0));
  bool get _canThrow => _grenade == null && _mayUse(_throwing) && _canGear;

  void _pick(Gear g) {
    Tap.click();
    _tray = false;
    if (g.thrown) {
      _throwing = g;
      return;
    }
    if (!_canGear) return;
    if (!_mayUse(g)) return _say(_limitText, kHudGold);
    final s = _s;
    if (g.needsHealth && s != null && s.mode != GameMode.hp) return _say(t('only_hp'), kHudGold);
    final full = _solo ? DroneDrill.maxHp.toDouble() : s!.maxHp.toDouble(), hp = _solo ? _soloHp : s!.me?.hp ?? full;
    if (g == Gear.medkit && hp >= full) return _say(t('hp_full'), kHudGold);
    if (!_solo && g == Gear.radar && _geo?.last == null) return _say(t('no_gps'), kHudGold);
    if (!_spend(g)) return;
    Sfx.instance.play('gear_${g.name}', volume: .85);
    Buzz.click();
    final rule = g.rule;
    switch (g) {
      case Gear.shield:
        _solo ? _tac.shield = full * rule.power : s!.plate(full * rule.power).catchError((_) {});
      case Gear.medkit:
        _solo ? _soloHp = math.min(full, _soloHp + full * rule.power) : s!.heal(full * rule.power, upTo: full).catchError((_) {});
      case Gear.drone:
        _tac.drone.start(rule.secs);
      case Gear.radar:
        _tac.radar.start(rule.secs);
      default:
    }
    _say(g.title, kHudGreen);
  }

  /// Enemies the scanner or the drone sees, nearest first.
  List<(String?, Object?, Blip)> _found() {
    final out = <(String?, Object?, Blip)>[];
    if (_solo) {
      final v = _view;
      if (v == null) return out;
      if (_sol) {
        for (final e in _troop.soldiers) {
          if (e.alive) out.add((null, e, (rel: angleDiff(e.yaw, v.yaw), dist: e.dist)));
        }
      } else {
        for (final e in _drill.drones) {
          if (e.alive) out.add((null, e, (rel: angleDiff(e.yaw, v.yaw), dist: e.dist)));
        }
      }
    } else {
      final s = _s!, mine = _geo?.last;
      if (mine == null) return out;
      for (final p in s.players.values) {
        if (p.id == s.myId || !p.alive || !p.online || !p.hasLoc || s.reach(p.id).near != Near.close || (Net.now() - p.locTs).abs() > 15000 || (s.teams && p.team == s.me?.team)) continue;
        out.add((p.id, null, (rel: Geo.angleDiff(Geo.bearing(mine.latitude, mine.longitude, p.lat!, p.lng!), _motion.heading), dist: Geo.distance(mine.latitude, mine.longitude, p.lat!, p.lng!))));
      }
    }
    return out..sort((a, b) => a.$3.dist!.compareTo(b.$3.dist!));
  }

  void _tacTick(double dt, bool playing) {
    _killFx.removeWhere((k) => k.t >= 1);
    if (_solo && !playing) return;
    _tac.tick(dt);
    if (!_canAct || !_tac.droneFires(dt)) return;
    if (!_solo) return _droneAtSeen();
    final found = _found();
    if (found.isEmpty) return;
    final (_, foe, blip) = found.first;
    final size = MediaQuery.of(context).size, from = HelperDrone.at(size, _tac.drone);
    // toward the enemy: at it when it's in the picture, else out of that side
    final a = (blip.rel - 90) * math.pi / 180;
    var to = size.center(Offset.zero) + Offset(math.cos(a), math.sin(a)) * size.width * .62;
    final v = _view;
    if (foe is Drone && v != null) to = _drill.placeOf(foe, v)?.center ?? to;
    if (foe is Soldier && v != null) to = _troop.placeOf(foe, v)?.fromMetres(const Offset(0, 1.1)) ?? to;
    _beams.add(Beam(from, to, color: const Color(0xFF39FF88), width: .9));
    Sfx.instance.play('enemy_laser', volume: .4, pan: .3);
    if (foe is Drone) {
      if (_drill.hurt(foe, (Gear.drone.rule.power * 600).round())) {
        Sfx.instance.play('drone_down', volume: .7);
        _hitMarker(true);
      }
    } else if (foe is Soldier) {
      if (_troop.hurt(foe, (Gear.drone.rule.power * 600).round())) _hitMarker(true);
    }
  }

  /// In a match my drone shoots only at somebody the camera sees.
  void _droneAtSeen() {
    final s = _s!, size = MediaQuery.of(context).size;
    if (s.mode != GameMode.hp) return;
    for (final (t, _) in _targetsNear(size.center(Offset.zero), size.width)) {
      final id = _pickVictim(t).id;
      if (id == null) continue;
      _beams.add(Beam(HelperDrone.at(size, _tac.drone), _onScreen(t.anchor), color: const Color(0xFF39FF88), width: .9));
      Sfx.instance.play('enemy_laser', volume: .4, pan: .3);
      s.hit(to: id, sure: t.sure, zone: HitZone.body, damage: s.maxHp * Gear.drone.rule.power, weapon: 'DRONE').then((kill) {
        if (kill && mounted) _hitMarker(true);
      }).catchError((_) {});
      return;
    }
  }

  /// Something landed on me.
  void _struck(Gear g, MatchEvent e) {
    if (_s?.me?.alive == false) return;
    final secs = (e.secs > 0 ? e.secs : g.rule.secs).clamp(0.0, 30.0);
    switch (g) {
      case Gear.smoke:
        _tac.smoke.start(secs);
      case Gear.flash:
        _tac.flash.start(secs);
      case Gear.emp:
        _tac.emp.start(secs);
        if (_scoped) _setLook(_Look.hip);
      default:
        return;
    }
    Sfx.instance.play('gear_${g.name}');
    Buzz.hurt();
    _say(t('fx_${g.name}', [_nameOf(e.from)]), kHudWhite);
  }

  /// The shot that hit me, seen coming from its shooter in their own beam.
  void _incoming(Signature? rare, MatchEvent e, {required bool located}) {
    final size = MediaQuery.of(context).size;
    final a = ((located ? _hitDir ?? 0 : 0) - 90) * math.pi / 180;
    final from = located && (_hitDir ?? 0).abs() < 30 ? Offset(size.width * (.5 + (_hitDir ?? 0) / kHFov), size.height * .42) : size.center(Offset.zero) + Offset(math.cos(a) * size.width * .6, math.sin(a) * size.height * .6);
    _beams.add(Beam(from, Offset(size.width * (.42 + _rng.nextDouble() * .16), size.height * 1.05),
        color: rare?.color ?? Settings.laserColors[e.beam.clamp(0, Settings.laserColors.length - 1)], style: rare?.style ?? BeamStyle.laser, width: 1.4, incoming: true));
    if (rare != null) Sfx.instance.play('sig_${rare.id}', volume: .6);
  }

  /// Someone fell to a rare gun: heard by all, seen by whoever looks there.
  void _rareKill(Signature rare, MatchEvent e) {
    final s = _s!, size = MediaQuery.of(context).size, mine = _geo?.last, down = s.players[e.to];
    final close = e.to == s.myId || e.from == s.myId;
    Sfx.instance.play('kill_${rare.id}', volume: close ? 1 : .6);
    if (close) {
      _killFx.add(KillFx(rare.style, size.center(Offset.zero), size.height * (e.to == s.myId ? .55 : .30)));
    } else if (mine != null && down != null && down.hasLoc) {
      final b = Geo.bearing(mine.latitude, mine.longitude, down.lat!, down.lng!);
      if (Geo.angleDiff(b, _motion.heading).abs() < kHFov / 2) _killFx.add(KillFx(rare.style, worldToScreen(size, b, -2, _motion.heading, _motion.pitch), size.height * .18));
    }
  }

  void _soloRareKill() {
    final rare = _rare;
    if (rare == null) return;
    final size = MediaQuery.of(context).size;
    Sfx.instance.play('kill_${rare.id}', volume: .8);
    _killFx.add(KillFx(rare.style, size.center(Offset.zero), size.height * .22));
  }

  /// The button is held: show where it would land until it is let go.
  bool _holdGrenade() {
    if (!_canThrow) {
      if (_count(_throwing) > 0 && !_mayUse(_throwing)) _say(_limitText, kHudGold);
      return false;
    }
    _setLook(_Look.hip);
    _tray = false;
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
    if (!_canThrow || !_spend(_throwing)) return;
    final kind = _throwing;
    final seed = _rng.nextInt(1 << 30), l = _landing;
    if (_solo && l != null) {
      _grenade = Grenade(bearing: l.yaw, elev: l.elev, dist: l.dist, seed: seed, kind: kind, air: l.air, path: Throw.fromHand(_view!, landingPoint(l)));
    } else {
      final f = _farThrow;
      _grenade = Grenade(bearing: _motion.heading, elev: f.elev, dist: f.dist, seed: seed, kind: kind);
    }
    if (_count(kind) == 0) _throwing = _bag.keys.where((g) => g.thrown).firstOrNull ?? Gear.frag;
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
    // our people near it are hurt as well
    final a = g.bearing * math.pi / 180;
    for (final p in _run?.props ?? const <Prop>[]) {
      final b = p.yaw * math.pi / 180, dx = math.sin(a) * g.dist - math.sin(b) * p.dist, dz = math.cos(a) * g.dist - math.cos(b) * p.dist;
      if (p.person && dx * dx + dz * dz < 2.6 && _run!.friendly(p)) _say(t('friendly'), kHudRed);
    }
  }

  void _explode(Grenade g) {
    g.exploded = true;
    final frag = g.kind == Gear.frag;
    if (!frag) Sfx.instance.play('gear_${g.kind.name}', volume: .9);
    if (_solo) {
      if (frag) return _soloExplode(g);
      // they can't see you, or their guns and rotors are jammed
      (g.kind == Gear.emp ? _tac.stun : _tac.blind).start(g.kind.rule.secs);
      return;
    }
    if (frag) Sfx.instance.play('explosion');
    HapticFeedback.heavyImpact();
    if (frag) Future.delayed(const Duration(milliseconds: 120), HapticFeedback.heavyImpact);
    final near = (10 / g.dist).clamp(0.4, 1.5);
    if (frag) _shakeAmt = math.min(40, 18 + 20 * near);
    final sz = MediaQuery.of(context).size;
    final land = worldToScreen(sz, g.bearing, g.elev, _motion.heading, _motion.pitch);

    if (_s != null) {
      final s = _s!;
      // only people the camera sees near the blast: where the phones say they
      // are is not enough to hurt anybody
      final victims = <String, int>{}, sure = <String, double>{};
      final reach = sz.width * .22;
      for (final (t, off) in _targetsNear(land, reach)) {
        final id = _pickVictim(t).id;
        if (id == null || victims.containsKey(id)) continue;
        victims[id] = (100 * math.pow(1 - off / (reach + .01), .7)).round().clamp(20, 100);
        sure[id] = t.sure;
      }
      if (victims.isEmpty) {
        _say(t('nobody_hit'), kHudDim);
        return;
      }
      for (final e in victims.entries) {
        if (!frag) {
          _hitMarker(false);
          s.affect(e.key, g.kind, sure: sure[e.key]!).catchError((_) {});
          _say(t('gear_got', [_nameOf(e.key)]), kHudGreen);
          continue;
        }
        final dmg = s.maxHp * Combat.grenade * e.value / 100;
        _hitMarker(false);
        _addDmg(dmg.round(), at: land - const Offset(0, 40));
        s.hit(to: e.key, sure: sure[e.key]!, zone: HitZone.body, damage: dmg, weapon: 'GRENADE').then((kill) {
          if (kill && mounted) {
            _hitMarker(true);
            _tookDown(e.key);
          }
        }).catchError((_) {});
      }
    }
  }

  /// Where a point of the searched picture is on the screen now.
  Offset _onScreen(Offset q) {
    final sz = MediaQuery.of(context).size;
    final scale = math.max(sz.width / _imgSize.width, sz.height / _imgSize.height);
    return (q + _since().slid - Offset(_imgSize.width / 2, _imgSize.height / 2)) * scale + sz.center(Offset.zero);
  }

  /// The people whose bodies are within [r] screen px of [p], nearest first.
  List<(Target, double)> _targetsNear(Offset p, double r) {
    if (_imgSize.isEmpty) return const [];
    final out = <(Target, double)>[];
    for (final t in _targets) {
      final b = Rect.fromPoints(_onScreen(t.body.topLeft), _onScreen(t.body.bottomRight));
      final dx = math.max(0.0, math.max(b.left - p.dx, p.dx - b.right));
      final dy = math.max(0.0, math.max(b.top - p.dy, p.dy - b.bottom));
      final d = math.sqrt(dx * dx + dy * dy);
      if (d <= r) out.add((t, d));
    }
    return out..sort((a, b) => a.$2.compareTo(b.$2));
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
    if (_s == null && widget.op == null && _shots > 0 && !_showResults) {
      setState(() => _showResults = true);
      _coinsWon = _paySolo();
      _saveBest();
      return;
    }
    Navigator.of(context).pop();
  }

  Widget _victory(MatchSession s) {
    final me = s.me, won = s.winner == s.myId || (s.teams && me != null && s.winner == me.team);
    final list = s.players.values.toList()..sort((a, b) => b.score(s.mode).compareTo(a.score(s.mode)));
    // ties go to the player the match was decided by
    final first = list.indexWhere((p) => p.id == s.winner);
    if (first > 0) list.insert(0, list.removeAt(first));
    final r = s.rematch, foe = s.players[_nemesis] ?? (won || s.teams ? null : s.players[s.winner]);
    return VictoryScreen(
      won: won,
      headline: s.winner == null ? '' : (s.teams ? t(s.winner == 'A' ? 'reds_won' : 'blues_won') : t('won', [s.players[s.winner]?.name ?? ''])),
      players: [
        for (final p in list)
          VictoryRow(name: p.name, me: p.id == s.myId, onPodium: !s.teams || p.team == s.winner, score: p.score(s.mode), kills: p.kills, hits: p.hits, deaths: p.deaths, accuracy: p.accuracy, byKills: s.mode == GameMode.hp, frame: p.frame, xp: p.xp, streak: p.streak),
      ],
      nemesis: foe?.name,
      revenges: _feats.revenges,
      run: _feats.bestRun,
      winRun: won ? Honour.streak : 0,
      xpWon: _xpWon,
      xp: Progress.xp.value,
      coins: _coinsWon,
      seasonWon: _seasonWon,
      win: (s.players[s.winner] ?? list.where((p) => p.team == s.winner).firstOrNull)?.win ?? '',
      asked: me?.again ?? false,
      want: r.want,
      all: r.all,
      onRematch: () => s.askRematch().catchError((_) {}),
      onStartNow: s.isHost && r.want >= 2 && r.want < r.all && !s.waiting ? () => s.start() : null,
      beforeAd: () => s.setBusy(true),
      afterAd: () => s.setBusy(false),
      onRoom: () {
        if (s.isHost) s.backToLobby();
        _toRoom();
      },
    );
  }

  /// A button of the match in its corner, [x] and [y] away from it: sized,
  /// faded and swapped between the hands as the player chose.
  Widget _control(String key, double x, double y, Widget child, {bool right = false}) {
    final size = MediaQuery.sizeOf(context), pad = MediaQuery.paddingOf(context), k = Settings.buttonSize, onRight = right != Settings.lefty;
    return Positioned(
      key: ValueKey(key),
      left: onRight ? null : pad.left + x * k,
      right: onRight ? pad.right + x * k : null,
      bottom: size.height * .1 + y * k,
      child: Opacity(
        opacity: Settings.buttonAlpha,
        child: Transform.scale(scale: k, alignment: onRight ? Alignment.bottomRight : Alignment.bottomLeft, child: child),
      ),
    );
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
          Text(widget.op != null ? t('op_leave') : _s == null ? t('see_results') : t('can_return'), style: rubik(13, color: kHudDim, w: FontWeight.w400)),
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
      final kind = _sol ? _troop.theme?.name : (_drill.swarm ? 'swarm' : null);
      if (kind != null) text = '$text · ${t('kd_$kind')}';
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
    final secs = _played.round();
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0B0F15),
        image: DecorationImage(image: AssetImage(_sol ? 'assets/menu/solo.webp' : 'assets/menu/drones.webp'), fit: BoxFit.cover, alignment: const Alignment(0, -.3), colorFilter: const ColorFilter.mode(Color(0xD90A0E14), BlendMode.srcOver)),
      ),
      padding: const EdgeInsets.fromLTRB(40, 30, 40, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t('drill_done'), style: teko(46 * Lang.k).copyWith(fontStyle: FontStyle.italic)),
        const SizedBox(height: 10),
        Expanded(
          child: Row(children: [
            Expanded(
              flex: 3,
              child: DecoratedBox(
                decoration: const BoxDecoration(gradient: RadialGradient(radius: .7, colors: [Color(0x2EFFFFFF), Color(0x00FFFFFF)])), // light behind the gun
                child: Image.asset(weapon.thumb, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              flex: 2,
              child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                _stat(Icons.gps_fixed, '$_hits', t('hits')),
                _stat(Icons.percent, '$acc%', t('accuracy')),
                _stat(Icons.whatshot, '$_heads', t('headshots')),
                _stat(Icons.timer_outlined, '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}', t('time')),
                _stat(_sol ? Icons.person : Icons.flight, '$_soloKilled', t(_sol ? 'soldiers_down' : 'waves_down', [_soloWave, _bestWave])),
                _stat(Icons.toll, '\u200E+$_coinsWon', t('coins')),
                if (Season.on && widget.trial == null) SizedBox(width: 260, child: SeasonLine(won: _seasonWon)),
              ])),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (widget.trial == null) Flexible(child: Padding(padding: const EdgeInsetsDirectional.only(end: 14), child: ResultOffer(lost: _coinsWon < 20, coins: _coinsWon, xp: _seasonWon, height: 46))),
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
    final aim = _aimed(_sway);
    final size = MediaQuery.of(context).size;
    final pad = MediaQuery.of(context).padding;
    final sniperScope = _scoped, sway = _sway;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // camera with recoil shake
          Transform.translate(
            offset: _shake,
            child: Stack(fit: StackFit.expand, children: [
              if (_camOff && _place != null && _placeDraw != null && _view != null)
                CustomPaint(size: size, painter: SurroundPainter(_placeDraw!, _place!, _view!)),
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
            IgnorePointer(child: Transform.translate(offset: _shake, child: CustomPaint(size: size, painter: SoldierPainter(_troop, _view!, _solArt, _coverArt, _clockT, smear: _smear, light: _light, keep: _markerRoom(context), props: _run?.props ?? const [], pics: _pics)))),
          if (_dronesMode && _view != null)
            IgnorePointer(child: Transform.translate(offset: _shake, child: CustomPaint(size: size, painter: DronePainter(_drill, _view!, _droneArt, _clockT, smear: _smear, light: _light, keep: _markerRoom(context), props: _run?.props ?? const [], pics: _pics)))),
          if (_covered) const IgnorePointer(child: CoverShade()),
          if (!_solo) IgnorePointer(child: CustomPaint(size: size, painter: MarkPainter(_marks(size)))),
          if (!sniperScope) IgnorePointer(child: WeaponView(weapon: weapon, controller: _wc, motion: _motion)),
          if (sniperScope) IgnorePointer(child: CustomPaint(size: size, painter: _ScopePainter(sway, _zoomTo))),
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
                  painter: CrosshairPainter(spread: _spread, locked: aim != null && !_tac.smoke.on, ads: _ads),
                ),
              ),
            ),
          if (_hitT < 1)
            Center(child: IgnorePointer(child: CustomPaint(size: const Size(60, 60), painter: HitMarkerPainter(_hitKill ? kHudRed : kHudWhite, _hitT)))),
          if (_aiming && (!_solo || _landing != null)) IgnorePointer(child: CustomPaint(size: size, painter: _throwPainter(size))),
          if (_grenade != null)
            IgnorePointer(child: CustomPaint(size: size, painter: GrenadePainter(_grenade!, _motion.heading, _motion.pitch, view: _solo ? _view : null))),
          if (_killFx.isNotEmpty) IgnorePointer(child: CustomPaint(size: size, painter: KillFxPainter(_killFx))),
          if (_tac.drone.on && _helper != null) IgnorePointer(child: CustomPaint(size: size, painter: HelperDronePainter(_tac.drone, _helper!))),
          if (_tac.smoke.on) IgnorePointer(child: CustomPaint(size: size, painter: SmokePainter(_cloud, _tac.smoke.level(), _clockT))),
          if (_tac.radar.on || _tac.drone.on)
            IgnorePointer(
              child: CustomPaint(
                size: size,
                painter: RadarPainter([for (final f in _found()) f.$3], math.max(_tac.radar.level(), _tac.drone.level()), _clockT),
              ),
            ),
          if (_bonusAt != null) IgnorePointer(child: CustomPaint(size: size, painter: BonusPainter(_bonusAt!, _bonusT))),
          IgnorePointer(child: DamageNumbers(items: _dmgNums)),
          if (Settings.why && !_solo && ShotLog.lines.isNotEmpty)
            Align(
              alignment: const Alignment(0, .78),
              child: IgnorePointer(child: Text(ShotLog.lines.join('\n'), textAlign: TextAlign.center, textDirection: Lang.direction, style: rubik(11, color: Colors.white).copyWith(shadows: const [Shadow(blurRadius: 4), Shadow(blurRadius: 2)]))),
            ),
          if (Settings.speed) const Align(alignment: Alignment.bottomCenter, child: Padding(padding: EdgeInsets.only(bottom: 4), child: SpeedView())),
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
                if (_run != null) OpHud(run: _run, view: _view, hp: _soloHp / DroneDrill.maxHp) else if (_solo) _wavePill() else Container(
                  padding: const EdgeInsets.fromLTRB(10, 2, 12, 2),
                  decoration: BoxDecoration(
                    color: const Color(0xCC1C2733),
                    borderRadius: BorderRadius.circular(3),
                    border: const Border(left: BorderSide(color: kHudGreen, width: 3)),
                  ),
                  child: _ScoreBoard(session: _s!),
                ),
                for (final f in _feed.take(2))
                  Padding(padding: const EdgeInsets.only(top: 3), child: KillLine(from: f.from, to: f.to, weapon: f.weapon, revenge: f.revenge, run: f.run, mine: f.mine)),
              ]),
            ),
          ),
          // left edge: health
          Positioned(
            left: 16 + pad.left,
            top: size.height * 0.14,
            child: IgnorePointer(
              child: Opacity(
                opacity: _tac.emp.on ? 0 : 1,
                child: Stack(clipBehavior: Clip.none, children: [
                  VBar(
                    value: _healthFrac,
                    label: _healthLabel,
                    color: _healthFrac < 0.3 ? kHudRed : kHudWhite,
                    height: size.height * 0.32,
                  ),
                  // the plate, beside the health it protects
                  if (_plate > 0) Positioned(left: 12, bottom: 0, child: PlateBar(value: _plate, label: '${_plateHp.ceil()}', height: size.height * .32)),
                ]),
              ),
            ),
          ),
          // right edge: ammo cells
          Positioned(
            right: 16 + pad.right,
            top: size.height * 0.14,
            child: IgnorePointer(
              child: Opacity(opacity: _tac.emp.on ? 0 : 1, child: VBar(
                value: _ammo[weapon.id]! / weapon.mag,
                label: '${_ammo[weapon.id]}',
                sub: '/${weapon.mag}',
                color: _ammo[weapon.id]! <= weapon.mag ~/ 4 ? (_solo ? kHudGold : kHudRed) : kHudWhite,
                alignRight: true,
                segments: math.min(weapon.mag, 20),
                height: size.height * 0.32,
              )),
            ),
          ),
          // bottom right: FIRE (+ reload above it when the magazine isn't full)
          // The keys matter: widgets above come and go while a finger is on FIRE.
          // Without them the pressed button could turn into RELOAD, and letting
          // go of the trigger reloaded a magazine that wasn't empty.
          _control('fire', 34, 0, right: true, HudButton(size: 78, ring: const Color(0xDDFFFFFF), onDown: _startFire, onUp: _stopFire, child: Text(t('fire'), style: teko(17 * Lang.k).copyWith(fontStyle: FontStyle.italic)))),
          if (!_reloading && _ammo[weapon.id]! < weapon.mag && _reserve[weapon.id]! > 0)
            _control('reload', 50, 96, right: true, HudButton(size: 46, ring: const Color(0xDDFFFFFF), onTap: _reload, child: const Icon(Icons.refresh, color: kHudWhite, size: 22))),
          // bottom left: AIM
          _control(
            'aim', 34, 0,
            HudButton(size: 66, ring: const Color(0xDDFFFFFF), active: _look == _Look.aim, onDown: () => _hold(_Look.aim), onUp: () => _hold(_Look.hip), child: Text(t('aim'), style: teko(16 * Lang.k).copyWith(fontStyle: FontStyle.italic))),
          ),
          // the big scope, for guns that have one in real life
          if (weapon.scopeZoom > 0)
            _control(
              'scope', 34 + 66 + 14, 0,
              HudButton(
                size: 66,
                ring: const Color(0xDDFFFFFF),
                active: _scoped,
                onDown: () => _hold(_Look.scope),
                onUp: () => _hold(_Look.hip),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.gps_fixed, color: kHudWhite, size: 24),
                  Text('${weapon.scopeZoom.round()}x', style: teko(17).copyWith(height: 1)),
                ]),
              ),
            ),
          if ((_s?.grenades ?? true) && !_aiming && _bag.isNotEmpty)
            _control(
              'bag', 37 + 60 + 22, 86,
              GearTray(mirror: Settings.lefty, open: _tray, ready: _tac.canUse, items: _bag, picked: _throwing, onToggle: () {
                _tray = !_tray;
                _trayT = 0;
              }, onPick: _pick),
            ),
          if (_s?.grenades ?? true)
            _control(
              'grenade', 37, 82,
              GrenadeButton(
                mirror: Settings.lefty,
                count: _count(_throwing),
                locked: _count(_throwing) == 0 && !Store.grenadesUnlocked,
                ready: _grenade == null && _mayUse(_throwing),
                aiming: _aiming,
                icon: _throwing == Gear.frag ? CustomPaint(size: const Size(26, 31), painter: _GrenadeIcon()) : Image.asset(_throwing.image, width: 42, height: 42),
                onHold: _holdGrenade,
                onThrow: _throwGrenade,
                onCancel: () => _aiming = false,
                onTap: () => _say(t(_count(_throwing) > 0 || Store.grenadesUnlocked ? 'gren_hold' : 'gren_off'), kHudGold),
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
          if (_tac.emp.on) IgnorePointer(child: CustomPaint(size: size, painter: StaticPainter(_tac.emp.level(rise: .05, fall: .6), _clockT))),
          if (_tac.flash.on) IgnorePointer(child: CustomPaint(size: size, painter: FlashPainter(_tac.flash.age, _tac.flash.left))),
          if (_hurtT < 1)
            IgnorePointer(child: CustomPaint(size: size, painter: HurtPainter(_hurtAmt * (1 - _hurtT)))),
          if (_s != null && _s!.state == 'playing' && _s!.me?.alive == false)
            Container(
              color: const Color(0x99300000),
              alignment: Alignment.center,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(t('eliminated'), style: teko(64 * Lang.k, color: kHudRed)),
                Text(t('respawn', [math.max(0, ((_s!.me!.respawnAt - Net.now()) / 1000).ceil())]), style: rubik(18)),
              ]),
            ),
          if (_s != null && _s!.state == 'ended') _victory(_s!),
          if (_paused && !_showResults) _pauseMenu(),
          if (_backIn > 0 && !_chance && !_paused) IgnorePointer(child: Center(child: Text('${_backIn.ceil()}', style: teko(120).copyWith(shadows: const [Shadow(blurRadius: 18)])))),
          for (final b in _nadeFx)
            IgnorePointer(child: CustomPaint(size: size, painter: ExplosionPainter(((_clockT - b.born) / .7).clamp(0.0, 1.0), b.at, b.r, (b.born * 100).round()))),
          if (_chance) SecondChance(onBack: _getUp, onEnd: _endChance, before: _stopCamera, after: _startCamera, facts: _facts),
          if (_upgrades != null && !_paused && !_showResults) PerkPicker(wave: _soloWave, offer: _upgrades!, have: _perks, note: _soloWave % 5 == 0 ? t('pk_crate') : null, onPick: _take),
          if (_showResults)
            if (_opEnd != null)
              OpResults(
                op: _run!.op,
                loss: _run.lost,
                result: _opEnd!,
                pay: _opPay,
                coins: _coinsWon,
                seasonWon: _seasonWon,
                // the map opens the next one, once this camera is closed
                onNext: () => Navigator.of(context).pop(Ops.after(_run.op)),
                onAgain: () => Navigator.of(context).pop(_run.op),
                onMap: () => Navigator.of(context).pop(),
              )
            else
              _resultsScreen(),
          if ((_error != null || (cam == null && !_camOff)) && !(_solo && _showResults))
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

/// How the player looks: from the hip, a little closer, or through the scope.
enum _Look { hip, aim, scope }

class _ScopePainter extends CustomPainter {
  final Offset sway;
  final double zoom;
  const _ScopePainter(this.sway, this.zoom);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(sway);
    final r = size.height * 0.47;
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
    final x = TextPainter(text: TextSpan(text: '${zoom.toStringAsFixed(zoom % 1 == 0 ? 0 : 1)}x', style: teko(17, color: kHudDim)), textDirection: TextDirection.ltr)..layout();
    x.paint(canvas, c + Offset(r * .62, r * .62));
  }

  @override
  bool shouldRepaint(covariant _ScopePainter old) => true;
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

/// Who took down whom, with a picture of what did it.
class KillLine extends StatelessWidget {
  final String from, to, weapon;
  final bool revenge, mine;
  final int run; // kills of the first one without falling
  const KillLine({super.key, required this.from, required this.to, required this.weapon, this.revenge = false, this.mine = false, this.run = 0});

  static String? picture(String code) {
    if (code == 'GRENADE') return Gear.frag.image;
    if (code == 'DRONE') return Gear.drone.image;
    final s = Signature.byCode(code);
    return s != null ? 'assets/weapons/thumb_${s.id}.png' : weapons.where((w) => w.code == code).firstOrNull?.thumb;
  }

  @override
  Widget build(BuildContext context) {
    final style = rubik(12, color: kHudWhite).copyWith(shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 3)]);
    final pic = picture(weapon), rare = Signature.byCode(weapon);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: mine ? const Color(0xA6101820) : const Color(0x66000000), borderRadius: BorderRadius.circular(3), border: rare == null ? null : Border.all(color: rare.color.withValues(alpha: .8))),
      child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
        if (revenge) Padding(padding: const EdgeInsets.only(right: 7), child: Text(t('revenge'), style: style.copyWith(color: kHudGold, fontSize: 11))),
        Text(from, style: style),
        if (run >= 3) Padding(padding: const EdgeInsets.only(left: 4), child: StreakTag(run, size: 13)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: pic == null ? Text('▸', style: style) : Image.asset(pic, height: 18, width: 46, fit: BoxFit.contain)),
        Text(to, style: style),
      ]),
    );
  }
}
