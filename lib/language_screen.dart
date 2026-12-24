import 'package:flutter/material.dart';

import 'focus_mode.dart';
import 'hud.dart';
import 'i18n.dart';
import 'ui.dart';

/// Shown once, on the very first launch: pick a language, then the menu.
class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});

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
                width: 660,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.language, color: kMint, size: 34),
                  const SizedBox(height: 6),
                  Text(t('choose_language'), style: title(32 * Lang.k)),
                  const SizedBox(height: 16),
                  LanguageGrid(onPicked: (i) async {
                    final nav = Navigator.of(context);
                    await Lang.set(i);
                    nav.pushReplacement(MaterialPageRoute(builder: (_) => FocusMode.firstScreen()));
                  }),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The same choice as a dialog, opened from the settings.
Future<void> pickLanguage(BuildContext context) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: kPanel,
        shape: const RoundedRectangleBorder(),
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(t('choose_language'), style: title(28 * Lang.k)),
              const SizedBox(height: 14),
              LanguageGrid(onPicked: (i) async {
                final nav = Navigator.of(ctx);
                await Lang.set(i);
                nav.pop();
              }),
            ]),
          ),
        ),
      ),
    );

class LanguageGrid extends StatelessWidget {
  final void Function(int index) onPicked;
  const LanguageGrid({super.key, required this.onPicked});

  @override
  Widget build(BuildContext context) {
    return Wrap(alignment: WrapAlignment.center, textDirection: TextDirection.ltr, spacing: 10, runSpacing: 10, children: [
      for (var i = 0; i < Lang.codes.length; i++)
        Tap(
          onTap: () => onPicked(i),
          child: Container(
            width: 122,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: i == Lang.index.value ? kGo : kPanelHi,
              border: Border.all(color: i == Lang.index.value ? kMint : Colors.white24, width: 1.5),
            ),
            child: Text(Lang.names[i], style: rubik(16)),
          ),
        ),
    ]);
  }
}
