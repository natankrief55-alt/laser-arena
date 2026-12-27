import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'insights.dart';
import 'match.dart';
import 'own_ads.dart';
import 'season.dart';
import 'wallet.dart';

/// Where an ad can be watched for a reward. Always the player's choice, and
/// never while somebody is fighting.
enum AdSpot { revive, aid, twice, spin, chest, smoke, shield, boost }

class AdRule {
  bool on = true;
  int daily, reward; // what the reward counts is up to the place
  AdRule(this.daily, this.reward);
}

/// Ads: what is allowed (config/ads in the admin), what was watched today,
/// and what is behind it: the owner's own adverts and Google's ad kit. Until real ad units are entered in the
/// admin, Google's public test ads are shown.
class Ads {
  // ---- what the admin decides
  static bool google = false; // Google's adverts; the owner's have their own switch
  static bool get on => google || OwnAds.on;
  static int perDay = 15; // all places together, 0: no limit
  static int every = 3, gapMinutes = 3; // the full screen ads between games
  static int chestHours = 4;
  static final Map<AdSpot, AdRule> rules = {
    AdSpot.revive: AdRule(5, 50), // % of full health
    AdSpot.aid: AdRule(3, 20), // coins, beside one grenade
    AdSpot.twice: AdRule(5, 60), // most coins it adds
    AdSpot.spin: AdRule(2, 1),
    AdSpot.chest: AdRule(3, 1),
    AdSpot.smoke: AdRule(1, 1),
    AdSpot.shield: AdRule(3, 1),
    AdSpot.boost: AdRule(3, 150), // season points
  };
  static String _rewardedId = '', _betweenId = '';

  static const _tests = {
    TargetPlatform.android: ('ca-app-pub-3940256099942544/5224354917', 'ca-app-pub-3940256099942544/1033173712'),
    TargetPlatform.iOS: ('ca-app-pub-3940256099942544/1712485313', 'ca-app-pub-3940256099942544/4411468910'),
  };
  static bool get testing => _rewardedId.isEmpty;

  static void apply(Map m) {
    int n(Object? v, int old, [int hi = 1000]) => v is num ? v.toInt().clamp(0, hi) : old;
    if (m['enabled'] is bool) google = m['enabled'] as bool;
    perDay = n(m['perDay'], perDay);
    every = n(m['interstitialEvery'], every);
    gapMinutes = n(m['gapMinutes'], gapMinutes);
    chestHours = math.max(1, n(m['chestHours'], chestHours, 168));
    final spots = m['spots'];
    if (spots is Map) {
      for (final e in rules.entries) {
        final s = spots[e.key.name];
        if (s is! Map) continue;
        if (s['on'] is bool) e.value.on = s['on'] as bool;
        e.value.daily = n(s['daily'], e.value.daily);
        e.value.reward = n(s['reward'], e.value.reward, 10000);
      }
    }
    final u = m[defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'];
    String unit(String k) {
      final s = u is Map ? '${u[k] ?? ''}'.trim() : '';
      return RegExp(r'^ca-app-pub-\d+/\d+$').hasMatch(s) ? s : '';
    }

    final a = unit('rewarded'), b = unit('interstitial');
    if (a != _rewardedId || b != _betweenId) {
      _rewardedId = a;
      _betweenId = b;
      _drop();
    }
    version.value++;
    if (on) prepare();
  }

  /// config/own: the owner's adverts.
  static void applyOwn(Object? m) {
    OwnAds.apply(m);
    version.value++;
    if (on) prepare();
  }

  // ---- what the player did
  static final ValueNotifier<int> version = ValueNotifier(0);
  static final Map<String, int> _seen = {};
  static int _day = -1, _games = 0, _allGames = 0, _chestAt = 0, _lastAd = 0;
  static bool shieldNext = false; // paid for with an ad, waits for the next game

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;
  static int get _now => clock().millisecondsSinceEpoch;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    Map m = {};
    try {
      m = jsonDecode(p.getString('ads') ?? '{}') as Map;
    } catch (_) {}
    int n(String k, [int d = 0]) => (m[k] as num?)?.toInt() ?? d;
    _day = n('day', -1);
    _seen
      ..clear()
      ..addAll({for (final e in (m['seen'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt()});
    _allGames = n('games');
    _games = 0;
    _chestAt = n('chestAt');
    _lastAd = 0;
    shieldNext = m['shield'] == true;
    version.value++;
  }

  static Future<void> _save() async {
    version.value++;
    final p = await SharedPreferences.getInstance();
    await p.setString('ads', jsonEncode({'day': _day, 'seen': _seen, 'games': _allGames, 'chestAt': _chestAt, 'shield': shieldNext}));
  }

  static void _turnDay() {
    final d = Season.dayOf(clock());
    if (d == _day) return;
    _day = d;
    _seen.clear();
  }

  static int seen(AdSpot s) {
    _turnDay();
    return _seen[s.name] ?? 0;
  }

  /// Allowed now; whether an ad is there is [ready].
  static bool can(AdSpot s) {
    final r = rules[s]!;
    return on && r.on && seen(s) < r.daily && (perDay == 0 || _seen.values.fold(0, (a, b) => a + b) < perDay);
  }

  /// The button may be shown: allowed, and an ad is waiting.
  static bool offers(AdSpot s) => can(s) && ready;

  // ---- the ads themselves
  /// Stands in for the ad kit in tests.
  @visibleForTesting
  static Future<bool> Function()? fake;

  static RewardedAd? _rewarded;
  static InterstitialAd? _between;
  static int _rewardedAt = 0, _betweenAt = 0;
  static bool _started = false, _allowed = false, _loading = false, _loadingBetween = false;
  static int _tries = 0;
  static Timer? _again;
  static bool showing = false;

  static bool _fresh(int at) => _now - at < 55 * 60000; // Google drops them after an hour
  static bool get _googleReady => google && (fake != null || (_rewarded != null && _fresh(_rewardedAt)));
  static bool get ready => _googleReady || OwnAds.ready(clock(), reward: true);

  static bool get _phone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Asks for consent where the law wants it, starts the kit and loads an ad.
  static Future<void> prepare() async {
    if (OwnAds.on) OwnAds.fetch(clock(), () => version.value++);
    if (!google || fake != null || !_phone) return;
    if (!_started) {
      _started = true;
      try {
        await _consent();
        await MobileAds.instance.updateRequestConfiguration(RequestConfiguration(maxAdContentRating: MaxAdContentRating.t));
        await MobileAds.instance.initialize();
        _allowed = testing || await ConsentInformation.instance.canRequestAds();
      } catch (_) {
        _started = false;
        return;
      }
    }
    if (_allowed) _load();
  }

  static Future<void> _consent() {
    final done = Completer<void>();
    void end() => done.isCompleted ? null : done.complete();
    ConsentInformation.instance.requestConsentInfoUpdate(ConsentRequestParameters(), () => ConsentForm.loadAndShowConsentFormIfRequired((_) => end()), (_) => end());
    // the form may stay open as long as the player reads it
    return done.future;
  }

  /// Settings must offer the choice again where the law wants it.
  static Future<bool> get privacyNeeded async {
    if (!_started || !_phone) return false;
    try {
      return await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  static Future<void> privacy() async {
    try {
      await ConsentForm.showPrivacyOptionsForm((_) {});
      _allowed = testing || await ConsentInformation.instance.canRequestAds();
    } catch (_) {}
  }

  static void _drop() {
    _rewarded?.dispose();
    _between?.dispose();
    _rewarded = null;
    _between = null;
  }

  static void _load() {
    if (!google || !_allowed) return;
    final test = _tests[defaultTargetPlatform]!;
    if (_rewarded != null && !_fresh(_rewardedAt)) {
      _rewarded!.dispose();
      _rewarded = null;
    }
    if (_rewarded == null && !_loading) {
      _loading = true;
      final id = testing ? test.$1 : _rewardedId;
      RewardedAd.load(
        adUnitId: id,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(onAdLoaded: (ad) {
          _loading = false;
          _tries = 0;
          _rewarded = ad;
          _rewardedAt = _now;
          version.value++;
        }, onAdFailedToLoad: (_) {
          _loading = false;
          _retry();
        }),
      );
    }
    if (_between != null && !_fresh(_betweenAt)) {
      _between!.dispose();
      _between = null;
    }
    // with real rewarded ads but no unit for these, there are none
    if (_between == null && !_loadingBetween && _wantBetween(1) && (testing || _betweenId.isNotEmpty)) {
      _loadingBetween = true;
      InterstitialAd.load(
        adUnitId: testing ? test.$2 : _betweenId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(onAdLoaded: (ad) {
          _loadingBetween = false;
          _between = ad;
          _betweenAt = _now;
        }, onAdFailedToLoad: (_) => _loadingBetween = false),
      );
    }
  }

  /// No ad or no network: again after 15 s, 30 s, 1 min ... 5 min.
  static void _retry() {
    _again?.cancel();
    _again = Timer(Duration(seconds: math.min(300, 15 << math.min(_tries++, 5))), _load);
  }

  /// Shows the ad. True when the player watched enough of it for the reward.
  static Future<bool> watch(AdSpot s) async {
    if (showing || !offers(s)) return false;
    showing = true;
    var got = false;
    try {
      final own = OwnAds.pick(clock(), reward: true, google: _googleReady);
      got = own != null
          ? await _showOwn(own)
          : fake != null
              ? await fake!()
              : await _show();
    } catch (_) {
    } finally {
      showing = false;
    }
    if (got) {
      _turnDay();
      _seen[s.name] = seen(s) + 1;
      _lastAd = _now;
      await _save();
      _count(s.name);
      Insights.event('ad_reward', {'place': s.name});
    }
    prepare();
    version.value++;
    return got;
  }

  static Future<bool> _showOwn(OwnAd a) async {
    final seen = await OwnAds.show(a, opened: () => _count('tap_${a.id}'));
    if (seen) _count('own_${a.id}');
    return seen;
  }

  static Future<bool> _show() async {
    final ad = _rewarded!, done = Completer<void>();
    _rewarded = null;
    var got = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) => done.isCompleted ? null : done.complete(),
      onAdFailedToShowFullScreenContent: (_, __) => done.isCompleted ? null : done.complete(),
    );
    await ad.show(onUserEarnedReward: (_, __) => got = true);
    await done.future;
    // some networks report the reward just after the ad is closed
    if (!got) await Future.delayed(const Duration(milliseconds: 400));
    ad.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    return got;
  }

  // ---- between games

  /// A game ended; from here an ad between games is counted.
  static void gameOver() {
    _games++;
    _allGames++;
    _save();
    prepare();
  }

  /// Newcomers and those who bought the season's premium get none.
  static bool _wantBetween(int early) => on && every > 0 && _allGames > 3 && !Season.paid && _games + early >= every;

  /// Back in a menu after a game: now and then an ad comes by itself, never
  /// soon after another one.
  static Future<void> between() async {
    if (showing || !_wantBetween(0) || _now - _lastAd < gapMinutes * 60000) return;
    final ad = _between, googles = google && (fake != null || (ad != null && _fresh(_betweenAt)));
    final own = OwnAds.pick(clock(), reward: false, google: googles);
    if (own == null && !googles) return;
    showing = true;
    _games = 0;
    _lastAd = _now;
    try {
      if (own != null) {
        await _showOwn(own);
      } else if (fake != null) {
        await fake!();
      } else {
        _between = null;
        final done = Completer<void>();
        void end() => done.isCompleted ? null : done.complete();
        ad!.fullScreenContentCallback = FullScreenContentCallback(onAdDismissedFullScreenContent: (_) => end(), onAdFailedToShowFullScreenContent: (_, __) => end());
        await ad.show();
        await done.future;
        ad.dispose();
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      }
      _count('between');
      Insights.event('ad_between');
    } catch (_) {
    } finally {
      showing = false;
    }
  }

  /// Views by place and day, for the admin.
  static void _count(String what) {
    if (fake != null) return;
    final d = clock().toUtc(), day = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    // counted up on the server: players may not read these numbers, so a
    // transaction would be refused
    try {
      Net.db.ref('stats/ads/$day/$what').set(ServerValue.increment(1)).then((_) {}, onError: (_) {});
    } catch (_) {}
  }

  // ---- the supply chest

  /// Time until it opens by itself; zero: now.
  static Duration get chestIn {
    final all = chestHours * 3600000, left = _chestAt - _now;
    // a clock that was set back must not lock it for days
    return Duration(milliseconds: left > all ? all : math.max(0, left));
  }

  static bool get chestReady => chestIn == Duration.zero;

  static const _chest = [(40, 'coins:3'), (30, 'coins:5'), (12, 'coins:10'), (5, 'gear:smoke:1'), (6, 'gear:frag:1'), (4, 'gear:medkit:1'), (3, 'gear:flash:1')];
  static const chestXp = 60;

  /// Takes what is inside. Null: this season's free limit is reached, and
  /// season points are given in its place.
  static Future<Prize?> openChest([math.Random? rng]) async {
    _chestAt = _now + chestHours * 3600000;
    await _save();
    return crate(rng);
  }

  /// The inside of a crate; also what a beaten boss in survival leaves.
  static Future<Prize?> crate([math.Random? rng]) async {
    var roll = (rng ?? math.Random()).nextInt(100), i = 0;
    while (roll >= _chest[i].$1) {
      roll -= _chest[i++].$1;
    }
    final p = Prize.parse(_chest[i].$2)!;
    if (Wallet.room(p.worth) < p.worth) {
      Season.bonus(chestXp);
      return null;
    }
    await p.give(paid: false);
    if (p.kind == PrizeKind.gear) Wallet.countWorth(p.worth);
    return p;
  }

  // ---- the shield

  static Future<void> keepShield() {
    shieldNext = true;
    return _save();
  }

  /// True once, for the game that starts now.
  static bool useShield() {
    if (!shieldNext) return false;
    shieldNext = false;
    _save();
    return true;
  }
}
