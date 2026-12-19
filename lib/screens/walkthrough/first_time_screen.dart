// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../services/app_preferences.dart';
import '../../utils/tv_theme.dart';
import '../../widgets/mode_button.dart';
import 'walkthrough_coach.dart';
import '../../utils/app_font.dart';

/// The very first question of a fresh install (no playlist yet), before
/// [WelcomeAddPlaylistScreen]: Yes = the setup walkthrough, No = the usual
/// welcome screen (owner, 2026-12-11). Like that screen it runs before the
/// app's own MaterialApp exists, so it carries its own.
class FirstTimeQuestionScreen extends StatelessWidget {
  const FirstTimeQuestionScreen({super.key, required this.onAnswer});

  /// true = walk me through it.
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final palette = context.watch<AppPreferences>().palette;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: buildPaletteColorScheme(palette, Brightness.dark),
        useMaterial3: true,
        fontFamily: AppFont.family,
      ),
      // Apple TV: Menu here is App Review's "top level": no dialog, it
      // answers No (the usual welcome screen). Elsewhere Back is as before.
      home: PopScope(
        canPop: !walkthroughAppleTv,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) onAnswer(false);
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: LayoutBuilder(builder: (context, constraints) {
              final stacked = constraints.maxWidth < 560 ||
                  MediaQuery.textScalerOf(context).scale(16) > 20;
              final yes = ModeButton(
                key: const ValueKey('first-time-yes'),
                label: tr('Yes, walk me through it'),
                selected: false,
                autofocus: true,
                onTap: () => onAnswer(true),
              );
              final no = ModeButton(
                key: const ValueKey('first-time-no'),
                label: tr('No, I know my way'),
                selected: false,
                onTap: () => onAnswer(false),
              );
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(stacked ? 20 : 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.asset('assets/icon/icon_flat.png',
                                width: 96,
                                height: 96,
                                excludeFromSemantics: true),
                          ),
                          const SizedBox(height: 20),
                          Text(tr('Hey beautiful Human,'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 16)),
                          Semantics(
                            header: true,
                            child: Text(tr('First time on Hometivi?'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Text(
                                tr('A short walkthrough helps you add your playlist, tidy it up and set up the app the way you like. Every part can be skipped.'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70)),
                          ),
                          const SizedBox(height: 28),
                          if (stacked)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [yes, const SizedBox(height: 12), no],
                            )
                          else
                            SizedBox(
                              width: 520,
                              child: IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: yes),
                                    const SizedBox(width: 16),
                                    Expanded(child: no),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
