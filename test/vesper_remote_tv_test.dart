import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nox_iptv/screens/vesper_remote/remote_tv_host.dart';
import 'package:nox_iptv/services/vesper_remote/remote_fields.dart';

/// Vesper Remote on the TV side: the phone's text into the TV's focused
/// field (phase 2), and the phone's tab order merged into the saved one.
void main() {
  Future<({TextEditingController controller, FocusNode node})> field(
    WidgetTester tester, {
    bool obscure = false,
    TextInputType? type,
    TextInputAction action = TextInputAction.search,
    String hint = 'Search',
    List<String>? changes,
    void Function(String)? onSubmitted,
  }) async {
    final controller = TextEditingController();
    final node = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(node.dispose);
    // A TvTextFieldGate's field before OK: read-only, no keyboard.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TextField(
          controller: controller,
          focusNode: node,
          readOnly: true,
          obscureText: obscure,
          keyboardType: type,
          textInputAction: action,
          decoration: InputDecoration(hintText: hint),
          onChanged: changes?.add,
          onSubmitted: onSubmitted,
        ),
      ),
    ));
    node.requestFocus();
    await tester.pump();
    return (controller: controller, node: node);
  }

  testWidgets('typing on the phone fills the TV field live, then Search',
      (tester) async {
    final changes = <String>[];
    String? submitted;
    final f = await field(tester,
        changes: changes, onSubmitted: (v) => submitted = v);
    final state = RemoteFields.focused()!;
    expect(state.kind, 'text');
    expect(state.label, 'Search');
    expect(state.action, 'search');
    expect(state.value, '');

    expect(RemoteFields.type(state.id, 'the off'), isTrue);
    await tester.pump();
    // What the phone sees next: the field's text.
    expect(RemoteFields.focused()!.value, 'the off');
    // Text for another field is dropped.
    expect(RemoteFields.type('another', 'x'), isFalse);
    expect(f.controller.text, 'the off');
    expect(RemoteFields.type(state.id, 'the office', submit: true), isTrue);
    await tester.pump();
    expect(f.controller.text, 'the office');
    expect(changes, ['the off', 'the office']);
    expect(submitted, 'the office');
  });

  testWidgets('a password field: dots on the phone, its text never sent',
      (tester) async {
    final f = await field(tester,
        obscure: true, hint: 'Password', action: TextInputAction.done);
    final state = RemoteFields.focused()!;
    expect(state.kind, 'password');
    expect(RemoteFields.type(state.id, 'hunter2'), isTrue);
    await tester.pump();
    expect(f.controller.text, 'hunter2');
    expect(RemoteFields.focused()!.value, '');
    expect(RemoteFields.focused()!.toJson().toString(),
        isNot(contains('hunter2')));
  });

  testWidgets('a number field says so; a one-line field gets no line break',
      (tester) async {
    final f = await field(tester, type: TextInputType.number, hint: 'PIN');
    final state = RemoteFields.focused()!;
    expect(state.kind, 'number');
    RemoteFields.type(state.id, '12\n34');
    await tester.pump();
    expect(f.controller.text, '12 34');
  });

  testWidgets('no field focused: nothing for the phone', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('no field')));
    expect(RemoteFields.focused(), isNull);
  });

  group('tab order from the phone', () {
    const saved = [
      'Home',
      'search',
      'multiview', // hidden on this TV: the phone never saw it
      'sports',
      'TV',
      'ondemand',
      'hub',
      'music',
    ];

    test('shown tabs take the phone\'s order, hidden ones keep their place',
        () {
      final order = ['TV', 'Home', 'search', 'sports', 'ondemand', 'hub'];
      expect(AppRemoteTvHost.mergeOrder(saved, order, ['music', 'recordings']),
          ['TV', 'Home', 'multiview', 'search', 'sports', 'ondemand', 'hub']);
    });

    test('a tab moved into More leaves the pill and joins More', () {
      final tabs = ['Home', 'search', 'TV', 'ondemand', 'hub', 'music'];
      final more = ['recordings', 'sports'];
      expect(AppRemoteTvHost.mergeOrder(saved, tabs, more),
          ['Home', 'search', 'multiview', 'TV', 'ondemand', 'hub', 'music']);
      expect(AppRemoteTvHost.mergeOrder(['recordings'], more, tabs),
          ['recordings', 'sports']);
    });
  });

  test('the phone leaves out a TV-only "(press OK ...)" hint, not "(optional)"',
      () {
    expect(RemoteFields.phoneLabel('Search everything... (press OK to type)'),
        'Search everything...');
    expect(RemoteFields.phoneLabel('Tout rechercher… (OK pour écrire)'),
        'Tout rechercher…');
    expect(
        RemoteFields.phoneLabel('Password (optional)'), 'Password (optional)');
    expect(RemoteFields.phoneLabel('Name'), 'Name');
  });
}
