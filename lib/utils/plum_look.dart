// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Hometivi's glass themes (the owner's reference screenshots, 2026-12-19):
/// a deep coloured page that glows at the top, light grey frosted panels,
/// and a solid accent highlight. The page colour is the theme (Wine,
/// Violet, Midnight...); the highlight is the Accent colour, which works
/// on every theme.
library;

import 'package:flutter/material.dart';

import '../models/cyberpunk_palette.dart';

/// Wine's accent: the orange highlight and the LIVE badge.
const kPlumAccent = Color(0xFFFF5A1F);

/// The accent colours (Settings > Appearance > Look > Accent colour).
/// '' = the theme's own.
const kAccentColours = <(String, String, Color)>[
  ('orange', 'Orange', Color(0xFFFF5A1F)),
  ('red', 'Red', Color(0xFFFF3B30)),
  ('pink', 'Pink', Color(0xFFFF2D78)),
  ('purple', 'Purple', Color(0xFFB45CF0)),
  ('indigo', 'Indigo', Color(0xFF6E6CF0)),
  ('blue', 'Blue', Color(0xFF0A84FF)),
  ('mint', 'Mint', Color(0xFF2CD3C4)),
  ('green', 'Green', Color(0xFF30C85A)),
  ('yellow', 'Yellow', Color(0xFFFFCC00)),
  ('mango', 'Mango', Color(0xFFFF9F0A)),
  ('graphite', 'Graphite', Color(0xFFB8B8C0)),
];

class HomeLook {
  HomeLook._();

  /// The palette in use, with the accent applied (set by AppPreferences).
  static CyberpunkPalette? current;

  /// The highlight colour painters draw (no BuildContext there).
  static Color get accent => current?.primary ?? kPlumAccent;

  /// Text and icons on [accent]: dark on a light accent (yellow, mint).
  static Color get onAccent => accent.computeLuminance() > 0.5
      ? const Color(0xFF1A1015)
      : const Color(0xFFFFFFFF);

  static Color? colourOf(String id) {
    for (final a in kAccentColours) {
      if (a.$1 == id) return a.$3;
    }
    return null;
  }

  static final _accented = <(String, String), CyberpunkPalette>{};

  /// [base] with the accent [id] as its primary colour; [base] itself for
  /// '' or an unknown id. The same object every time (themes are cached per
  /// palette).
  static CyberpunkPalette withAccent(CyberpunkPalette base, String id) {
    final colour = colourOf(id);
    if (colour == null || colour == base.primary) return base;
    return _accented[(base.id, id)] ??= CyberpunkPalette(
      id: base.id,
      label: base.label,
      primary: colour,
      secondary: base.secondary,
      isMinimal: base.isMinimal,
      highlight: base.highlight,
      trueBlack: base.trueBlack,
      vivid: base.vivid,
      surface: base.surface,
      glass: base.glass,
    );
  }

  /// A plain page colour in the theme (a Scaffold's background): the
  /// theme's own page colour, black for the black themes.
  static Color get pageColour {
    final p = current;
    if (p == null || p.trueBlack) return Colors.black;
    return p.glass?[1] ?? p.surface ?? _pageOf(p.secondary);
  }

  /// The page of the glass theme in use, or null when the theme isn't one.
  static List<Decoration>? backdrop() {
    final p = current;
    if (p == null) return null;
    final g = p.glass ?? _derived(p);
    if (g == null) return null;
    return glassBackdropLayers(g);
  }

  /// A Cinematic-style theme (its own dark page colour, not OLED black):
  /// the page glows softly in its own colours, like the glass themes
  /// (owner, 2026-12-20: Settings was plain black).
  static List<Color>? _derived(CyberpunkPalette p) {
    // Only the black themes (OLED black, Dark / Gold) stay black. A theme
    // without a page colour of its own (Platinum...) gets one from its
    // second colour: Home, Sports Trak and Media Hub stayed black on
    // Platinum (owner's video, 2026-12-20).
    if (p.trueBlack) return null;
    final surface = p.surface ?? _pageOf(p.secondary);
    final glow = Color.lerp(p.secondary, p.primary, 0.3)!;
    return [
      Color.lerp(surface, glow, 0.22)!,
      surface,
      Color.lerp(surface, Colors.black, 0.45)!,
      glow.withValues(alpha: 0.55),
      p.secondary.withValues(alpha: 0.35),
    ];
  }
}

/// Hometivi: green switches on the glass themes (the owner's reference
/// app), null (the theme's own) on the others.
SwitchThemeData? glassSwitchTheme(CyberpunkPalette palette) {
  if (palette.glass == null) return null;
  return SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected) ? Colors.white : const Color(0xFFD8D2DA)),
    trackColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected)
            ? const Color(0xFF34C759)
            : Colors.white.withValues(alpha: 0.18)),
    trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
  );
}

/// A dark page in [colour]'s hue: quiet, readable under white text.
Color _pageOf(Color colour) {
  final hsl = HSLColor.fromColor(colour);
  return hsl
      .withSaturation((hsl.saturation * 0.4).clamp(0.0, 0.35))
      .withLightness(0.11)
      .toColor();
}

/// A glass theme's page: its colour from top to bottom, a glow from the
/// top left, a softer one from the top right, darker at the bottom.
/// [g] = top, middle, bottom, first glow, second glow.
List<Decoration> glassBackdropLayers(List<Color> g) {
  BoxDecoration blob(Alignment at, double radius, Color c, double a) =>
      BoxDecoration(
          gradient: RadialGradient(
              center: at,
              radius: radius,
              colors: [c.withValues(alpha: a), c.withValues(alpha: 0)]));
  return [
    BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [g[0], g[1], g[2]],
            stops: const [0, 0.55, 1])),
    blob(const Alignment(-0.7, -1.05), 1.25, g[3], 0.75),
    blob(const Alignment(0.85, -0.9), 1.0, g[4], 0.55),
    blob(const Alignment(0.2, 1.2), 1.1, g[2], 0.6),
  ];
}

/// Wine's page (kept for callers that want it by name).
List<Decoration> plumBackdropLayers() => glassBackdropLayers(const [
      Color(0xFF4A2332),
      Color(0xFF2A1820),
      Color(0xFF1A1015),
      Color(0xFFB23A62),
      Color(0xFF7A2E5C),
    ]);
