// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/widgets.dart';

/// Hometivi: Settings > Appearance > Look > Settings text size. Smaller
/// letters on the Settings pages so each setting's explanation fits and can
/// be read whole (owner, 2026-12-20). Only the Settings pages; this device.
class SettingsTextSize {
  SettingsTextSize._();

  static const choices = <(String, String, double)>[
    ('smaller', 'Smaller', 0.8),
    ('small', 'Small', 0.9),
    ('normal', 'Normal', 1.0),
    ('larger', 'Larger', 1.15),
  ];

  static const fallback = 'small';

  /// The chosen id, read at start and when the setting changes.
  static String id = fallback;

  static double get factor {
    for (final c in choices) {
      if (c.$1 == id) return c.$3;
    }
    return 0.9;
  }

  static String valid(String? v) =>
      choices.any((c) => c.$1 == v) ? v! : fallback;

  /// [child] with the chosen size: Settings pages and every menu.
  static Widget scaled(BuildContext context, Widget child) {
    final f = factor;
    if (f == 1.0) return child;
    final media = MediaQuery.of(context);
    return MediaQuery(
        data: media.copyWith(
            textScaler: TextScaler.linear(media.textScaler.scale(1) * f)),
        child: child);
  }
}
