import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_screen.dart';
import 'main.dart';
import 'weapons.dart';

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final _name = TextEditingController();
  int _color = 0;
  String _msg = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      setState(() {
        _name.text = p.getString('name') ?? '';
        _color = p.getInt('color') ?? 0;
      });
    });
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('name', _name.text.trim());
    await p.setInt('color', _color);
  }

  void _training() {
    if (_name.text.trim().isEmpty) {
      setState(() => _msg = 'צריך לכתוב שם');
      return;
    }
    _save();
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GameScreen(playerName: _name.text.trim(), shirt: _color),
    ));
  }

  void _soon() => setState(() => _msg = 'משחק מרובה משתתפים מגיע בשלב הבא 🔥');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ShaderMask(
                          shaderCallback: (r) => const LinearGradient(colors: [AppColors.acc, AppColors.hot]).createShader(r),
                          child: const Text('זירת לייזר',
                              style: TextStyle(fontSize: 46, fontWeight: FontWeight.w900, color: Colors.white, height: 1)),
                        ),
                        const SizedBox(height: 6),
                        const Text('קרב AR אמיתי דרך המצלמה', style: TextStyle(color: AppColors.mute)),
                        const SizedBox(height: 18),
                        _card([
                          const Text('השם שלך', style: TextStyle(color: AppColors.mute, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _name,
                            maxLength: 14,
                            decoration: const InputDecoration(border: OutlineInputBorder(), counterText: '', hintText: 'למשל: נתן'),
                          ),
                          const SizedBox(height: 12),
                          const Text('צבע החולצה שלך', style: TextStyle(color: AppColors.mute, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (var i = 0; i < shirtColors.length; i++)
                                GestureDetector(
                                  onTap: () => setState(() => _color = i),
                                  child: Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: shirtColors[i].color,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: i == _color ? Colors.white : Colors.white24, width: i == _color ? 3 : 1.5),
                                      boxShadow: i == _color ? [const BoxShadow(color: AppColors.acc, blurRadius: 10)] : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 70),
                        _card([
                          _bigButton('אימון לבד', AppColors.acc, Colors.black, _training),
                          const SizedBox(height: 10),
                          _bigButton('יצירת חדר', AppColors.hot, Colors.white, _soon),
                          const SizedBox(height: 10),
                          _bigButton('הצטרפות עם קוד', AppColors.line, Colors.white, _soon),
                        ]),
                        const SizedBox(height: 10),
                        Text(_msg, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.hot, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _bigButton(String label, Color bg, Color fg, VoidCallback onTap) => SizedBox(
        height: 54,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          onPressed: onTap,
          child: Text(label),
        ),
      );
}
