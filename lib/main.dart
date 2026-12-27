import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bgm.dart';
import 'hud.dart';
import 'focus_mode.dart';
import 'i18n.dart';
import 'insights.dart';
import 'language_screen.dart';
import 'own_ads.dart';
import 'settings.dart';
import 'sfx.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.load();
  await Settings.load();
  Insights.start(); // on its own, the game does not wait for it
  await Bgm.setup();
  await FocusMode.load();
  if (Settings.saver) FocusMode.frameRate(true);
  await FocusMode.loadCameraAngle();
  Sfx.instance.init();
  // the top of the phone to the left; iOS names the same position the other way round
  SystemChrome.setPreferredOrientations([defaultTargetPlatform == TargetPlatform.iOS ? DeviceOrientation.landscapeRight : DeviceOrientation.landscapeLeft]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const LaserArenaApp());
}

class AppColors {
  static const bg = Color(0xFF0B0F14);
  static const card = Color(0xFF141B24);
  static const line = Color(0xFF243142);
  static const ink = Color(0xFFEEF4FB);
  static const mute = Color(0xFF8DA0B5);
  static const acc = Color(0xFF00E5FF);
  static const hot = Color(0xFFFF2E63);
  static const ok = Color(0xFF3CFF8F);
}

class LaserArenaApp extends StatelessWidget {
  const LaserArenaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Lang.index,
      builder: (_, __, ___) => _app(),
    );
  }

  Widget _app() {
    return MaterialApp(
      navigatorKey: OwnAds.nav,
      title: 'Laser Live',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: const ColorScheme.dark(primary: AppColors.acc, secondary: AppColors.hot, surface: AppColors.card),
        fontFamily: 'Rubik',
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(textDirection: Lang.direction, child: child!),
      home: const SplashScreen(),
    );
  }
}


/// Short branded loading screen on launch.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..forward();

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((st) {
      if (st == AnimationStatus.completed && mounted) {
        Navigator.of(context).pushReplacement(PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, __, ___) => Lang.chosen ? FocusMode.firstScreen() : const LanguageScreen(),
          transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
        ));
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = Curves.easeOutCubic.transform((_c.value * 1.6).clamp(0, 1));
          return Stack(fit: StackFit.expand, children: [
            Opacity(opacity: t, child: Transform.scale(scale: 1.06 - _c.value * .04, child: Image.asset('assets/menu/splash.webp', fit: BoxFit.cover))),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x33000000), Color(0x00000000), Color(0xE6000000)], stops: [0, .45, 1]))),
            Align(alignment: const Alignment(0, .86), child: Opacity(
              opacity: t,
              child: Transform.scale(
                scale: 0.92 + t * 0.08,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('LASER LIVE', style: teko(72).copyWith(letterSpacing: 6)),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 260,
                      height: 3,
                      child: Stack(children: [
                        Container(color: const Color(0x22FFFFFF)),
                        FractionallySizedBox(widthFactor: _c.value, child: Container(color: const Color(0xFFF2A900))),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Text(tr('loading'), style: teko(16 * Lang.k, color: const Color(0x88FFFFFF), w: FontWeight.w500).copyWith(letterSpacing: 4)),
                  ]),
                ),
              ),
            )),
          ]);
        },
      ),
    );
  }
}
