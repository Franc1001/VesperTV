// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';

/// How a menu panel and its rows are drawn.
///
/// [glass] is the frosted look every menu had; the others are less see-through
/// (Hometivi: the game menu was "too glassy").
enum MenuLook { glass, light, solid, grouped, gold, theme, midnight, outline, black }

/// The look of every menu and panel in the app (Hometivi), chosen in
/// Settings > Appearance > Look or from Sports Trak's game menu ("Menu
/// look"), and kept on this device.
class AppMenuLook {
  AppMenuLook._();

  static const _key = 'hometivi_menu_look';
  static final ValueNotifier<MenuLook> value = ValueNotifier(MenuLook.solid);
  static bool _loaded = false, _chosen = false;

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
        if (look.name == saved && !_chosen) value.value = look;
      }
    }).catchError((Object _) {});
  }

  /// Picks a look by its name (Settings).
  static void set(String name) {
    for (final look in MenuLook.values) {
      if (look.name == name) _choose(look);
    }
  }

  /// The next look in the list, saved at once.
  static void next() {
    const all = MenuLook.values;
    _choose(all[(value.value.index + 1) % all.length]);
  }

  static void _choose(MenuLook look) {
    _chosen = true;
    value.value = look;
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
        MenuLook.theme => tr('Theme colour'),
        MenuLook.midnight => tr('Midnight'),
        MenuLook.outline => tr('Outline'),
        MenuLook.black => tr('Pure black'),
      };
}
