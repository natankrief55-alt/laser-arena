import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'combat.dart';
import 'firebase_config.dart';
import 'gear.dart';
import 'geo.dart';
import 'honour.dart';
import 'i18n.dart';
import 'loadout_screen.dart';
import 'near.dart';
import 'progress.dart';
import 'remote_config.dart';
import 'settings.dart';
import 'signature.dart';
import 'weapons.dart';

/// Connection to Firebase + this device's player id.
class Net {
  static bool _ready = false;
  static late FirebaseDatabase db;
  static late String myId;
  static String get myIdOrEmpty => _ready ? myId : '';

  static Future<void>? _app;

  /// The server's clock. Two phones can be many seconds apart, and then one
  /// waits far too long to come back, or never hears that it was hit.
  static int now() => DateTime.now().millisecondsSinceEpoch + _ahead;
  static int _ahead = 0;
  static Future<void> _clock() async {
    final first = Completer<void>();
    db.ref('.info/serverTimeOffset').onValue.listen((e) {
      final v = e.snapshot.value;
      if (v is num) _ahead = v.round();
      if (!first.isCompleted) first.complete();
    }, onError: (_) {});
    await first.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  }

  /// Several parts of the game start with this; it happens once.
  static Future<void> app() => _app ??= _start().catchError((Object e) {
        _app = null;
        throw e;
      });

  static Future<void> _start() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: firebaseOptions);
  }

  static Future<void> init() async {
    if (_ready) return;
    await app();
    db = FirebaseDatabase.instanceFor(app: Firebase.app(), databaseURL: firebaseOptions.databaseURL);
    final p = await SharedPreferences.getInstance();
    // A real (anonymous) account per device, so the database rules can make
    // sure every player only writes their own data. Falls back to a local id
    // if anonymous sign-in isn't switched on in the Firebase console yet.
    String? id;
    try {
      final auth = FirebaseAuth.instance;
      final u = auth.currentUser ?? (await auth.signInAnonymously().timeout(const Duration(seconds: 8))).user;
      id = u?.uid;
      if (id != null) await p.setString('pid', id);
    } catch (_) {}
    id ??= p.getString('pid');
    if (id == null) {
      final r = math.Random();
      id = List.generate(12, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[r.nextInt(36)]).join();
      await p.setString('pid', id);
    }
    myId = id;
    await _clock();
    _ready = true;
  }
}

enum GameMode { hits, hp }

/// Whether a live match can be played by the people in the room.
enum Gate { open, far, noPlace, oldVersion }

extension GameModeInfo on GameMode {
  String get title => switch (this) {
        GameMode.hits => t('hits_mode'),
        GameMode.hp => t('hp_mode'),
      };
  String goal(int target) => switch (this) {
        GameMode.hits => t('goal_hits', [target]),
        GameMode.hp => t('goal_hp', [target]),
      };
}

class PlayerState {
  final String id;
  final String name;
  final int color;
  final String team;
  final int? shirtRgb, legsRgb, shoesRgb; // from photos of them
  final double hp, shield;
  final List<String> worn; // rare guns they carry
  final String frame, win; // their card's frame and their way to celebrate
  final int hits, kills, deaths, hitsTaken;
  final bool alive, online;
  final int respawnAt;
  final double? lat, lng, acc;
  final int locTs;
  final bool again; // wants a rematch
  final bool busy; // watching an ad: the next match waits
  final int xp, streak; // their rank, and wins in a row
  final int shots, landed, heads; // written by the player when the match ends
  final int ver; // of their game; 0: from before hits needed a person in the picture

  PlayerState({
    required this.id,
    required this.name,
    required this.color,
    this.shirtRgb,
    this.legsRgb,
    this.shoesRgb,
    required this.team,
    required this.hp,
    required this.hits,
    required this.kills,
    required this.deaths,
    required this.hitsTaken,
    required this.alive,
    required this.online,
    required this.respawnAt,
    this.lat,
    this.lng,
    this.acc,
    this.locTs = 0,
    this.again = false,
    this.busy = false,
    this.xp = 0,
    this.streak = 0,
    this.shots = 0,
    this.landed = 0,
    this.heads = 0,
    this.ver = 0,
    this.shield = 0,
    this.worn = const [],
    this.frame = '',
    this.win = '',
  });

  /// What the camera should see on them.
  Color get shirt => shirtRgb == null ? shirtColors[color].color : Color(0xFF000000 | shirtRgb!);

  Color? get legs => legsRgb == null ? null : Color(0xFF000000 | legsRgb!);
  Color? get shoes => shoesRgb == null ? null : Color(0xFF000000 | shoesRgb!);

  /// Their rare version of gun number [i], if they have one.
  Signature? rare(int i) => worn.map(Signature.byId).where((s) => s != null && s.weaponIndex == i).firstOrNull;

  int? get accuracy => shots == 0 ? null : (landed * 100 / shots).round().clamp(0, 100);

  bool get hasLoc => lat != null && lng != null;
  Spot? get spot => hasLoc ? Spot(lat!, lng!, acc ?? 10, locTs) : null;

  factory PlayerState.fromMap(String id, Map m) => PlayerState(
        id: id,
        name: (m['name'] ?? t('player')).toString(),
        color: ((m['color'] ?? 0) as num).toInt().clamp(0, shirtColors.length - 1),
        shirtRgb: (m['shirt'] as num?)?.toInt(),
        legsRgb: (m['legs'] as num?)?.toInt(),
        shoesRgb: (m['shoes'] as num?)?.toInt(),
        team: m['team'] == 'B' ? 'B' : 'A',
        // shots landing at the same moment may take it a little below nothing
        hp: math.max(0, ((m['hp'] ?? Combat.hp) as num).toDouble()),
        again: m['again'] == true,
        busy: m['busy'] == true,
        xp: ((m['xp'] ?? 0) as num).toInt(),
        streak: ((m['streak'] ?? 0) as num).toInt(),
        shield: math.max(0, ((m['shield'] ?? 0) as num).toDouble()),
        worn: '${m['worn'] ?? ''}'.split(',').where((x) => x.isNotEmpty).toList(),
        frame: '${m['frame'] ?? ''}',
        win: '${m['win'] ?? ''}',
        shots: ((m['shots'] ?? 0) as num).toInt(),
        landed: ((m['landed'] ?? 0) as num).toInt(),
        heads: ((m['heads'] ?? 0) as num).toInt(),
        ver: ((m['ver'] ?? 0) as num).toInt(),
        hits: ((m['hits'] ?? 0) as num).toInt(),
        kills: ((m['kills'] ?? 0) as num).toInt(),
        deaths: ((m['deaths'] ?? 0) as num).toInt(),
        hitsTaken: ((m['hitsTaken'] ?? 0) as num).toInt(),
        alive: m['alive'] != false,
        online: m['online'] != false,
        respawnAt: ((m['respawnAt'] ?? 0) as num).toInt(),
        lat: m['loc'] is Map ? ((m['loc'] as Map)['lat'] as num?)?.toDouble() : null,
        lng: m['loc'] is Map ? ((m['loc'] as Map)['lng'] as num?)?.toDouble() : null,
        acc: m['loc'] is Map ? ((m['loc'] as Map)['acc'] as num?)?.toDouble() : null,
        locTs: m['loc'] is Map ? (((m['loc'] as Map)['ts'] ?? 0) as num).toInt() : 0,
      );

  /// The number that wins the game in the current mode.
  int score(GameMode mode) => mode == GameMode.hits ? hits : kills;
}

class MatchEvent {
  final String from, to, zone, weapon;
  final int dmg, beam; // [beam]: the shooter's laser colour
  final double secs;
  final bool kill;
  MatchEvent(this.from, this.to, this.zone, this.weapon, this.dmg, this.kill, {this.beam = 0, this.secs = 0});

  /// An item that landed on someone, not a shot.
  Gear? get gear => zone == 'fx' ? Gear.values.where((g) => 'FX_${g.name.toUpperCase()}' == weapon).firstOrNull : null;
}

/// One room: lobby, live game state and the hit protocol.
class MatchSession extends ChangeNotifier {
  final String code;
  final DatabaseReference room;
  Map<String, PlayerState> players = {};
  String hostId = '';
  GameMode mode = GameMode.hits;
  int target = 10;
  bool teams = false;
  int weaponIndex = 0; // everyone plays with the weapon the host picked
  bool grenades = false;
  int maxHp = Combat.hp; // full health in this room
  String state = 'lobby';
  String? winner; // player id or 'A'/'B'
  bool closed = false;

  final _events = StreamController<MatchEvent>.broadcast();
  Stream<MatchEvent> get events => _events.stream;
  StreamSubscription? _evSub;
  final List<StreamSubscription> _subs = [];
  final Map<String, Object?> _raw = {}; // the room as last heard, without its events
  Timer? _soon;
  final int _joinedAt = Net.now();

  MatchSession._(this.code) : room = Net.db.ref('rooms/$code');

  String get myId => Net.myId;
  bool get isHost => hostId == myId;
  DatabaseReference get meRef => room.child('players/$myId');
  PlayerState? get me => players[myId];

  /// Players from this version on hit only a person whom the camera sees.
  static const fairVer = 47;

  /// This phone's place, shared from the waiting room on.
  late final GeoTracker geo = GeoTracker(meRef, Net.now);

  Future<void> locate() async {
    await geo.start();
    if (!_gone) notifyListeners();
  }

  /// How far I am from [id].
  ({Near near, double metres}) reach(String id) => Reach.between(me?.spot, players[id]?.spot, Net.now());

  ({Gate gate, String who, double metres}) get gate => gateOf(players, hostId, myId, Net.now());

  static ({Gate gate, String who, double metres}) gateOf(Map<String, PlayerState> players, String hostId, String myId, int now) {
    final here = players.values.where((p) => p.online || p.id == myId).toList();
    if (here.length < 2) return (gate: Gate.open, who: '', metres: 0);
    final old = here.where((p) => p.ver < fairVer).firstOrNull;
    if (old != null) return (gate: Gate.oldVersion, who: old.name, metres: 0);
    final from = here.where((p) => p.id == hostId).firstOrNull ?? here.firstWhere((p) => p.id == myId, orElse: () => here.first);
    PlayerState? lost;
    for (final p in here) {
      if (p.id == from.id) continue;
      final r = Reach.between(from.spot, p.spot, now);
      if (r.near == Near.far) return (gate: Gate.far, who: p.id == myId ? from.name : p.name, metres: r.metres);
      if (r.near == Near.unknown) lost ??= Reach.between(from.spot, from.spot, now).near == Near.unknown ? from : p;
    }
    return lost == null ? (gate: Gate.open, who: '', metres: 0) : (gate: Gate.noPlace, who: lost.name, metres: 0);
  }

  static Map<String, Object?> _freshPlayer(String name, int color, String team) => {
        'name': name,
        'ver': fairVer,
        'color': color,
        'shirt': Settings.shirtRgb,
        'legs': Settings.legsRgb,
        'shoes': Settings.shoesRgb,
        'team': team,
        'hp': Combat.hp,
        'hits': 0,
        'kills': 0,
        'deaths': 0,
        'hitsTaken': 0,
        'alive': true,
        'online': true,
        'respawnAt': 0,
        'worn': Loadout.worn.join(','),
        'frame': Settings.frame,
        'win': Settings.win,
        'xp': Progress.xp.value,
        'streak': Honour.streak,
      };

  static Future<MatchSession> create({
    required String name,
    required int color,
    required GameMode mode,
    required int target,
    required bool teams,
    int weapon = 0,
    bool grenades = false,
  }) async {
    await Net.init();
    final r = math.Random();
    String code;
    for (var tries = 0;; tries++) {
      code = (1000 + r.nextInt(9000)).toString();
      final snap = await Net.db.ref('rooms/$code/state').get();
      if (!snap.exists || tries > 8) break;
    }
    final s = MatchSession._(code);
    await s.room.set({
      'hostId': Net.myId,
      'mode': mode.name,
      'target': target,
      'teams': teams,
      'weapon': weapon,
      'grenades': grenades,
      'maxHp': Combat.hp,
      'state': 'lobby',
      'createdAt': ServerValue.timestamp,
      'players': {Net.myId: _freshPlayer(name, color, 'A')},
    });
    await s._connect();
    return s;
  }

  /// Returns null if the room doesn't exist.
  static Future<MatchSession?> join({required String code, required String name, required int color}) async {
    await Net.init();
    final snap = await Net.db.ref('rooms/$code').get();
    if (!snap.exists) return null;
    final s = MatchSession._(code);
    final data = Map.from(snap.value as Map);
    final ps = data['players'] is Map ? Map.from(data['players'] as Map) : {};
    final a = ps.values.where((p) => p is Map && p['team'] != 'B').length;
    final b = ps.length - a;
    final existing = ps[Net.myId];
    if (existing is Map) {
      await s.room.child('players/${Net.myId}').update({'name': name, 'ver': fairVer, 'color': color, 'shirt': Settings.shirtRgb, 'legs': Settings.legsRgb, 'shoes': Settings.shoesRgb, 'online': true, 'worn': Loadout.worn.join(','), 'frame': Settings.frame, 'win': Settings.win, 'xp': Progress.xp.value, 'streak': Honour.streak});
    } else {
      await s.room.child('players/${Net.myId}').set(_freshPlayer(name, color, a <= b ? 'A' : 'B'));
    }
    await s._connect();
    return s;
  }

  Future<void> _connect() async {
    final meRef = room.child('players/${Net.myId}');
    await meRef.child('online').onDisconnect().set(false);
    await meRef.child('loc').onDisconnect().remove(); // nobody's place stays behind
    // Each part by itself, and not the room as a whole: that brought every shot
    // of the match again with every step anybody took, more and more as it went
    // on, until hits took many seconds to arrive.
    for (final k in _parts) {
      _subs.add(room.child(k).onValue.listen((e) {
        _raw[k] = e.snapshot.value;
        _soon ??= Timer(const Duration(milliseconds: 12), _hear);
      }));
    }
    _evSub = room.child('events').orderByChild('ts').startAt(_joinedAt).onChildAdded.listen((e) {
      final v = e.snapshot.value;
      if (v is! Map) return;
      _events.add(MatchEvent(
        (v['from'] ?? '').toString(),
        (v['to'] ?? '').toString(),
        (v['zone'] ?? '').toString(),
        (v['w'] ?? '').toString(),
        ((v['dmg'] ?? 0) as num).toInt(),
        v['kill'] == true,
        beam: ((v['c'] ?? 0) as num).toInt(),
        secs: ((v['secs'] ?? 0) as num).toDouble(),
      ));
    });
    locate();
  }

  /// Picked by hand: another shirt than the one in the photo.
  Future<void> setColor(int c) async {
    Settings.shirt = null;
    await Settings.save();
    await room.child('players/$myId').update({'color': c, 'shirt': null});
  }
  Future<void> setTeam(String team) => room.child('players/$myId/team').set(team);
  Future<void> setRules({GameMode? mode, int? target, bool? teams, int? weapon, bool? grenades}) => room.update({
        if (weapon != null) 'weapon': weapon,
        if (grenades != null) 'grenades': grenades,
        if (mode != null) 'mode': mode.name,
        if (target != null) 'target': target,
        if (teams != null) 'teams': teams,
      });

  bool _starting = false;

  /// Everyone who is still here, and how many of them want a rematch.
  ({int want, int all}) get rematch {
    final here = players.values.where((p) => p.online);
    return (want: here.where((p) => p.again).length, all: here.length);
  }

  Future<void> askRematch() => meRef.child('again').set(true);

  void _restartIfAgreed() {
    final r = rematch;
    if (!isHost || state != 'ended' || r.all < 2 || r.want < r.all) return;
    start().catchError((_) {});
  }

  /// My own numbers, for the results screen.
  Future<void> finish({required int shots, required int landed, required int heads}) => meRef.update({'shots': shots, 'landed': landed, 'heads': heads, 'xp': Progress.xp.value, 'streak': Honour.streak});

  /// Somebody else is watching an ad right now; nothing starts over it.
  bool get waiting => players.values.any((p) => p.online && p.busy && p.id != myId);
  Future<void> setBusy(bool on) => meRef.child('busy').set(on ? true : null).catchError((_) {});

  Future<void> start() async {
    if (_starting || waiting || gate.gate != Gate.open) return;
    _starting = true;
    try {
      await _start();
    } finally {
      _starting = false;
    }
  }

  Future<void> _start() async {
    RC.countMatch();
    final upd = <String, Object?>{'state': 'playing', 'maxHp': Combat.hp, 'winner': null, 'events': null, 'startedAt': ServerValue.timestamp};
    for (final id in players.keys) {
      upd['players/$id/hp'] = Combat.hp;
      for (final k in const ['again', 'shots', 'landed', 'heads', 'shield']) {
        upd['players/$id/$k'] = null;
      }
      upd['players/$id/hits'] = 0;
      upd['players/$id/kills'] = 0;
      upd['players/$id/deaths'] = 0;
      upd['players/$id/hitsTaken'] = 0;
      upd['players/$id/alive'] = true;
      upd['players/$id/respawnAt'] = 0;
    }
    await room.update(upd);
  }

  static const _parts = ['hostId', 'mode', 'target', 'teams', 'weapon', 'grenades', 'maxHp', 'state', 'winner', 'players'];

  /// Takes in what was heard. Things changed together arrive one after another,
  /// so it waits a moment and takes them together.
  void _hear() {
    _soon?.cancel();
    _soon = null;
    if (_gone || _raw.length < _parts.length) return;
    final v = _raw;
    if (v['hostId'] == null && v['state'] == null) {
      closed = true;
      geo.stop(); // or it would go on writing into a room that is gone
      notifyListeners();
      return;
    }
    hostId = (v['hostId'] ?? '').toString();
    mode = v['mode'] == 'hp' ? GameMode.hp : GameMode.hits;
    target = ((v['target'] ?? 10) as num).toInt();
    teams = v['teams'] == true;
    weaponIndex = ((v['weapon'] ?? 0) as num).toInt();
    grenades = v['grenades'] == true;
    maxHp = math.max(1, ((v['maxHp'] ?? 100) as num).toInt()); // rooms of older versions have 100
    state = (v['state'] ?? 'lobby').toString();
    winner = v['winner']?.toString();
    players = _playersOf(v['players']);
    notifyListeners();
    _restartIfAgreed();
  }

  static Map<String, PlayerState> _playersOf(Object? v) => {
        if (v is Map)
          for (final e in v.entries)
            if (e.value is Map) e.key.toString(): PlayerState.fromMap(e.key.toString(), e.value as Map),
      };

  /// What happened goes to everybody, and is cleared away once they had it.
  void _clearLater(DatabaseReference event) => Future.delayed(const Duration(seconds: 12), () => event.remove().catchError((_) {}));

  Future<void> backToLobby() => room.update({'state': 'lobby', 'winner': null});

  /// What the server asks to see before it takes a hit (database.rules.json).
  Map<String, Object?> _proof(String to, double sure) => {'to': to, 'sure': double.parse(sure.toStringAsFixed(2)), 'm': reach(to).metres.round()};

  /// Shooter-side hit, or several gathered within a moment. Returns true if it killed the target.
  /// [sure]: how surely the camera saw a person there. Nobody is hit without
  /// one, or from further away than a match is played.
  Future<bool> hit({required String to, required double sure, required HitZone zone, required double damage, required String weapon, int hits = 1, int beam = 0}) async {
    final mine = me, t = players[to];
    if (state != 'playing' || mine == null || t == null || !mine.alive || !t.alive || to == myId) return false;
    if (teams && mine.team == t.team) return false;
    if (sure < leastSure || reach(to).near != Near.close) return false;
    final proof = _proof(to, sure);
    final event = room.child('events').push(), hp = mode == GameMode.hp;
    Map<String, Object?> told(bool kill) => {
          'from': myId,
          'to': to,
          'zone': zone.name,
          'dmg': damage.round(),
          'w': weapon,
          if (beam > 0) 'c': beam,
          'kill': kill,
          'sure': proof['sure'],
          'm': proof['m'],
          'ts': ServerValue.timestamp,
        };
    // a plate takes the hit first
    final stopped = hp ? math.min(t.shield, damage) : 0.0, through = damage - stopped;
    if (hp) {
      final since = Net.now() - t.respawnAt;
      if (since >= 0 && since < 2000) return false; // just respawned: protected
    }
    final last = hp && t.hp - through < .5; // as far as this phone knows
    // One message, and the server does the sums. Reading, working it out and
    // writing back had to start over whenever the other player had moved.
    final way = Stopwatch()..start();
    await room.update({
      'players/$myId/aim': proof,
      'players/$to/hitsTaken': ServerValue.increment(hits),
      'players/$myId/hits': ServerValue.increment(hits),
      if (hp && through > 0) 'players/$to/hp': ServerValue.increment(-through),
      if (hp && stopped > 0) 'players/$to/shield': ServerValue.increment(-stopped),
      if (!last) 'events/${event.key}': told(false),
    });
    lastHitMs = way.elapsedMilliseconds;
    var kill = false;
    if (hp) {
      _hear();
      final now = players[to];
      if (now != null && now.alive && now.hp < .5) kill = await _takeDown(to);
      if (kill) await room.child('players/$myId/kills').set(ServerValue.increment(1));
      if (last || kill) await event.set(told(kill));
    }
    _clearLater(event);
    if (kill || !hp) await _checkWin();
    return kill;
  }

  /// Out of health: whoever says so first took him down, and only once.
  Future<bool> _takeDown(String id) async {
    final res = await room.child('players/$id/alive').runTransaction((v) => v == false ? Transaction.abort() : Transaction.success(false));
    if (!res.committed) return false;
    await room.update({
      'players/$id/hp': 0,
      'players/$id/deaths': ServerValue.increment(1),
      'players/$id/respawnAt': Net.now() + 5000,
    });
    return true;
  }

  /// Smoke, flash or pulse landed on [to]: their phone shows it.
  Future<void> affect(String to, Gear g, {required double sure}) async {
    final p = players[to];
    if (state != 'playing' || p == null || !p.alive || to == myId) return;
    if (teams && me?.team == p.team) return;
    if (sure < leastSure || reach(to).near != Near.close) return;
    final event = room.child('events').push();
    _clearLater(event);
    await event.set({'from': myId, 'to': to, 'zone': 'fx', 'dmg': 0, 'w': 'FX_${g.name.toUpperCase()}', 'secs': g.rule.secs, 'kill': false, 'sure': _proof(to, sure)['sure'], 'm': _proof(to, sure)['m'], 'ts': ServerValue.timestamp});
  }

  Future<void> plate(double amount) => meRef.child('shield').set(amount);

  Future<void> _checkWin() async {
    _hear();
    if (state != 'playing') return;
    final ps = players;
    String? w;
    if (teams) {
      for (final team in const ['A', 'B']) {
        final sum = ps.values.where((p) => p.team == team).fold<int>(0, (a, p) => a + p.score(mode));
        if (sum >= target) w = team;
      }
    } else {
      for (final p in ps.values) {
        if (p.score(mode) >= target) w = p.id;
      }
    }
    if (w == null) return;
    final res = await room.child('winner').runTransaction((v) => v == null ? Transaction.success(w) : Transaction.abort());
    if (res.committed) await room.child('state').set('ended');
  }

  /// Out of the fight for a while: recover some health.
  Future<void> heal(double amount, {double? upTo}) async {
    final top = upTo ?? maxHp * Combat.healUpTo, m = me;
    if (m == null || !m.alive || m.hp <= 0 || m.hp >= top) return;
    await meRef.child('hp').set(ServerValue.increment(math.min(amount, top - m.hp)));
  }

  static const leastSure = .5;

  /// How long the last hit took to reach the server.
  static int lastHitMs = 0;

  int _emptySince = 0, _downSince = 0;

  /// Bring me back after the respawn timer.
  Future<void> respawnIfDue() async {
    final m = me;
    if (m == null || state != 'playing') return;
    // whoever shot me lost the connection before he could say it
    final now = DateTime.now().millisecondsSinceEpoch;
    if (m.alive) {
      _downSince = 0;
      if (m.hp >= .5 || mode != GameMode.hp) {
        _emptySince = 0;
      } else if (_emptySince == 0) {
        _emptySince = now;
      } else if (now - _emptySince > 2500) {
        _emptySince = 0;
        await _takeDown(myId);
      }
      return;
    }
    // counted here: the time written by the shooter may still be on its way
    if (_downSince == 0) _downSince = now;
    if (now - _downSince >= 4800) {
      _downSince = now;
      await room.child('players/$myId').update({'hp': maxHp, 'alive': true, 'shield': null});
    }
  }

  bool _gone = false;
  void _hangUp() {
    _gone = true;
    geo.stop();
    _soon?.cancel();
    _evSub?.cancel();
    for (final x in _subs) {
      x.cancel();
    }
    _subs.clear();
  }

  Future<void> leave() async {
    _hangUp();
    try {
      if (isHost && players.length <= 1) {
        await room.remove();
      } else {
        await room.child('players/$myId').remove();
        if (isHost) {
          final next = players.keys.firstWhere((k) => k != myId, orElse: () => '');
          if (next.isNotEmpty) await room.child('hostId').set(next);
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _hangUp();
    _events.close();
    super.dispose();
  }
}


enum Circle { world, country, friends }

/// All-time standings shared by every player (top 50 shown in the app).
class Standings {
  static Future<void> record({required String name, required int kills, required int hits, required bool won}) async {
    try {
      await Net.init();
      final me = Net.db.ref('leaderboard/${Net.myId}'), rare = Loadout.wornOn(Loadout.selected);
      await me.update({
        'name': name,
        'xp': Progress.xp.value,
        'best': Honour.best,
        'streak': Honour.streak,
        'gun': rare?.id ?? weapons[Loadout.selected].id,
        'frame': Settings.frame,
        'kills': ServerValue.increment(kills),
        'hits': ServerValue.increment(hits),
        'wins': ServerValue.increment(won ? 1 : 0),
        'matches': ServerValue.increment(1),
        'ts': ServerValue.timestamp,
      });
      final all = (await me.child('kills').get()).value;
      if (Honour.country.isNotEmpty && all is num) await me.child(_near['kills']!).set(Honour.placed(Honour.country, all.toInt()));
    } catch (_) {}
  }

  /// At start-up: my line shows the rank, gun and country of today, also for
  /// players from before there were any. Never makes a new line.
  static Future<void> refresh() async {
    final m = await mine();
    if (m == null) return;
    final rare = Loadout.wornOn(Loadout.selected);
    await Net.db.ref('leaderboard/${Net.myId}').update({
      'xp': Progress.xp.value,
      'gun': rare?.id ?? weapons[Loadout.selected].id,
      'frame': Settings.frame,
      if (Honour.country.isNotEmpty)
        for (final e in _near.entries)
          if (m[e.key] is num) e.value: Honour.placed(Honour.country, (m[e.key] as num).toInt()),
    });
  }

  /// My own line, for my card.
  static Future<Map?> mine() async {
    try {
      await Net.init();
      final v = (await Net.db.ref('leaderboard/${Net.myId}').get().timeout(const Duration(seconds: 8))).value;
      return v is Map ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// A personal best in endless survival, for the table everyone sees.
  static Future<bool> survived({required String name, required int wave, required bool soldiers}) async {
    try {
      await Net.init();
      final me = Net.db.ref('leaderboard/${Net.myId}'), key = soldiers ? 'waveS' : 'waveD';
      final old = (await me.child(key).get()).value;
      if (old is num && old >= wave) return true;
      await me.update({'name': name, key: wave, 'waveTs': ServerValue.timestamp, if (Honour.country.isNotEmpty) _near[key]!: Honour.placed(Honour.country, wave)});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The same numbers with the country in front, to sort one country alone.
  static const _near = {'kills': 'ck', 'waveS': 'cs', 'waveD': 'cd'};

  /// The best fifty by [by]: kills, or the best wave (waveS, waveD); in the
  /// world, in this country, or among the people met in a room.
  static Future<List<Map<String, dynamic>>> top([String by = 'kills', Circle circle = Circle.world]) async {
    await Net.init();
    final all = Net.db.ref('leaderboard');
    final Object? v;
    if (circle == Circle.friends) {
      final ids = [Net.myId, ...Honour.friends];
      final got = await Future.wait(ids.map((id) => all.child(id).get()));
      v = {for (var i = 0; i < ids.length; i++) if (got[i].value is Map) ids[i]: got[i].value};
    } else if (circle == Circle.country) {
      final cc = Honour.country;
      v = cc.isEmpty ? null : (await all.orderByChild(_near[by]!).startAt('${cc}_').endAt('${cc}_~').limitToLast(50).once()).snapshot.value; // once(): also works where the index is not published yet
    } else {
      v = (await all.orderByChild(by).limitToLast(50).get()).value;
    }
    final out = <Map<String, dynamic>>[];
    if (v is Map) {
      v.forEach((k, p) {
        if (p is Map) {
          out.add({
            'id': k.toString(),
            'name': (p['name'] ?? '?').toString(),
            'kills': ((p['kills'] ?? 0) as num).toInt(),
            'wins': ((p['wins'] ?? 0) as num).toInt(),
            'hits': ((p['hits'] ?? 0) as num).toInt(),
            'matches': ((p['matches'] ?? 0) as num).toInt(),
            for (final k in const ['xp', 'best', 'streak']) k: ((p[k] ?? 0) as num).toInt(),
            for (final k in const ['gun', 'frame']) k: '${p[k] ?? ''}',
            if (by != 'kills') by: ((p[by] ?? 0) as num).toInt(),
          });
        }
      });
    }
    if (by != 'kills') out.removeWhere((r) => r[by] == 0);
    out.sort((a, b) => (b[by] as int).compareTo(a[by] as int));
    return out;
  }
}
