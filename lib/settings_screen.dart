import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ads.dart';
import 'bgm.dart';
import 'focus_mode.dart';
import 'hud.dart';
import 'i18n.dart';
import 'insights.dart';
import 'language_screen.dart';
import 'remote_config.dart';
import 'season_screen.dart';
import 'shirt_photo.dart';
import 'weapons.dart';
import 'settings.dart';
import 'sfx.dart';
import 'ui.dart';
import 'wallet.dart';

enum SettingsPage { player, controls, sound, graphics, general }

/// All settings on one screen, by subject. Everything is kept at once; the
/// name and shirt go back to the lobby through [onProfile].
class SettingsScreen extends StatefulWidget {
  final String name;
  final int color;
  final void Function(String name, int color) onProfile;
  final SettingsPage start;
  const SettingsScreen({super.key, required this.name, required this.color, required this.onProfile, this.start = SettingsPage.player});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SettingsPage _page = widget.start;
  late final _name = TextEditingController(text: widget.name);
  final _report = TextEditingController();
  final _adChoice = Ads.privacyNeeded;
  late int _color = widget.color;
  String _sent = '';
  bool _sending = false;

  static const _icons = [Icons.person, Icons.sports_esports, Icons.volume_up, Icons.auto_awesome, Icons.tune];

  @override
  void dispose() {
    Settings.save();
    _name.dispose();
    _report.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final c = await ShirtPhoto.take(context);
    if (c == null || !mounted) return;
    final near = await ShirtPhoto.wear(c);
    if (!mounted) return;
    setState(() => _color = near);
    _profile();
  }

  void _profile() {
    final n = _name.text.trim();
    widget.onProfile(n.isEmpty ? widget.name : n, _color);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return Scaffold(
      backgroundColor: kNavyDark,
      body: ArenaBackground(
        dim: .62,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16 + pad.left, 8 + pad.top, 16 + pad.right, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(textDirection: TextDirection.ltr, children: [
              BarIcon(icon: Icons.chevron_left, onTap: () => Navigator.of(context).pop()),
              const SizedBox(width: 14),
              Text(t('settings'), style: title(28 * Lang.k)),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  width: 172,
                  child: Column(children: [
                    for (final p in SettingsPage.values)
                      Expanded(
                        child: Tap(
                          onTap: () {
                            FocusScope.of(context).unfocus();
                            setState(() => _page = p);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: p == _page ? const Color(0xF02E3946) : const Color(0xB0151A21),
                              border: BorderDirectional(start: BorderSide(color: p == _page ? kMint : Colors.transparent, width: 3)),
                            ),
                            child: Row(children: [
                              Icon(_icons[p.index], size: 20, color: p == _page ? kMint : Colors.white54),
                              const SizedBox(width: 10),
                              Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(t('set_${p.name}'), style: rubik(15, color: p == _page ? Colors.white : Colors.white70)))),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(color: const Color(0xD9151A21), border: Border.all(color: const Color(0x22FFFFFF))),
                    child: Material(type: MaterialType.transparency, child: SingleChildScrollView(
                      key: ValueKey(_page),
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: switch (_page) {
                        SettingsPage.player => _player(),
                        SettingsPage.controls => _controls(),
                        SettingsPage.sound => _sound(),
                        SettingsPage.graphics => _graphics(),
                        SettingsPage.general => _general(),
                      }),
                    )),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _head(String key) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t(key), style: rubik(13, color: Colors.white60)));

  Widget _switch(String key, bool v, ValueChanged<bool> put, {String? note}) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(t(key), style: rubik(15)),
        subtitle: note == null ? null : Text(t(note), style: rubik(11, color: Colors.white60, w: FontWeight.w400)),
        value: v,
        onChanged: (v) {
          Tap.click();
          setState(() => put(v));
          Settings.save();
        },
      );

  Widget _slider(String key, double v, double lo, double hi, ValueChanged<double>? put, {VoidCallback? end}) => Row(children: [
        Expanded(flex: 5, child: Text(t(key), style: rubik(15, color: put == null ? Colors.white38 : Colors.white))),
        Expanded(
          flex: 7,
          child: Slider(
            value: v.clamp(lo, hi),
            min: lo,
            max: hi,
            onChanged: put == null ? null : (v) => setState(() => put(v)),
            onChangeEnd: (_) {
              Settings.save();
              end?.call();
            },
          ),
        ),
        SizedBox(width: 46, child: Text('${(v * 100).round()}%', textDirection: TextDirection.ltr, textAlign: TextAlign.end, style: rubik(12, color: kMint))),
      ]);

  List<Widget> _player() => [
        _head('player_name'),
        TextField(
          controller: _name,
          maxLength: 14,
          style: rubik(18),
          onChanged: (_) => _profile(),
          decoration: InputDecoration(isDense: true, counterText: '', filled: true, fillColor: const Color(0x33000000), border: InputBorder.none, hintText: t('name_hint')),
        ),
        const SizedBox(height: 14),
        _head('shirt_q'),
        Wrap(spacing: 10, runSpacing: 8, children: [
          for (var i = 0; i < shirtColors.length; i++)
            Tap(
              onTap: () {
                setState(() => _color = i);
                Settings.shirt = null;
                Settings.save();
                _profile();
              },
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: shirtColors[i].color, shape: BoxShape.circle, border: Border.all(color: i == _color ? kMint : Colors.white24, width: i == _color ? 3 : 1)),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          SizedBox(width: 210, child: SlantButton(label: t('shirt_scan'), color: kBlue, height: 40, fontSize: 17, onTap: _scan)),
          const SizedBox(width: 12),
          if (Settings.shirt != null) ...[
            for (final c in [Settings.shirt, Settings.legs, Settings.shoes])
              if (c != null) Container(width: 30, height: 30, margin: const EdgeInsetsDirectional.only(end: 8), decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: kMint, width: 3))),
            Expanded(child: Text(t('shirt_mine'), style: rubik(12, color: kMint, w: FontWeight.w400))),
          ],
        ]),
        const SizedBox(height: 14),
        _head('laser_color'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (var i = 0; i < Settings.laserColors.length; i++)
            if (i < Settings.seasonLaser || Wallet.owns('laser$i'))
              Tap(
                onTap: Wallet.owns('laser$i')
                    ? () {
                        setState(() => Settings.laser = i);
                        Settings.save();
                      }
                    : null,
                child: Opacity(
                  opacity: Wallet.owns('laser$i') ? 1 : .35,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: const Color(0x33000000), border: Border.all(color: Settings.laser == i ? Settings.laserColors[i] : Colors.white12, width: 2)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 18, height: 4, color: Settings.laserColors[i]),
                      const SizedBox(width: 6),
                      Text(Settings.laserNames[i], style: rubik(12)),
                      if (!Wallet.owns('laser$i')) const Padding(padding: EdgeInsetsDirectional.only(start: 4), child: Icon(Icons.lock, size: 12, color: Colors.white54)),
                    ]),
                  ),
                ),
              ),
        ]),
        if (StylePicker.any) ...[
          const SizedBox(height: 14),
          _head('my_style'),
          StylePicker(onChange: () {
            setState(() {});
            Settings.save();
          }),
        ],
      ];

  List<Widget> _controls() => [
        const Center(child: SizedBox(width: 300, height: 118, child: ControlsPreview())),
        const SizedBox(height: 6),
        _switch('lefty', Settings.lefty, (v) => Settings.lefty = v, note: 'lefty_d'),
        _slider('btn_size', Settings.buttonSize, .8, 1.3, (v) => Settings.buttonSize = v),
        _slider('btn_alpha', Settings.buttonAlpha, .3, 1, (v) => Settings.buttonAlpha = v),
        _switch('vibration', Settings.vibration, (v) => Settings.vibration = v),
        _slider('buzz', Settings.buzz, .2, 1, Settings.vibration ? (v) => Settings.buzz = v : null, end: () => Buzz.gun('rifle')),
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: 210,
            child: SlantButton(label: t('defaults'), color: kPanelHi, height: 36, fontSize: 17, onTap: () {
              setState(Settings.resetControls);
              Settings.save();
            }),
          ),
        ),
      ];

  List<Widget> _sound() => [
        _slider('volume', Settings.volume, 0, 1, (v) {
          Settings.volume = v;
          Bgm.instance.refresh();
        }),
        _slider('effects', Settings.sfxLevel, 0, 1, (v) => Settings.sfxLevel = v, end: () => Sfx.instance.play('rifle', volume: .8)),
        for (final (key, on, level, put, putLevel) in [
          ('music', Settings.music, Settings.musicLevel, (bool v) => Settings.music = v, (double v) => Settings.musicLevel = v),
          ('ambience', Settings.ambience, Settings.ambienceLevel, (bool v) => Settings.ambience = v, (double v) => Settings.ambienceLevel = v),
        ])
          SoundRow(
            label: t(key),
            on: on,
            level: level,
            onSwitch: (v) {
              setState(() => put(v));
              Bgm.instance.refresh();
            },
            onLevel: (v) {
              setState(() => putLevel(v));
              Bgm.instance.refresh();
            },
          ),
      ];

  List<Widget> _graphics() => [
        _switch('saver', Settings.saver, (v) {
          Settings.saver = v;
          FocusMode.frameRate(v);
        }, note: 'saver_d'),
        _switch('speed', Settings.speed, (v) => Settings.speed = v, note: 'speed_d'),
        _switch('why', Settings.why, (v) => Settings.why = v, note: 'why_d'),
        _switch('focus_mode', FocusMode.active, (v) => FocusMode.set(v).then((_) => mounted ? setState(() {}) : null), note: 'focus_short'),
      ];

  List<Widget> _general() => [
        Tap(
          onTap: () => pickLanguage(context).then((_) => mounted ? setState(() {}) : null),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: const Color(0x33000000), border: Border.all(color: Colors.white24)),
            child: Row(children: [
              const Icon(Icons.language, color: kMint, size: 20),
              const SizedBox(width: 8),
              Text(t('language'), style: rubik(15)),
              const Spacer(),
              Text(Lang.names[Lang.index.value], style: rubik(15, color: kMint)),
              const Icon(Icons.arrow_drop_down, color: Colors.white70),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        _head('privacy'),
        Text(t('privacy_d'), style: rubik(12.5, color: Colors.white70, w: FontWeight.w400).copyWith(height: 1.4)),
        const SizedBox(height: 10),
        if (Ads.google) Text(t('av_privacy_d'), style: rubik(12.5, color: Colors.white70, w: FontWeight.w400).copyWith(height: 1.4)),
        FutureBuilder(
          future: _adChoice,
          builder: (_, s) => s.data != true
              ? const SizedBox.shrink()
              : Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: Ads.privacy, child: Text(t('av_choices')))),
        ),
        _switch('share', Settings.share, (v) {
          Settings.share = v;
          Insights.apply();
        }, note: 'share_d'),
        Wrap(spacing: 8, children: [
          TextButton(onPressed: () => launchUrl(Uri.parse('https://natankrief55-alt.github.io/laser-arena/privacy.html'), mode: LaunchMode.externalApplication).catchError((_) => false), child: Text(t('policy'))),
          TextButton(onPressed: _erase, child: Text(t('erase'), style: const TextStyle(color: Color(0xFFFF7A6B)))),
        ]),
        const SizedBox(height: 16),
        _head('report'),
        TextField(
          controller: _report,
          maxLength: 400,
          minLines: 2,
          maxLines: 3,
          style: rubik(14, w: FontWeight.w400),
          onChanged: (_) => setState(() => _sent = ''),
          decoration: InputDecoration(isDense: true, counterText: '', filled: true, fillColor: const Color(0x33000000), border: InputBorder.none, hintText: t('report_hint')),
        ),
        const SizedBox(height: 8),
        Row(children: [
          SizedBox(width: 170, child: SlantButton(label: t('send'), color: kGo, height: 38, fontSize: 18, onTap: _sending || _report.text.trim().isEmpty ? null : _send)),
          const SizedBox(width: 12),
          Expanded(child: Text(_sent, style: rubik(13, color: kMint))),
        ]),
      ];

  /// Everything about this player goes, from the server and from the phone.
  Future<void> _erase() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPanel,
        shape: const RoundedRectangleBorder(),
        title: Text(t('erase'), style: rubik(20)),
        content: SizedBox(width: 420, child: Text(t('erase_d'), style: rubik(14, w: FontWeight.w400))),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t('cancel'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E), foregroundColor: Colors.white), onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('erase_yes'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final ok = await RC.erase();
    if (!mounted) return;
    if (!ok) return setState(() => _sent = t('conn_err'));
    SystemNavigator.pop();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    setState(() => _sending = true);
    final ok = await RC.report(_report.text.trim());
    if (!mounted) return;
    setState(() {
      _sending = false;
      _sent = t(ok ? 'report_ok' : 'conn_err');
      if (ok) _report.clear();
    });
  }
}

/// The match screen in small, to see the buttons change.
class ControlsPreview extends StatelessWidget {
  const ControlsPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Settings.buttonSize, a = Settings.buttonAlpha;
    Widget dot(double x, double y, double size, {required bool right, String? text, IconData? icon}) {
      final onRight = right != Settings.lefty;
      return Positioned(
        left: onRight ? null : x * k,
        right: onRight ? x * k : null,
        bottom: 9 + y * k,
        child: Opacity(
          opacity: a,
          child: Container(
            width: size * k,
            height: size * k,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x66000000), border: Border.all(color: Colors.white, width: 1.4)),
            child: FittedBox(child: text != null ? Text(text, style: teko(12 * Lang.k)) : Icon(icon, color: Colors.white, size: 14)),
          ),
        ),
      );
    }

    return ClipRect(
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: Colors.white24), image: const DecorationImage(image: AssetImage('assets/menu/solo.webp'), fit: BoxFit.cover)),
        child: Stack(children: [
          dot(14, 0, 34, right: true, text: t('fire')),
          dot(21, 42, 20, right: true, icon: Icons.refresh),
          dot(14, 0, 29, right: false, text: t('aim')),
          dot(16, 36, 26, right: false, icon: Icons.brightness_high),
          dot(50, 38, 22, right: false, icon: Icons.backpack_outlined),
        ]),
      ),
    );
  }
}
