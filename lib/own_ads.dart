import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'hud.dart';
import 'i18n.dart';
import 'match.dart';
import 'ui.dart';

/// An advert the owner made in the admin page.
class OwnAd {
  final String id, title, button, url, from, to;
  final int seconds, version;
  final bool between, reward; // where it may be shown
  const OwnAd({required this.id, this.title = '', this.button = '', this.url = '', this.from = '', this.to = '', this.seconds = 8, this.version = 0, this.between = true, this.reward = true});

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

  /// Null when it is switched off or broken.
  static OwnAd? parse(String id, Object? m) {
    if (m is! Map || m['on'] == false || !_id.hasMatch(id)) return null;
    String s(String k) => '${m[k] ?? ''}'.trim();
    int n(String k, int d) => m[k] is num ? (m[k] as num).toInt() : d;
    final link = Uri.tryParse(s('url'));
    return OwnAd(
      id: id, title: s('title'), button: s('button'), from: s('from'), to: s('to'), //
      url: link != null && link.scheme == 'https' && link.host.isNotEmpty ? s('url') : '',
      seconds: n('secs', 8).clamp(3, 30), version: n('v', 0), between: m['between'] != false, reward: m['reward'] != false,
    );
  }

  /// Both days belong to it.
  bool runs(DateTime now) {
    final d = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return (from.isEmpty || d.compareTo(from) >= 0) && (to.isEmpty || d.compareTo(to) <= 0);
  }
}

/// The owner's own adverts: config/own says which and when, adpics/<id> holds
/// the pictures. Every picture is fetched once and kept on the phone.
class OwnAds {
  static final GlobalKey<NavigatorState> nav = GlobalKey();
  static bool on = false;
  static int share = 100; // % of the adverts, when Google has one as well
  static List<OwnAd> ads = const [];
  static final Map<String, Uint8List> _pics = {};
  static bool _fetching = false;
  static math.Random rng = math.Random();

  /// Stands in for the pictures' store in tests.
  @visibleForTesting
  static Future<Uint8List?> Function(OwnAd ad)? fakePicture;

  static String _key(OwnAd a) => '${a.id}_${a.version}';

  static void apply(Object? m) {
    on = m is Map && m['on'] == true;
    share = m is Map && m['share'] is num ? (m['share'] as num).toInt().clamp(0, 100) : 100;
    final list = m is Map ? m['list'] : null;
    ads = [if (list is Map) for (final e in list.entries) OwnAd.parse('${e.key}', e.value)].nonNulls.toList();
    final keep = {for (final a in ads) _key(a)};
    _pics.removeWhere((k, _) => !keep.contains(k));
  }

  /// Those that can be shown now: in their days, with the picture here.
  static List<OwnAd> _here(DateTime now, bool reward) =>
      !on ? const [] : [for (final a in ads) if ((reward ? a.reward : a.between) && a.runs(now) && _pics.containsKey(_key(a))) a];

  static bool ready(DateTime now, {required bool reward}) => _here(now, reward).isNotEmpty;

  /// Whose turn it is. Null: Google's.
  static OwnAd? pick(DateTime now, {required bool reward, required bool google}) {
    final l = _here(now, reward);
    if (l.isEmpty || (google && rng.nextInt(100) >= share)) return null;
    return l[rng.nextInt(l.length)];
  }

  /// Brings the pictures that are missing.
  static Future<void> fetch(DateTime now, VoidCallback arrived) async {
    if (!on || _fetching) return;
    _fetching = true;
    try {
      for (final a in [...ads]) {
        if (_pics.containsKey(_key(a)) || !a.runs(now)) continue;
        try {
          final b = await (fakePicture ?? _bring)(a);
          if (b == null || b.isEmpty || !ads.contains(a)) continue;
          _pics[_key(a)] = b;
          arrived();
        } catch (_) {}
      }
    } finally {
      _fetching = false;
    }
  }

  static Future<Uint8List?> _bring(OwnAd a) async {
    final f = File('${Directory.systemTemp.path}/own_${_key(a)}.img');
    if (await f.exists()) return f.readAsBytes();
    final v = (await Net.db.ref('adpics/${a.id}').get().timeout(const Duration(seconds: 20))).value;
    if (v is! String) return null;
    final b = base64Decode(v.substring(v.indexOf(',') + 1));
    f.writeAsBytes(b).then((_) {}, onError: (_) {});
    return b;
  }

  /// True when it was on the screen for its whole time.
  static Future<bool> show(OwnAd a, {VoidCallback? opened}) async {
    final n = nav.currentState, pic = _pics[_key(a)];
    if (n == null || pic == null) return false;
    return await n.push<bool>(PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, __, ___) => OwnAdScreen(ad: a, picture: MemoryImage(pic), opened: opened),
          transitionsBuilder: (_, a, __, c) => FadeTransition(opacity: a, child: c),
        )) ??
        false;
  }
}

/// The advert itself: the whole picture, a button to its page, and a clock
/// that turns into a cross.
class OwnAdScreen extends StatefulWidget {
  final OwnAd ad;
  final ImageProvider picture;
  final VoidCallback? opened;
  const OwnAdScreen({super.key, required this.ad, required this.picture, this.opened});

  @override
  State<OwnAdScreen> createState() => _OwnAdScreenState();
}

class _OwnAdScreenState extends State<OwnAdScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Duration(seconds: widget.ad.seconds))
    ..addStatusListener((s) => s == AnimationStatus.completed && mounted ? setState(() {}) : null)
    ..forward();
  bool _counted = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (!_counted) widget.opened?.call();
    _counted = true;
    try {
      await launchUrl(Uri.parse(widget.ad.url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _close() => Navigator.of(context).pop(true);

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad, done = _c.isCompleted, link = ad.url.isNotEmpty;
    Widget picture(BoxFit fit) => Image(image: widget.picture, fit: fit, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink());
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) => !did && done ? _close() : null,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          // what the picture leaves empty is filled with itself, out of focus
          ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.clamp), child: picture(BoxFit.cover)),
          const ColoredBox(color: Color(0x73000000)),
          GestureDetector(behavior: HitTestBehavior.opaque, onTap: link ? _open : null, child: picture(BoxFit.contain)),
          SafeArea(
            minimum: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            child: Stack(children: [
              Align(
                alignment: Alignment.topLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(3)),
                  child: Text(t('own_ad'), style: rubik(12, color: Colors.white)),
                ),
              ),
              Align(
                alignment: Alignment.topRight,
                child: done
                    ? Tap(onTap: _close, child: const _Round(child: Icon(Icons.close, size: 24, color: Colors.white)))
                    : AnimatedBuilder(
                        animation: _c,
                        builder: (_, __) => _Round(
                          part: _c.value,
                          child: Text('${(ad.seconds * (1 - _c.value)).ceil()}', style: teko(22)),
                        ),
                      ),
              ),
              if (link || ad.title.isNotEmpty)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (ad.title.isNotEmpty)
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          color: const Color(0xB3000000),
                          child: Text(ad.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rubik(17)),
                        ),
                      ),
                    if (link)
                      Tap(
                        onTap: _open,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
                          color: const Color(0xFF4F7F3A),
                          child: Text(ad.button.isEmpty ? t('own_more') : ad.button, maxLines: 1, style: rubik(17)),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Round extends StatelessWidget {
  final Widget child;
  final double? part;
  const _Round({required this.child, this.part});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 44,
        height: 44,
        child: Stack(alignment: Alignment.center, children: [
          Container(decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xB3000000))),
          if (part != null) SizedBox(width: 40, height: 40, child: CircularProgressIndicator(value: part, strokeWidth: 2.5, color: Colors.white)),
          child,
        ]),
      );
}
