// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nox_iptv/l10n/l10n.dart';
import 'package:nox_iptv/widgets/remote_touch_pad.dart';
import 'package:nox_iptv/widgets/vesper_remote_parts.dart';

/// Owner, 2026-12-16: a touch pad instead of the D-pad on Vesper Remote,
/// like the Siri Remote / Google TV's remote app. Same keys as the D-pad.
void main() {
  late List<String> sent;
  late TouchPadGestures pad;

  setUp(() {
    L10n.code = 'en';
    sent = [];
    pad = TouchPadGestures(
        onKey: (zone, down) => sent.add('${zone.name}${down ? 'v' : '^'}'));
  });

  test('swipe right = one Right press', () {
    pad.down(const Offset(100, 100), 0);
    pad.move(const Offset(115, 102), 20);
    pad.move(const Offset(135, 104), 40);
    pad.up(60);
    expect(sent, ['rightv', 'right^']);
  });

  test('a longer swipe: one more press per step travelled', () {
    pad.down(const Offset(100, 100), 0);
    for (var y = 100.0; y >= 100 - 30 - 2 * TouchPadGestures.step; y -= 5) {
      pad.move(Offset(101, y), 0);
    }
    pad.up(50);
    expect(sent, ['upv', 'up^', 'upv', 'up^', 'upv', 'up^']);
  });

  test('tap = OK down + up', () {
    pad.down(const Offset(100, 100), 0);
    pad.move(const Offset(104, 103), 30);
    pad.tick(60);
    pad.up(120);
    expect(sent, ['okv', 'ok^']);
  });

  test('long press = OK held until the finger lifts', () {
    pad.down(const Offset(100, 100), 0);
    pad.tick(300);
    expect(sent, isEmpty);
    pad.tick(TouchPadGestures.longPressMs);
    expect(sent, ['okv']);
    pad.tick(900);
    pad.move(const Offset(160, 100), 950);
    pad.up(1200);
    expect(sent, ['okv', 'ok^']);
  });

  test('a swipe held away from its start repeats, faster further out', () {
    pad.down(const Offset(100, 100), 0);
    pad.move(const Offset(130, 100), 10); // first press
    pad.move(const Offset(195, 100), 20); // one step on: second press
    expect(sent.where((k) => k == 'rightv').length, 2);
    for (var ms = 50; ms <= 1500; ms += 30) {
      pad.tick(ms);
    }
    final near = sent.where((k) => k == 'rightv').length;
    expect(near, greaterThan(4));
    expect(TouchPadGestures.repeatEvery(250),
        lessThan(TouchPadGestures.repeatEvery(100)));
    pad.up(1510);
    final count = sent.length;
    pad.tick(2000);
    expect(sent.length, count, reason: 'nothing after the finger lifts');
  });

  test('a cancelled long press lets OK go; a cancelled swipe sends nothing',
      () {
    pad.down(const Offset(0, 0), 0);
    pad.tick(500);
    pad.cancel();
    expect(sent, ['okv', 'ok^']);
    sent.clear();
    pad.down(const Offset(0, 0), 0);
    pad.move(const Offset(5, 0), 10);
    pad.cancel();
    expect(sent, isEmpty);
  });

  testWidgets('the widget: a swipe on the pad sends Right', (tester) async {
    final keys = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: RemoteTouchPad(
          size: 240,
          onDown: (z) => keys.add('${z.name}v'),
          onUp: (z) => keys.add('${z.name}^'),
        ),
      ),
    ));
    final c = tester.getCenter(find.byType(RemoteTouchPad));
    final g = await tester.startGesture(c);
    await g.moveBy(const Offset(20, 0));
    await g.moveBy(const Offset(20, 0));
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(keys, ['rightv', 'right^']);
    expect(RemotePadZone.values, contains(RemotePadZone.right));
  });
}
