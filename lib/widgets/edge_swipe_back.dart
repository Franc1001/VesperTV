// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// iPhone's back gesture, over the whole app (owner, 2026-12-20: "fix the
/// back option ... like the iphone does"): a drag that starts at the left
/// edge pulls a round arrow out with the finger; far or fast enough =
/// [onBack]. Pages whose own back is custom (PopScope) get it too, which
/// iOS's own swipe skips.
class EdgeSwipeBack extends StatefulWidget {
  const EdgeSwipeBack(
      {super.key,
      required this.onBack,
      required this.child,
      this.enabled = true,
      this.slide = true});

  /// The root screen's own back step when nothing is left to pop (the TV
  /// tab: channels -> categories). True = it went back.
  static bool Function()? rootBack;

  /// Moves [child] a little with the finger (off for the whole app).
  final bool slide;

  final VoidCallback onBack;

  /// Off: the edge takes no drags (the tree stays the same).
  final bool enabled;
  final Widget child;

  @override
  State<EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<EdgeSwipeBack>
    with SingleTickerProviderStateMixin {
  static const _edge = 24.0;
  static const _trigger = 90.0;

  double _dx = 0;
  double _y = 0;
  bool _dragging = false;
  late final AnimationController _back = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 180))
    ..addListener(() {
      if (!_dragging) setState(() => _dx = _from * (1 - _back.value));
    });
  double _from = 0;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _end(double velocity) {
    _dragging = false;
    final go = _dx > _trigger || velocity > 700;
    if (go) {
      setState(() => _dx = 0);
      widget.onBack();
      return;
    }
    _from = _dx;
    _back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final pulled = math.min(_dx, 140.0);
    final ready = _dx > _trigger;
    final accent = Theme.of(context).colorScheme.primary;
    return Stack(
      children: [
        Transform.translate(
          offset: Offset(widget.slide ? pulled * 0.25 : 0, 0),
          child: widget.child,
        ),
        if (pulled > 4)
          Positioned(
            left: pulled * 0.45 - 22,
            top: _y - 22,
            child: IgnorePointer(
              child: Opacity(
                opacity: (pulled / _trigger).clamp(0.0, 1.0),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ready ? accent : Colors.black.withValues(alpha: 0.6),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Icon(Icons.chevron_left,
                      size: 30,
                      color: ready
                          ? (ThemeData.estimateBrightnessForColor(accent) ==
                                  Brightness.dark
                              ? Colors.white
                              : Colors.black)
                          : Colors.white),
                ),
              ),
            ),
          ),
        if (widget.enabled)
          Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _edge,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (d) {
              _back.stop();
              setState(() {
                _dragging = true;
                _dx = 0;
                _y = d.localPosition.dy;
              });
            },
            onHorizontalDragUpdate: (d) => setState(() {
              _dx = math.max(0, _dx + d.delta.dx);
              _y = d.localPosition.dy;
            }),
            onHorizontalDragEnd: (d) => _end(d.velocity.pixelsPerSecond.dx),
            onHorizontalDragCancel: () => _end(0),
          ),
        ),
      ],
    );
  }
}
