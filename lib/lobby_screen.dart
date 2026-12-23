import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_screen.dart';
import 'hud.dart';
import 'loadout_screen.dart';
import 'match.dart';
import 'room_screen.dart';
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
    Loadout.load().then((_) {
      if (mounted) setState(() {});
    });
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
      _editProfile();
      return;
    }
    _save();
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GameScreen(playerName: _name.text.trim(), shirt: _color, startWeapon: Loadout.selected),
    ));
  }

  bool _busy = false;

  bool _checkName() {
    if (_name.text.trim().isEmpty) {
      _editProfile();
      return false;
    }
    _save();
    return true;
  }

  Future<void> _run(Future<MatchSession?> Function() f, String failMsg) async {
    setState(() {
      _busy = true;
      _msg = 'מתחבר…';
    });
    try {
      final s = await f().timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (s == null) {
        setState(() => _msg = failMsg);
      } else {
        setState(() => _msg = '');
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RoomScreen(session: s)));
      }
    } catch (e) {
      if (mounted) setState(() => _msg = 'בעיית חיבור לשרת. בדוק אינטרנט ונסה שוב.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _create() {
    if (!_checkName() || _busy) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      builder: (ctx) => SingleChildScrollView(
        child: CreateRoomSheet(onCreate: (mode, target, teams, weapon, grenades) {
          Navigator.of(ctx).pop();
          _run(() => MatchSession.create(name: _name.text.trim(), color: _color, mode: mode, target: target, teams: teams, weapon: weapon, grenades: grenades), 'לא הצלחתי ליצור חדר');
        }),
      ),
    );
  }

  void _join() {
    if (!_checkName() || _busy) return;
    final codeCtl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('הצטרפות לחדר'),
          content: TextField(
            controller: codeCtl,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 32, letterSpacing: 8),
            decoration: const InputDecoration(hintText: '0000', counterText: ''),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('ביטול')),
            FilledButton(
              onPressed: () {
                final c = codeCtl.text.trim();
                Navigator.of(ctx).pop();
                if (c.length != 4) {
                  setState(() => _msg = 'קוד חדר הוא 4 ספרות');
                  return;
                }
                _run(() => MatchSession.join(code: c, name: _name.text.trim(), color: _color), 'לא נמצא חדר עם הקוד $c');
              },
              child: const Text('הצטרפות'),
            ),
          ],
        ),
      ),
    );
  }

  void _editProfile() {
    final ctl = TextEditingController(text: _name.text);
    var color = _color;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF15181D),
            shape: const BeveledRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
            title: Text('פרופיל לוחם', style: rubik(20, w: FontWeight.w900)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: ctl,
                  maxLength: 14,
                  autofocus: _name.text.isEmpty,
                  decoration: const InputDecoration(labelText: 'כינוי', counterText: ''),
                ),
                const SizedBox(height: 14),
                Text('צבע החולצה שאתה לובש', style: rubik(14, color: kHudDim, w: FontWeight.w400)),
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (var i = 0; i < shirtColors.length; i++)
                    GestureDetector(
                      onTap: () => setD(() => color = i),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: shirtColors[i].color,
                          border: Border.all(color: i == color ? _kGold : Colors.white24, width: i == color ? 3 : 1),
                        ),
                      ),
                    ),
                ]),
              ],
            ),
            actions: [
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _kGold, foregroundColor: Colors.black),
                onPressed: () {
                  setState(() {
                    _name.text = ctl.text.trim();
                    _color = color;
                    _msg = '';
                  });
                  _save();
                  Navigator.of(ctx).pop();
                },
                child: const Text('שמירה'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final name = _name.text.trim();
    return Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const MenuBackground(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 14, 28, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // top bar
                  Row(
                    children: [
                      const _Logo(),
                      const Spacer(),
                      GestureDetector(
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoadoutScreen()));
                          if (mounted) setState(() {});
                        },
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(color: const Color(0x88000000), border: Border.all(color: const Color(0x33FFFFFF))),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(width: 64, child: Image.asset(weapons[Loadout.selected].thumb, fit: BoxFit.contain)),
                            const SizedBox(width: 8),
                            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('נשק', style: rubik(11, color: kHudDim, w: FontWeight.w400)),
                              Text(weapons[Loadout.selected].code, style: teko(20, color: _kGold)),
                            ]),
                          ]),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: _editProfile,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                          decoration: BoxDecoration(
                            color: const Color(0x88000000),
                            border: Border.all(color: const Color(0x33FFFFFF)),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 26, height: 26, color: shirtColors[_color].color),
                            const SizedBox(width: 10),
                            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(name.isEmpty ? 'בחר כינוי' : name, style: rubik(15)),
                              Text('לוחם · ${shirtColors[_color].name}', style: rubik(11, color: kHudDim, w: FontWeight.w400)),
                            ]),
                            const SizedBox(width: 8),
                            const Icon(Icons.edit, size: 16, color: kHudDim),
                          ]),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  // action column (start side)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      width: math.min(360, size.width * 0.36),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _PrimaryButton(title: 'צור חדר', subtitle: 'שחק נגד חברים עם קוד', onTap: _create, busy: _busy),
                          const SizedBox(height: 10),
                          _SecondaryButton(icon: Icons.login, title: 'הצטרף עם קוד', onTap: _join),
                          const SizedBox(height: 8),
                          _SecondaryButton(icon: Icons.gps_fixed, title: 'אימון', onTap: _training),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 20,
                            child: Text(_msg, style: rubik(14, color: kHudRed)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(children: [
                    Text('v0.4 · AR COMBAT', style: teko(16, color: const Color(0x66FFFFFF), w: FontWeight.w500)),
                    const Spacer(),
                    Text('לבש את הצבע שבחרת · שחקו במקום פתוח ובטוח', style: rubik(11, color: const Color(0x66FFFFFF), w: FontWeight.w400)),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _kGold = Color(0xFFF2A900);

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Color(0xFFB9BEC6)],
            ).createShader(r),
            child: Text('LASER ARENA', style: teko(54, color: Colors.white).copyWith(letterSpacing: 3, height: 0.85)),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 22, height: 3, color: _kGold),
            const SizedBox(width: 8),
            Text('זירת לייזר', style: rubik(14, color: _kGold)),
          ]),
        ],
      ),
    );
  }
}

/// Dark backdrop, warm glow and the slowly floating rifle render.
class MenuBackground extends StatefulWidget {
  const MenuBackground();

  @override
  State<MenuBackground> createState() => _MenuBackgroundState();
}

class _MenuBackgroundState extends State<MenuBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      return Stack(fit: StackFit.expand, children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF101318), Color(0xFF0A0C10), Color(0xFF1A120A)],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.35, 0.05),
              radius: 0.75,
              colors: [Color(0x55FF7A1A), Color(0x00FF7A1A)],
            ),
          ),
        ),
        CustomPaint(painter: _StripesPainter()),
        AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            final t = Curves.easeInOut.transform(_c.value);
            return Align(
              alignment: Alignment(-0.38, 0.12 - t * 0.04),
              child: Transform.scale(scale: 1 + t * 0.025, child: child),
            );
          },
          child: Image.asset('assets/weapons/hero.png', width: w * 0.62, filterQuality: FilterQuality.high),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(radius: 1.2, colors: [Color(0x00000000), Color(0xAA000000)], stops: [0.55, 1]),
          ),
        ),
      ]);
    });
  }
}

class _StripesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x09FFFFFF)
      ..strokeWidth = 1;
    for (var x = -size.height; x < size.width; x += 14) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PrimaryButton extends StatefulWidget {
  final String title, subtitle;
  final VoidCallback onTap;
  final bool busy;
  const _PrimaryButton({required this.title, required this.subtitle, required this.onTap, this.busy = false});

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 80),
        child: ClipPath(
          clipper: _BevelClipper(14),
          child: Container(
            height: 74,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFFFFC21A), _kGold], begin: Alignment.topCenter, end: Alignment.bottomCenter),
            ),
            child: Row(children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title, style: rubik(24, color: Colors.black, w: FontWeight.w900).copyWith(shadows: [])),
                    Text(widget.subtitle, style: rubik(12, color: const Color(0xAA000000), w: FontWeight.w400).copyWith(shadows: [])),
                  ],
                ),
              ),
              widget.busy
                  ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.black))
                  : const Icon(Icons.play_arrow_rounded, size: 40, color: Colors.black),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  const _SecondaryButton({required this.icon, required this.title, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xAA0E1116),
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(
            border: BorderDirectional(start: BorderSide(color: _kGold, width: 3)),
          ),
          child: Row(children: [
            Icon(icon, color: kHudWhite, size: 20),
            const SizedBox(width: 12),
            Text(title, style: rubik(17)),
            const Spacer(),
            const Icon(Icons.chevron_left, color: kHudDim),
          ]),
        ),
      ),
    );
  }
}

class _BevelClipper extends CustomClipper<Path> {
  final double c;
  _BevelClipper(this.c);

  @override
  Path getClip(Size s) => Path()
    ..moveTo(c, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height - c)
    ..lineTo(s.width - c, s.height)
    ..lineTo(0, s.height)
    ..lineTo(0, c)
    ..close();

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
