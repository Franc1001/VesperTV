// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Hometivi: Smooth scrolling (Settings > Appearance > Look, on by
/// default). Lists glide to the item the remote or a tap moves to instead
/// of jumping, and phones scroll with a soft bounce at the ends. Long
/// moves still jump: gliding through a huge list would build every row on
/// the way and stall a weak box.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class SmoothScroll {
  SmoothScroll._();

  /// Read at start and when the setting changes (AppPreferences).
  static bool on = true;

  static const duration = Duration(milliseconds: 230);
  static const curve = Curves.easeOutCubic;

  /// [Scrollable.ensureVisible] that glides when the setting is on and the
  /// caller asked for no animation of its own.
  static Future<void> ensureVisible(
    BuildContext context, {
    double alignment = 0.0,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
    ScrollPositionAlignmentPolicy alignmentPolicy =
        ScrollPositionAlignmentPolicy.explicit,
  }) {
    if (on && duration == Duration.zero && _near(context, alignment)) {
      duration = SmoothScroll.duration;
      curve = SmoothScroll.curve;
    }
    return Scrollable.ensureVisible(context,
        alignment: alignment,
        duration: duration,
        curve: curve,
        alignmentPolicy: alignmentPolicy);
  }

  /// Whether revealing [context] is a short move (worth a glide).
  static bool _near(BuildContext context, double alignment) {
    try {
      final position = Scrollable.maybeOf(context)?.position;
      final object = context.findRenderObject();
      if (position == null || object == null || !position.hasPixels) {
        return false;
      }
      final viewport = RenderAbstractViewport.maybeOf(object);
      if (viewport == null) return false;
      final target = viewport.getOffsetToReveal(object, alignment).offset;
      return (target - position.pixels).abs() <=
          position.viewportDimension * 3;
    } catch (_) {
      return false;
    }
  }

  /// A step's reveal (up to ~half a screen) glides. Further moves jump:
  /// the code after them often focuses a row that must be built at once
  /// (a lazy list builds only what is near the screen).
  static bool _glide(ScrollPosition p, double to) =>
      on &&
      p.hasPixels &&
      p.hasViewportDimension &&
      (to - p.pixels).abs() > 0.5 &&
      (to - p.pixels).abs() <= p.viewportDimension * 0.6;
}

extension SmoothScrollController on ScrollController {
  /// [jumpTo], gliding instead when Smooth scrolling is on.
  void smoothJumpTo(double value) {
    if (positions.length == 1 && SmoothScroll._glide(position, value)) {
      animateTo(value,
          duration: SmoothScroll.duration, curve: SmoothScroll.curve);
    } else {
      jumpTo(value);
    }
  }
}

/// Phones: a soft bounce at the ends of lists while Smooth scrolling is on.
class SmoothScrollBehavior extends MaterialScrollBehavior {
  const SmoothScrollBehavior({this.touch = false});

  /// Not a TV box (a remote never drags a list).
  final bool touch;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      touch && SmoothScroll.on
          ? const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics())
          : super.getScrollPhysics(context);
}
