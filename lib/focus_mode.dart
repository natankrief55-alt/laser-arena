import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_screen.dart';
import 'hud.dart';
import 'i18n.dart';
import 'ui.dart';
import 'world.dart';

/// Do Not Disturb while the game is on screen (see ci/android/Focus.kt).
class FocusMode {
  static const _ch = MethodChannel('laser_arena/focus');

  /// The question was already shown once on this phone.
  static bool asked = true;
  static bool wanted = false;
  static bool granted = false;
  static bool get active => wanted && granted;

  static Future<void> load() async {
    asked = (await SharedPreferences.getInstance()).getBool('focusAsked') ?? false;
    await refresh();
  }

  /// The back camera's real horizontal angle for a 16:9 picture.
  static Future<void> loadCameraAngle() async {
    try {
      final a = await _ch.invokeMethod<double>('cameraFov');
      if (a != null && a > 40 && a < 110) cameraFov = a;
    } catch (_) {}
  }

  /// Lets go of camera pictures the game is done with. Android keeps every one
  /// of them until it next collects garbage, which in a calm game may be never.
  static Future<void> tidy() async {
    try {
      await _ch.invokeMethod('tidy');
    } catch (_) {}
  }

  /// Battery saver: the screen draws 60 times a second and not 120.
  static Future<void> frameRate(bool save) async {
    try {
      await _ch.invokeMethod('fps', save ? 60 : 0);
    } catch (_) {}
  }

  static Future<void> refresh() async {
    try {
      granted = await _ch.invokeMethod<bool>('granted') ?? false;
      wanted = await _ch.invokeMethod<bool>('wanted') ?? false;
    } catch (_) {
      asked = true; // not available on this platform
    }
  }

  static Future<void> markAsked() async {
    asked = true;
    await (await SharedPreferences.getInstance()).setBool('focusAsked', true);
  }

  /// Turning it on opens the phone's permission screen when still needed.
  static Future<void> set(bool on) async {
    try {
      await _ch.invokeMethod('set', on);
      await refresh();
      if (on && !granted) await _ch.invokeMethod('ask');
    } catch (_) {}
  }

  /// The screen after the splash / language choice.
  static Widget firstScreen() => asked ? const HomeScreen() : const FocusScreen();
}

/// Shown once: explains focus mode and asks to allow it.
class FocusScreen extends StatefulWidget {
  const FocusScreen({super.key});

  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> with WidgetsBindingObserver {
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state != AppLifecycleState.resumed || !_waiting) return;
    await FocusMode.set(true);
    if (FocusMode.granted) _done();
  }

  Future<void> _allow() async {
    await FocusMode.refresh();
    _waiting = !FocusMode.granted;
    await FocusMode.set(true);
    if (FocusMode.granted) _done();
  }

  Future<void> _later() async {
    _waiting = false;
    await FocusMode.set(false);
    _done();
  }

  Future<void> _done() async {
    _waiting = false;
    await FocusMode.markAsked();
    if (mounted) Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kNavyDark,
      body: ArenaBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                width: 560,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.do_not_disturb_on_outlined, color: kMint, size: 40),
                  const SizedBox(height: 6),
                  Text(t('focus_mode'), style: title(32 * Lang.k)),
                  const SizedBox(height: 10),
                  Text(t('focus_desc'), textAlign: TextAlign.center, style: rubik(15, w: FontWeight.w400)),
                  const SizedBox(height: 8),
                  Text(t('focus_how'), textAlign: TextAlign.center, style: rubik(13, color: Colors.white70, w: FontWeight.w400)),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(child: SlantButton(label: t('focus_later'), color: kPanelHi, onTap: _later)),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: SlantButton(label: t('focus_ok'), color: kGo, onTap: _allow)),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
