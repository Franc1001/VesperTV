// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

// KeyMessage / keyEventManager.keyMessageHandler are deprecated, but they are
// still the only way into the focus tree's own dispatch (early handlers, the
// focused node and its parents, late handlers): HeldOkRepeat uses the same.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../widgets/hold_to_activate.dart' show isActivateKey;
import 'remote_protocol.dart';

/// Vesper Remote's keys on a TV with no native way to press them (Apple TV):
/// the phone's Android key codes ([RemoteKeys]) become Flutter key events,
/// handed to [HardwareKeyboard] and then the focus tree, as the Siri
/// Remote's own presses are (the path [HeldOkRepeat] takes for OK's
/// repeats). Android TV boxes press real keys instead (RemoteAssistBridge.kt).
///
/// - A held key repeats as a remote's does: the first repeat after
///   [initialDelay], then one every [interval], until its key-up. OK / Enter
///   are left to [HeldOkRepeat] (already on for Apple TV), which repeats
///   every activate key that goes down.
/// - Back is Menu's way in: a `popRoute` on Flutter's navigation channel,
///   as the tvOS engine sends for Menu (PopScope, the TV home's Back chain
///   and AppleTvMenu's notes all see it as theirs).
/// - A key the Siri Remote already holds isn't pressed again, and a key-up
///   only goes out for a key this pressed.
class RemoteKeyInjector {
  RemoteKeyInjector({
    HardwareKeyboard? keyboard,
    bool Function(KeyMessage message)? dispatch,
    Future<void> Function()? back,
    this.initialDelay = const Duration(milliseconds: 400),
    this.interval = const Duration(milliseconds: 50),
  })  : _keyboard = keyboard ?? HardwareKeyboard.instance,
        _dispatch = dispatch ?? _toFocusTree,
        _back = back ?? _popRoute;

  final Duration initialDelay;
  final Duration interval;
  final HardwareKeyboard _keyboard;
  final bool Function(KeyMessage message) _dispatch;
  final Future<void> Function() _back;

  /// Keys this pressed and hasn't released, with their repeat timers.
  final Map<PhysicalKeyboardKey, _Held> _held = {};

  /// The Flutter key for an Android key code; null = not a key here.
  static ({LogicalKeyboardKey logical, PhysicalKeyboardKey physical})? keyOf(
      int code) {
    if (code >= 7 && code <= 16) {
      final n = code - 7;
      return (
        logical: LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + n),
        physical: n == 0
            ? PhysicalKeyboardKey.digit0
            : PhysicalKeyboardKey(
                PhysicalKeyboardKey.digit1.usbHidUsage + n - 1),
      );
    }
    return switch (code) {
      RemoteKeys.up => (
          logical: LogicalKeyboardKey.arrowUp,
          physical: PhysicalKeyboardKey.arrowUp
        ),
      RemoteKeys.down => (
          logical: LogicalKeyboardKey.arrowDown,
          physical: PhysicalKeyboardKey.arrowDown
        ),
      RemoteKeys.left => (
          logical: LogicalKeyboardKey.arrowLeft,
          physical: PhysicalKeyboardKey.arrowLeft
        ),
      RemoteKeys.right => (
          logical: LogicalKeyboardKey.arrowRight,
          physical: PhysicalKeyboardKey.arrowRight
        ),
      RemoteKeys.ok => (
          logical: LogicalKeyboardKey.select,
          physical: PhysicalKeyboardKey.select
        ),
      RemoteKeys.enter => (
          logical: LogicalKeyboardKey.enter,
          physical: PhysicalKeyboardKey.enter
        ),
      RemoteKeys.del => (
          logical: LogicalKeyboardKey.backspace,
          physical: PhysicalKeyboardKey.backspace
        ),
      RemoteKeys.playPause => (
          logical: LogicalKeyboardKey.mediaPlayPause,
          physical: PhysicalKeyboardKey.mediaPlayPause
        ),
      126 => (
          logical: LogicalKeyboardKey.mediaPlay,
          physical: PhysicalKeyboardKey.mediaPlay
        ),
      127 => (
          logical: LogicalKeyboardKey.mediaPause,
          physical: PhysicalKeyboardKey.mediaPause
        ),
      RemoteKeys.rewind => (
          logical: LogicalKeyboardKey.mediaRewind,
          physical: PhysicalKeyboardKey.mediaRewind
        ),
      RemoteKeys.fastForward => (
          logical: LogicalKeyboardKey.mediaFastForward,
          physical: PhysicalKeyboardKey.mediaFastForward
        ),
      RemoteKeys.channelUp => (
          logical: LogicalKeyboardKey.channelUp,
          physical: PhysicalKeyboardKey.channelUp
        ),
      RemoteKeys.channelDown => (
          logical: LogicalKeyboardKey.channelDown,
          physical: PhysicalKeyboardKey.channelDown
        ),
      RemoteKeys.info => (
          logical: LogicalKeyboardKey.info,
          physical: PhysicalKeyboardKey.info
        ),
      RemoteKeys.guide => (
          logical: LogicalKeyboardKey.guide,
          physical: PhysicalKeyboardKey.programGuide
        ),
      RemoteKeys.menu => (
          logical: LogicalKeyboardKey.contextMenu,
          physical: PhysicalKeyboardKey.contextMenu
        ),
      _ => null,
    };
  }

  void down(int code) {
    if (code == RemoteKeys.back) {
      unawaited(_back());
      return;
    }
    final key = keyOf(code);
    if (key == null) return;
    // Already down (a resent down, or the Siri Remote holds it).
    if (_held.containsKey(key.physical) ||
        _keyboard.physicalKeysPressed.contains(key.physical)) {
      return;
    }
    final down = KeyDownEvent(
        physicalKey: key.physical, logicalKey: key.logical, timeStamp: _now());
    final held = _Held(down);
    _held[key.physical] = held;
    _send(down);
    // OK / Enter: HeldOkRepeat repeats every activate key that goes down.
    if (!isActivateKey(key.logical)) {
      held.timer = Timer(initialDelay, () => _repeat(held));
    }
  }

  void up(int code) {
    if (code == RemoteKeys.back) return;
    final key = keyOf(code);
    if (key == null) return;
    final held = _held.remove(key.physical);
    if (held == null) return;
    held.timer?.cancel();
    _release(held);
  }

  void press(int code) {
    down(code);
    up(code);
  }

  /// Every key this holds goes up (the phone left, a held key timed out).
  void releaseAll() {
    final all = _held.values.toList();
    _held.clear();
    for (final held in all) {
      held.timer?.cancel();
      _release(held);
    }
  }

  @visibleForTesting
  int get holding => _held.length;

  void _repeat(_Held held) {
    if (!identical(_held[held.down.physicalKey], held)) return;
    // Its state went away (the app went to the background, a dialog took
    // the keyboard...): nothing more, the key counts as up.
    if (_keyboard.lookUpLayout(held.down.physicalKey) != held.down.logicalKey) {
      _held.remove(held.down.physicalKey);
      return;
    }
    _send(KeyRepeatEvent(
        physicalKey: held.down.physicalKey,
        logicalKey: held.down.logicalKey,
        timeStamp: _now()));
    held.timer = Timer(interval, () => _repeat(held));
  }

  void _release(_Held held) {
    // Only a key still down in HardwareKeyboard (a key-up for a key it
    // doesn't hold is an error there).
    if (_keyboard.lookUpLayout(held.down.physicalKey) != held.down.logicalKey) {
      return;
    }
    _send(KeyUpEvent(
        physicalKey: held.down.physicalKey,
        logicalKey: held.down.logicalKey,
        timeStamp: _now()));
  }

  void _send(KeyEvent event) {
    _keyboard.handleKeyEvent(event);
    _dispatch(KeyMessage(<KeyEvent>[event], null));
  }

  static Duration _now() =>
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch);

  static bool _toFocusTree(KeyMessage message) =>
      ServicesBinding.instance.keyEventManager.keyMessageHandler
          ?.call(message) ??
      false;

  /// Back as Menu sends it: `popRoute` on the navigation channel.
  static Future<void> _popRoute() async {
    final data = SystemChannels.navigation.codec
        .encodeMethodCall(const MethodCall('popRoute'));
    ui.channelBuffers.push(SystemChannels.navigation.name, data, (_) {});
  }
}

class _Held {
  _Held(this.down);
  final KeyDownEvent down;
  Timer? timer;
}
