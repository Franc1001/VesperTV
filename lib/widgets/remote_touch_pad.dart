// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'vesper_remote_parts.dart';

/// The touch pad's gestures, apart from any widget (owner: "some people
/// might like that", like the Siri Remote or Google TV's remote app):
/// a swipe = one arrow press that way, a longer swipe one more press per
/// [step] travelled, a swipe held away from where it started repeats
/// (faster the further it is), a tap = OK, a long press = OK held until the
/// finger lifts. Times are milliseconds from any clock ([tick] is called
/// while a finger is down). The keys go out through [onKey] as the D-pad's
/// do (down, then up), so every TV takes them as it is.
class TouchPadGestures {
  TouchPadGestures({required this.onKey, this.onArrow});

  final void Function(RemotePadZone zone, bool down) onKey;

  /// An arrow (or OK) was sent: the pad flashes it, the phone buzzes.
  final void Function(RemotePadZone zone)? onArrow;

  /// Movement under this is still a tap.
  static const double slop = 12;

  /// Travel per arrow press.
  static const double step = 40;
  static const int longPressMs = 450;

  /// The first repeat of a held swipe, then [repeatEvery] by distance.
  static const int firstRepeatMs = 380;

  Offset? _start;
  Offset _anchor = Offset.zero;
  Offset _last = Offset.zero;
  int _downMs = 0;
  int _lastPressMs = 0;
  bool _moved = false;
  bool _holding = false;
  bool _repeating = false;
  RemotePadZone? _dir;

  bool get active => _start != null;

  /// Repeat interval for a swipe held [distance] px from its start: 260 ms
  /// at two steps out, down to 70 ms far out.
  static int repeatEvery(double distance) =>
      (260 - (distance - 2 * step) * 1.6).clamp(70, 260).round();

  void down(Offset p, int ms) {
    _start = p;
    _anchor = p;
    _last = p;
    _downMs = ms;
    _lastPressMs = ms;
    _moved = false;
    _holding = false;
    _repeating = false;
    _dir = null;
  }

  void move(Offset p, int ms) {
    final start = _start;
    if (start == null || _holding) return;
    _last = p;
    if (!_moved && (p - start).distance > slop) _moved = true;
    if (!_moved) return;
    final d = p - _anchor;
    final horizontal = d.dx.abs() >= d.dy.abs();
    final along = horizontal ? d.dx : d.dy;
    if (along.abs() < step && _dir != null) return;
    if (along.abs() < slop * 2) return;
    final zone = horizontal
        ? (along > 0 ? RemotePadZone.right : RemotePadZone.left)
        : (along > 0 ? RemotePadZone.down : RemotePadZone.up);
    _press(zone, ms);
    // The next press after one more step that way.
    _anchor = p;
  }

  /// Called every ~30 ms while a finger is down.
  void tick(int ms) {
    if (_start == null) return;
    if (!_moved && !_holding && ms - _downMs >= longPressMs) {
      _holding = true;
      onKey(RemotePadZone.ok, true);
      onArrow?.call(RemotePadZone.ok);
      return;
    }
    final dir = _dir;
    if (dir == null || _holding) return;
    final away = _along(dir);
    if (away < 2 * step) {
      _repeating = false;
      return;
    }
    final wait = _repeating ? repeatEvery(away) : firstRepeatMs;
    if (ms - _lastPressMs >= wait) {
      _repeating = true;
      _press(dir, ms);
    }
  }

  void up(int ms) {
    if (_start == null) return;
    if (_holding) {
      onKey(RemotePadZone.ok, false);
    } else if (!_moved) {
      onKey(RemotePadZone.ok, true);
      onKey(RemotePadZone.ok, false);
      onArrow?.call(RemotePadZone.ok);
    }
    _start = null;
  }

  /// The finger left another way (a second finger, the system): a held OK
  /// is let go, nothing else is sent.
  void cancel() {
    if (_holding) onKey(RemotePadZone.ok, false);
    _start = null;
  }

  double _along(RemotePadZone dir) {
    final d = _last - _start!;
    return switch (dir) {
      RemotePadZone.right => d.dx,
      RemotePadZone.left => -d.dx,
      RemotePadZone.down => d.dy,
      RemotePadZone.up => -d.dy,
      RemotePadZone.ok => 0,
    };
  }

  void _press(RemotePadZone zone, int ms) {
    _dir = zone;
    _lastPressMs = ms;
    onKey(zone, true);
    onKey(zone, false);
    onArrow?.call(zone);
  }
}

/// The touch pad: a square the size of the D-pad ([TouchPadGestures]).
class RemoteTouchPad extends StatefulWidget {
  const RemoteTouchPad({
    super.key,
    required this.size,
    required this.onDown,
    required this.onUp,
  });

  final double size;
  final void Function(RemotePadZone zone) onDown;
  final void Function(RemotePadZone zone) onUp;

  @override
  State<RemoteTouchPad> createState() => _RemoteTouchPadState();
}

class _RemoteTouchPadState extends State<RemoteTouchPad>
    with SingleTickerProviderStateMixin {
  final _clock = Stopwatch()..start();
  late final _gestures = TouchPadGestures(
    onKey: (zone, down) => down ? widget.onDown(zone) : widget.onUp(zone),
    onArrow: _flashOf,
  );
  late final _flash = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 320));
  RemotePadZone? _shown;
  int? _pointer;
  Timer? _ticker;

  int get _ms => _clock.elapsedMilliseconds;

  void _flashOf(RemotePadZone zone) {
    zone == RemotePadZone.ok
        ? HapticFeedback.lightImpact()
        : HapticFeedback.selectionClick();
    setState(() => _shown = zone);
    _flash.forward(from: 0);
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null) {
      // A second finger: let the first one go, send nothing more.
      _gestures.cancel();
      _stop();
      return;
    }
    _pointer = e.pointer;
    _gestures.down(e.localPosition, _ms);
    _ticker = Timer.periodic(
        const Duration(milliseconds: 30), (_) => _gestures.tick(_ms));
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer == _pointer) _gestures.move(e.localPosition, _ms);
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _gestures.up(_ms);
    _stop();
  }

  void _cancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _gestures.cancel();
    _stop();
  }

  void _stop() {
    _ticker?.cancel();
    _ticker = null;
    _pointer = null;
  }

  @override
  void dispose() {
    _gestures.cancel();
    _ticker?.cancel();
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final shown = _shown;
    return Semantics(
      label: tr('Touch pad'),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: RemoteGlass(
            radius: 30,
            padding: EdgeInsets.zero,
            child: Stack(alignment: Alignment.center, children: [
              Text(tr('Swipe to move, tap for OK'),
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(fontSize: 11.5, color: Colors.white38)),
              if (shown != null)
                FadeTransition(
                  opacity: ReverseAnimation(_flash),
                  child: Align(
                    alignment: switch (shown) {
                      RemotePadZone.up => const Alignment(0, -0.72),
                      RemotePadZone.down => const Alignment(0, 0.72),
                      RemotePadZone.left => const Alignment(-0.72, 0),
                      RemotePadZone.right => const Alignment(0.72, 0),
                      RemotePadZone.ok => Alignment.center,
                    },
                    child: shown == RemotePadZone.ok
                        ? Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: accent.withValues(alpha: 0.28)),
                          )
                        : RotatedBox(
                            quarterTurns: switch (shown) {
                              RemotePadZone.right => 1,
                              RemotePadZone.down => 2,
                              RemotePadZone.left => 3,
                              _ => 0,
                            },
                            child: Icon(Icons.keyboard_arrow_up_rounded,
                                size: 44, color: accent),
                          ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
