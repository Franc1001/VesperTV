// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../utils/desktop_platform.dart';
import '../../widgets/vesper_keyboard.dart';

/// Tests: stand-ins for [isAppleTv] / [isIosTarget] in the walkthrough.
@visibleForTesting
bool? debugWalkthroughAppleTv;
@visibleForTesting
bool? debugWalkthroughIos;

/// Apple TV (Siri Remote, App Review's Menu rule, no safe area from
/// TvCanvas) for the walkthrough's pages.
bool get walkthroughAppleTv => debugWalkthroughAppleTv ?? isAppleTv;

/// iPhone / iPad.
bool get walkthroughIos => debugWalkthroughIos ?? isIosTarget;

/// The canvas pixels kept clear at the top and bottom on Apple TV: TvCanvas
/// reports no padding there, the TV's own edge can cut them.
double get walkthroughSafeMargin => walkthroughAppleTv ? 30 : 0;

/// A sentence for coach lines over a page that can show a "from your phone"
/// code (a server on the Wi-Fi): iPhone and Apple TV ask for Local Network
/// permission the first time. Empty elsewhere.
String walkthroughLanHint() => walkthroughAppleTv || walkthroughIos
    ? tr('If asked, allow Hometivi to find devices on your network.')
    : '';

/// [line] and the [walkthroughLanHint] after it, when there is one.
String withWalkthroughLanHint(String line) {
  final hint = walkthroughLanHint();
  return hint.isEmpty ? line : '$line $hint';
}

/// The walkthrough's coach line over a real screen
/// ([WalkthroughHost.openScreen]): a short line at the top, in the
/// Navigator's own overlay so it sits above that screen. It never takes
/// focus or a tap (the remote stays on the screen). It hides while another
/// page, a dialog or a menu covers that screen ([observer], in the app's
/// navigatorObservers, says when anything opens or closes); VesperTV's own
/// keyboard over its field doesn't hide it ([VesperKeyboard.guards]).
class WalkthroughCoach {
  WalkthroughCoach._(this._entry, this._route, this._visible);

  final OverlayEntry _entry;
  final Route<dynamic> _route;
  final ValueNotifier<bool> _visible;
  bool _closed = false;

  /// Goes in the app's navigatorObservers (main.dart).
  static final NavigatorObserver observer = _CoachObserver();

  /// The line on screen now (tests).
  static String? get showing => _showing;
  static String? _showing;

  static WalkthroughCoach? _current;

  /// Puts [line] over [route], which the caller has just pushed on
  /// [navigator].
  static WalkthroughCoach show(
      NavigatorState navigator, Route<dynamic> route, String line) {
    final visible = ValueNotifier(true);
    final entry =
        OverlayEntry(builder: (_) => _CoachLine(line: line, visible: visible));
    navigator.overlay?.insert(entry);
    _showing = line;
    return _current = WalkthroughCoach._(entry, route, visible);
  }

  /// Something opened or closed: shown while its screen is on top (or only
  /// VesperTV's keyboard is over it).
  void _check() {
    if (_closed) return;
    _visible.value = _route.isCurrent || VesperKeyboard.guards(null);
  }

  /// The screen is gone: the line goes too.
  void close() {
    if (_closed) return;
    _closed = true;
    if (_entry.mounted) _entry.remove();
    _entry.dispose();
    _visible.dispose();
    if (identical(_current, this)) {
      _current = null;
      _showing = null;
    }
  }
}

class _CoachObserver extends NavigatorObserver {
  void _changed() {
    final coach = WalkthroughCoach._current;
    if (coach == null) return;
    // After the navigator settled the routes (isCurrent).
    scheduleMicrotask(coach._check);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _changed();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _changed();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _changed();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _changed();
}

class _CoachLine extends StatelessWidget {
  const _CoachLine({required this.line, required this.visible});
  final String line;
  final ValueNotifier<bool> visible;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (context, on, _) => Offstage(
        offstage: !on,
        child: IgnorePointer(
          child: ExcludeFocus(
            child: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding:
                      EdgeInsets.fromLTRB(12, 6 + walkthroughSafeMargin, 12, 0),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Material(
                      key: const ValueKey('walkthrough-coach'),
                      color: const Color(0xE6101010),
                      shape: StadiumBorder(
                          side: BorderSide(
                              color: scheme.primary.withValues(alpha: 0.7))),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 7, 18, 7),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tips_and_updates_outlined,
                                size: 18, color: scheme.primary),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(line,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          height: 1.25)),
                                  Text(tr('Back: return to the setup walkthrough'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 11.5)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
