// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Hometivi: the app's letters, picked in Settings > Appearance > Look >
/// Font (this device). Every font is bundled in assets/fonts (SIL Open Font
/// License, licences beside them).
class AppFont {
  AppFont._();

  /// The pubspec family names and how Settings names them.
  static const choices = <(String, String)>[
    ('Inter', 'Inter'),
    ('Roboto', 'Roboto'),
    ('Poppins', 'Poppins'),
    ('Montserrat', 'Montserrat'),
    ('DMSans', 'DM Sans'),
    ('FiraSans', 'Fira Sans'),
    ('OpenSans', 'Open Sans'),
    ('SourceSans3', 'Source Sans'),
    ('Lato', 'Lato'),
    ('Nunito', 'Nunito'),
    ('Raleway', 'Raleway'),
    ('WorkSans', 'Work Sans'),
    ('Rubik', 'Rubik'),
    ('Manrope', 'Manrope'),
    ('Outfit', 'Outfit'),
    ('Urbanist', 'Urbanist'),
    ('PlusJakartaSans', 'Plus Jakarta Sans'),
    ('Sora', 'Sora'),
    ('Lexend', 'Lexend'),
    ('Quicksand', 'Quicksand'),
    ('JosefinSans', 'Josefin Sans'),
    ('Barlow', 'Barlow'),
    ('Kanit', 'Kanit'),
    ('Mulish', 'Mulish'),
    ('Karla', 'Karla'),
    ('Ubuntu', 'Ubuntu'),
    ('SpaceGrotesk', 'Space Grotesk'),
    ('Figtree', 'Figtree'),
  ];

  static const fallback = 'Montserrat';

  /// The family in use; set from the saved choice before the first frame.
  static String family = fallback;

  /// A saved name, or Inter when it isn't one of [choices].
  static String valid(String? name) {
    for (final c in choices) {
      if (c.$1 == name) return name!;
    }
    return fallback;
  }
}
