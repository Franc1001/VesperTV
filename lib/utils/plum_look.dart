// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Hometivi's Plum theme (the owner's reference screenshots, 2026-12-19): a
/// deep plum page that glows rose at the top, light grey frosted panels,
/// and a solid orange highlight with white text.
library;

import 'package:flutter/painting.dart';

/// The Plum theme's accent: the orange highlight and the LIVE badge.
const kPlumAccent = Color(0xFFFF5A1F);

/// The rose under it (the glow's colour).
const kPlumRose = Color(0xFFB23A62);

/// The page's plum, for the theme's surfaces.
const kPlumSurface = Color(0xFF2A1820);

/// The Plum page: plum, a rose glow from the top left, a softer magenta
/// one from the top right, darker towards the bottom.
List<Decoration> plumBackdropLayers() {
  BoxDecoration blob(Alignment at, double radius, Color c, double a) =>
      BoxDecoration(
          gradient: RadialGradient(
              center: at,
              radius: radius,
              colors: [c.withValues(alpha: a), c.withValues(alpha: 0)]));
  return [
    const BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF4A2332), Color(0xFF2A1820), Color(0xFF1A1015)],
            stops: [0, 0.55, 1])),
    blob(const Alignment(-0.7, -1.05), 1.25, const Color(0xFFB23A62), 0.75),
    blob(const Alignment(0.85, -0.9), 1.0, const Color(0xFF7A2E5C), 0.55),
    blob(const Alignment(0.2, 1.2), 1.1, const Color(0xFF3A1A2A), 0.6),
  ];
}
