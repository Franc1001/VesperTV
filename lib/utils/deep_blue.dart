// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Settings > Appearance > Look > Deep blue (owner, 2026-12-18: "use the
/// original non frost theme and create a deep blue toggle for it which takes
/// the black and make it deep sky blue. Add some shooting stars or golden
/// stars in there to keep our originality"). On, under this scope:
/// - the page background is a night sky: navy at the edges, a deep sky blue
///   where the light is, small golden stars baked into it once and now and
///   then a shooting star (`DeepBlueBackdrop`);
/// - the glass of Refined finish sits on navy instead of black
///   (`RefinedFinish.surface`).
/// Focus highlights, gold accents, group colours and live styles stay as
/// they are. Never with Frost or OLED black (`AppPreferences.deepBlueOn`).
/// The TV home and Home set the scope; Settings pages read the preference
/// ([effective]).
library;

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../services/app_preferences.dart';

class DeepBlue extends InheritedWidget {
  const DeepBlue({super.key, required this.on, required super.child});

  final bool on;

  /// The night sky's colours: the edges, the middle, where the light is.
  static const navy = Color(0xFF040C26);
  static const night = Color(0xFF0A2257);
  static const sky = Color(0xFF12407F);

  /// Gold stars, white-gold shooting stars.
  static const gold = Color(0xFFF2C45A);
  static const paleGold = Color(0xFFFFF1C9);

  /// Whether the scope above [context] is on (false without one).
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeepBlue>()?.on ?? false;

  /// The scope, or without one the viewer's setting (Settings pages are
  /// routes of their own, outside the TV home's scope).
  static bool effective(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<DeepBlue>();
    if (scope != null) return scope.on;
    // watch, not select: select asserts inside a LayoutBuilder (CLAUDE.md
    // §10 (14)). Null = no AppPreferences above (a widget test).
    return context.watch<AppPreferences?>()?.deepBlueOn ?? false;
  }

  @override
  bool updateShouldNotify(DeepBlue oldWidget) => on != oldWidget.on;
}
