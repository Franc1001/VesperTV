// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';

/// Vesper Remote on the web (owner, 2026-12-15: "no app needed"): the page
/// the TV serves on its Play on TV port ([PlayOnTvReceiver.webFile]) to the
/// phone that scanned its QR code. One file, assets/remote/remote.html (its
/// script is tested with node: test/web_remote.test.mjs), in the TV's
/// language: [strings] go in translated, the page shows English for the
/// rest.
class WebRemotePage {
  WebRemotePage._();

  /// Every English text the page shows (its `t('…')`, and the tab labels
  /// the TV sends). test/vesper_remote_web_test.dart checks the page uses
  /// no other and that each has its translations.
  static const strings = [
    'Add this page to your Home screen to keep the remote one tap away.',
    'Back',
    "Can't reach the TV. Is VesperTV open on it? If its address changed, scan its QR code again.",
    'Catch-up',
    'Connecting to {tv}…',
    'Downloads',
    'Fast forward',
    'Guide',
    'Home',
    'Info',
    'Media Hub',
    'Multiview',
    'Mute',
    'Nothing is playing on the TV',
    'On Demand',
    'Options',
    'Pick a profile on {tv} first',
    'Play / Pause',
    'Press to TV',
    'Recall',
    'Recordings',
    'Reconnecting...',
    'Rewind',
    'Round trip',
    'Scan the QR code on your TV: Settings > Backup & devices > Vesper Remote.',
    'Search',
    'Sections',
    'Send',
    'Settings',
    'Sound on',
    'This TV no longer knows this phone. Scan the QR code on the TV again.',
    'This is another TV. Scan the QR code on the TV you want to use.',
    'Turn on Play on TV on {tv}',
    'Type for the TV',
    '{tv} is asking about another phone. Try again.',
  ];

  static String? _html;
  static Uint8List? _icon;

  /// [path]'s file, or null ([PlayOnTvReceiver.webFile]).
  static Future<({List<int> bytes, ContentType type})?> file(
      String path) async {
    switch (path) {
      case '/remote' || '/remote/':
        _html ??= await rootBundle.loadString('assets/remote/remote.html');
        return (bytes: utf8.encode(pageIn(_html!, tr)), type: ContentType.html);
      case '/remote/manifest.json':
        return (
          bytes: utf8.encode(manifest),
          type: ContentType('application', 'manifest+json', charset: 'utf-8')
        );
      case '/remote/icon.png':
        _icon ??= (await rootBundle.load('assets/remote/icon.png'))
            .buffer
            .asUint8List();
        return (bytes: _icon!, type: ContentType('image', 'png'));
    }
    return null;
  }

  /// [html] with [translate]'s words for [strings] in its STRINGS (only the
  /// ones that differ from English). `<` is written as `\u003c` so no text
  /// can close the script.
  @visibleForTesting
  static String pageIn(String html, String Function(String) translate) {
    final words = <String, String>{
      for (final en in strings)
        if (translate(en) case final local when local != en) en: local,
    };
    final json = jsonEncode(words).replaceAll('<', r'\u003c');
    return html.replaceFirst('/*VTV_STRINGS*/{}', json);
  }

  /// Add to Home Screen: no start_url, so the phone keeps the address it
  /// opened, the key after the '#' included (an iPhone's Home screen copy
  /// has its own storage: the address is how it knows the key).
  static const manifest = '{"name":"Vesper Remote","short_name":"Remote",'
      '"display":"standalone","background_color":"#0b0d10",'
      '"theme_color":"#0b0d10","icons":[{"src":"/remote/icon.png",'
      '"sizes":"192x192","type":"image/png"}]}';
}
