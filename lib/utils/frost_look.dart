// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Settings > Appearance > Look > Frost theme (owner, 2026-12-14: users find
/// VesperTV "not very modern"; mockups C:/Users/aarse/frost-mockups). On,
/// under this scope (the TV home and Home set it):
/// - the page is a soft glow in the theme's colours, or the viewer's Home
///   wallpaper, blurred once ([FrostBackdrop]);
/// - the columns, the guide and the tab pill sit on frosted glass panels
///   ([FrostGlass]): a see-through tint over the already blurred page, an
///   edge light, never a live blur;
/// - the focused row / programme / tab is a solid white tile, the selected
///   one a lighter glass tile;
/// - the guide is flat (TiviMate-like): square blocks, a light tint, 2 px
///   apart, the focused channel's row a touch lighter.
/// Cards and posters keep their gold ring. Focus style Quiet keeps its own
/// focus look. Off = today's screens, untouched. Per viewer.
library;

import 'package:flutter/widgets.dart';
import 'plum_look.dart';

class FrostScope extends InheritedWidget {
  const FrostScope({super.key, required this.on, required super.child});

  final bool on;

  /// Whether the scope above [context] is on (false without one).
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FrostScope>()?.on ?? false;

  @override
  bool updateShouldNotify(FrostScope oldWidget) => on != oldWidget.on;
}

/// The frost look's colours.
abstract final class Frost {
  /// The focused tile.
  static Color get focusFill => HomeLook.accent;

  /// Text on the focused tile.
  static Color get onFocus => HomeLook.onAccent;

  /// Dim text on the focused tile (counts, times).
  static Color get onFocusDim => HomeLook.onAccent.withValues(alpha: 0.85);

  /// A guide block (TiviMate-like): flat, a light tint.
  static const block = Color(0x21FFFFFF);

  /// A guide block over full-screen video (the panel there is smoked).
  static const blockOnVideo = Color(0x2BFFFFFF);

  /// The focused channel's row in the guide.
  static const focusedRow = Color(0x1CFFFFFF);

  /// Lines inside a panel (guide ruler, channel column).
  static const line = Color(0x29FFFFFF);

  /// [accent] deep enough to read on the white tile (icons there).
  /// Hometivi: the focused tile is orange, so its icons are white.
  static Color ink(Color accent) => HomeLook.onAccent;
}
