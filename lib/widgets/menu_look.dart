// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';

/// How a menu panel and its rows are drawn.
///
/// [glass] is the frosted look every menu had; the others are less see-through
/// (Hometivi: the game menu was "too glassy").
enum MenuLook { glass, light, solid, grouped, gold }

/// The look of Sports Trak's game menu, chosen from the menu itself
/// (its "Menu look" row) and kept on this device.
class GameMenuLook {
  GameMenuLook._();

  static const _key = 'hometivi_game_menu_look';
  static final ValueNotifier<MenuLook> value = ValueNotifier(MenuLook.light);
  static bool _loaded = false;

  /// The "Menu look" row's focus: a new look rebuilds the panel, and the
  /// remote goes back to that row.
  static final FocusNode rowFocus = FocusNode(debugLabel: 'menu look');

  /// Reads the saved choice once; the menu redraws when it arrives.
  static void load() {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getString(_key);
      for (final look in MenuLook.values) {
        if (look.name == saved) value.value = look;
      }
    }).catchError((Object _) {});
  }

  /// The next look in the list, saved at once.
  static void next() {
    const all = MenuLook.values;
    value.value = all[(value.value.index + 1) % all.length];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (rowFocus.context?.mounted ?? false) rowFocus.requestFocus();
    });
    final chosen = value.value.name;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_key, chosen))
        .catchError((Object _) => false);
  }

  static String label(MenuLook look) => switch (look) {
        MenuLook.glass => tr('Glass'),
        MenuLook.light => tr('Light glass'),
        MenuLook.solid => tr('Solid'),
        MenuLook.grouped => tr('Grouped list'),
        MenuLook.gold => tr('Dark with accent'),
      };
}
