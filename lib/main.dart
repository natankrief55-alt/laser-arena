import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'lobby_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft]);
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
    return MaterialApp(
      title: 'זירת לייזר',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: const ColorScheme.dark(primary: AppColors.acc, secondary: AppColors.hot, surface: AppColors.card),
        fontFamily: 'sans-serif',
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const LobbyScreen(),
    );
  }
}
