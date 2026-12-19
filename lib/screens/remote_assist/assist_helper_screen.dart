// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Settings > Help > Remote assistance > Help someone (dev-notes/remote-assist.md): the helper
/// types the 6-digit code Mom reads out, reads her the check number, then
/// sees her VesperTV and presses its buttons.
///
/// - A TV box / Apple TV helper drives Mom's box with its own remote: the
///   connected screen keeps focus on ONE node whose key handler forwards
///   every press (no focusable children: nothing may take a press). A held
///   OK / arrow (>= [holdAfter]) goes as one press with its length, so hold
///   menus work there. Holding Back [panelAfter] opens this screen's own
///   panel instead (Type text, Send their log, Reload, Leave).
/// - A phone / tablet / computer helper gets a pad beside her screen;
///   computers also forward their keyboard (arrows, Enter, Esc / Backspace,
///   Space, digits). Her screen itself takes a click or a finger tap (held =
///   a long press), the mouse wheel and a right-click for Back
///   ([AssistPointerArea]).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../l10n/l10n.dart';
import '../../services/cloud_sync_service.dart' show describeSyncDevice;
import '../../services/device_memory_service.dart';
import '../../services/held_key_swallow.dart';
import '../../services/music/music_remote_keys.dart';
import '../../services/remote_assist/assist_crypto.dart';
import '../../services/remote_assist/assist_helper.dart';
import '../../utils/desktop_platform.dart';
import '../../utils/tv_theme.dart';
import '../../widgets/assist_pointer_area.dart';
import '../../widgets/settings_scaffold.dart';
import '../../widgets/tv_dialog_option.dart';
import '../../widgets/tv_text_field_gate.dart';
import '../settings/transfer_screen.dart' show TransferCodeKey;

class AssistHelperScreen extends StatefulWidget {
  const AssistHelperScreen({
    super.key,
    this.newSession,
    this.myName,
    this.remote,
  });

  /// Tests: a session on a fake relay. One session per try (a session joins
  /// once), so Try again asks for a new one.
  final AssistHelperSession Function()? newSession;

  /// The name Mom sees ("Dom's phone"); null = this device's sync name.
  final String? myName;

  /// True = driven by a remote (TV box, Apple TV); null = this device's kind.
  final bool? remote;

  /// A press at least this long goes to Mom's box as a hold.
  static const holdAfter = Duration(milliseconds: 550);

  /// Holding Back this long opens the helper's own panel.
  static const panelAfter = Duration(milliseconds: 1500);

  /// Code length.
  static const codeLength = 6;

  /// Tests: the clock that measures a press.
  @visibleForTesting
  static DateTime Function() debugNow = DateTime.now;

  @override
  State<AssistHelperScreen> createState() => _AssistHelperScreenState();
}

class _AssistHelperScreenState extends State<AssistHelperScreen> {
  late AssistHelperSession _session;
  StreamSubscription<AssistActionResult>? _resultsSub;
  String _code = '';
  String? _note;
  Timer? _noteTimer;
  bool _awake = false;

  late final bool _remote =
      widget.remote ?? (DeviceTypeService.television || isAppleTv);

  // TV keypad: 3 x 3 + Back / 0 / OK, like Transfer's Receive.
  static const _keys = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['back', '0', 'ok'],
  ];
  late final _keyNodes = [
    for (final row in _keys) [for (final _ in row) FocusNode()],
  ];
  final _codeField = TextEditingController();
  final _codeFocus = FocusNode();
  final _connectNode = FocusNode();

  /// The connected screen's one node (remote) / the pad's key listener.
  final _screenNode = FocusNode(debugLabel: 'assistScreen');

  /// The press being measured: its key code and when it started.
  LogicalKeyboardKey? _downKey;
  int? _downCode;
  DateTime? _downAt;
  Timer? _backTimer;

  @override
  void initState() {
    super.initState();
    // Play/Pause goes to the other device, never to this one's music.
    MusicRemoteKeys.suspended++;
    _startSession();
  }

  void _startSession() {
    _session = widget.newSession?.call() ?? AssistHelperSession();
    _session.addListener(_changed);
    _resultsSub = _session.results.listen(_onResult);
  }

  void _changed() {
    if (!mounted) return;
    final connected = _session.state == AssistHelperState.connected;
    if (connected != _awake) _keepAwake(connected);
    if (connected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_screenNode.hasFocus) _screenNode.requestFocus();
      });
    }
    if (_session.state == AssistHelperState.ended &&
        _session.endReason == AssistEndReason.left) {
      // The helper chose Leave: nothing more to say here.
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {});
  }

  Future<void> _keepAwake(bool on) async {
    _awake = on;
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {}
  }

  void _onResult(AssistActionResult r) {
    if (!mounted) return;
    final text = switch (r.action) {
      AssistActions.sendLog => r.ok && (r.text?.isNotEmpty ?? false)
          ? tr('Their log was sent: {code}', {'code': r.text!})
          : tr('Their log couldn\'t be sent.'),
      AssistActions.reloadChannel => r.ok
          ? tr('Their channel is reloading.')
          : tr('Their channel couldn\'t be reloaded.'),
      _ => null,
    };
    if (text != null) {
      _showNote(text, seconds: r.action == AssistActions.sendLog ? 30 : 6);
    }
  }

  void _showNote(String text, {int seconds = 6}) {
    _noteTimer?.cancel();
    setState(() => _note = text);
    _noteTimer = Timer(Duration(seconds: seconds), () {
      if (mounted) setState(() => _note = null);
    });
  }

  @override
  void dispose() {
    MusicRemoteKeys.suspended--;
    _noteTimer?.cancel();
    _backTimer?.cancel();
    _resultsSub?.cancel();
    _session.removeListener(_changed);
    _session.dispose(); // leaves when still in a session
    if (_awake) _keepAwake(false);
    for (final row in _keyNodes) {
      for (final n in row) {
        n.dispose();
      }
    }
    _codeField.dispose();
    _codeFocus.dispose();
    _connectNode.dispose();
    _screenNode.dispose();
    if (_landscapeForced) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    super.dispose();
  }

  // ----------------------------------------------------------------- join

  Future<String> _name() async {
    final given = widget.myName;
    if (given != null && given.isNotEmpty) return given;
    try {
      final label = await describeSyncDevice();
      if (label.name.isNotEmpty) return label.name;
    } catch (_) {}
    return 'Hometivi';
  }

  Future<void> _join() async {
    final code = _code;
    if (code.length != AssistHelperScreen.codeLength ||
        _session.state != AssistHelperState.idle) {
      return;
    }
    final name = await _name();
    await _session.join(code, name);
  }

  void _tryAgain() {
    _resultsSub?.cancel();
    _session.removeListener(_changed);
    _session.dispose();
    setState(() {
      _code = '';
      _codeField.clear();
      _note = null;
      _startSession();
    });
  }

  void _type(String key) {
    setState(() {
      if (key == 'back') {
        if (_code.isNotEmpty) _code = _code.substring(0, _code.length - 1);
      } else if (key == 'ok') {
        unawaited(_join());
      } else if (_code.length < AssistHelperScreen.codeLength) {
        _code += key;
      }
    });
    if (_code.length == AssistHelperScreen.codeLength && key != 'ok') {
      // The last digit: jump to OK.
      _keyNodes[3][2].requestFocus();
    }
  }

  KeyEventResult _onKeypadKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final digit = _digitOf(key);
    if (digit != null) {
      _type('$digit');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _type('back');
      return KeyEventResult.handled;
    }
    // Explicit grid moves (CLAUDE.md §10).
    final dir = switch (key) {
      LogicalKeyboardKey.arrowUp => (-1, 0),
      LogicalKeyboardKey.arrowDown => (1, 0),
      LogicalKeyboardKey.arrowLeft => (0, -1),
      LogicalKeyboardKey.arrowRight => (0, 1),
      _ => null,
    };
    if (dir == null) return KeyEventResult.ignored;
    for (var r = 0; r < _keys.length; r++) {
      for (var c = 0; c < _keys[r].length; c++) {
        if (_keyNodes[r][c].hasFocus) {
          final nr = (r + dir.$1).clamp(0, _keys.length - 1);
          final nc = (c + dir.$2).clamp(0, _keys[nr].length - 1);
          _keyNodes[nr][nc].requestFocus();
          return KeyEventResult.handled;
        }
      }
    }
    _keyNodes[0][0].requestFocus();
    return KeyEventResult.handled;
  }

  static int? _digitOf(LogicalKeyboardKey key) {
    const digits = [
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    const numpad = [
      LogicalKeyboardKey.numpad0,
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad4,
      LogicalKeyboardKey.numpad5,
      LogicalKeyboardKey.numpad6,
      LogicalKeyboardKey.numpad7,
      LogicalKeyboardKey.numpad8,
      LogicalKeyboardKey.numpad9,
    ];
    final i = digits.indexOf(key);
    if (i >= 0) return i;
    final j = numpad.indexOf(key);
    return j >= 0 ? j : null;
  }

  // ------------------------------------------------------------ forwarding

  /// The Android key code for a key of this device, or null.
  int? _androidCode(LogicalKeyboardKey key) {
    final digit = _digitOf(key);
    if (digit != null) return AssistKeyCodes.digits[digit];
    if (key == LogicalKeyboardKey.arrowUp) return AssistKeyCodes.up;
    if (key == LogicalKeyboardKey.arrowDown) return AssistKeyCodes.down;
    if (key == LogicalKeyboardKey.arrowLeft) return AssistKeyCodes.left;
    if (key == LogicalKeyboardKey.arrowRight) return AssistKeyCodes.right;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      return AssistKeyCodes.center;
    }
    if (_isBack(key)) return AssistKeyCodes.back;
    if (key == LogicalKeyboardKey.contextMenu) return AssistKeyCodes.menu;
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.space) {
      return AssistKeyCodes.playPause;
    }
    if (key == LogicalKeyboardKey.mediaRewind) return AssistKeyCodes.rewind;
    if (key == LogicalKeyboardKey.mediaFastForward) {
      return AssistKeyCodes.fastForward;
    }
    if (key == LogicalKeyboardKey.channelUp ||
        key == LogicalKeyboardKey.pageUp) {
      return AssistKeyCodes.channelUp;
    }
    if (key == LogicalKeyboardKey.channelDown ||
        key == LogicalKeyboardKey.pageDown) {
      return AssistKeyCodes.channelDown;
    }
    if (key == LogicalKeyboardKey.guide) return AssistKeyCodes.guide;
    return null;
  }

  static bool _isBack(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.goBack ||
      key == LogicalKeyboardKey.escape ||
      key == LogicalKeyboardKey.browserBack ||
      key == LogicalKeyboardKey.backspace;

  /// The connected screen's key handler: each press is measured and sent on
  /// its release (one press with its length when held). Repeats are the
  /// same press. Back held [AssistHelperScreen.panelAfter] = the panel.
  KeyEventResult _onScreenKey(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    final code = _androidCode(key);
    if (code == null) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (event is KeyDownEvent) {
      _sendPending(); // another key's press that never ended
      _downKey = key;
      _downCode = code;
      _downAt = AssistHelperScreen.debugNow();
      if (code == AssistKeyCodes.back) {
        _backTimer?.cancel();
        _backTimer = Timer(AssistHelperScreen.panelAfter, () {
          if (_downKey != key) return;
          _clearPress();
          HeldKeySwallow.restOfPress(key);
          unawaited(_openPanel());
        });
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) {
      if (_downKey == key) _sendPending();
      return KeyEventResult.handled;
    }
    return KeyEventResult.handled;
  }

  void _sendPending() {
    final code = _downCode, at = _downAt;
    _clearPress();
    if (code == null || at == null) return;
    final held = AssistHelperScreen.debugNow().difference(at);
    unawaited(_session.sendKey(code,
        holdMs:
            held >= AssistHelperScreen.holdAfter ? held.inMilliseconds : 0));
  }

  void _clearPress() {
    _backTimer?.cancel();
    _downKey = null;
    _downCode = null;
    _downAt = null;
  }

  void _press(int code, {int holdMs = 0}) =>
      unawaited(_session.sendKey(code, holdMs: holdMs));

  // ----------------------------------------------------------------- panel

  Future<void> _openPanel() async {
    if (_session.state != AssistHelperState.connected) return;
    final pick = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Help someone')),
        children: [
          for (final (i, (id, icon, label)) in [
            ('back', Icons.settings_remote_outlined, tr('Back to helping')),
            ('text', Icons.keyboard_outlined, tr('Type text')),
            ('log', Icons.bug_report_outlined, tr('Send their log')),
            ('reload', Icons.refresh, tr('Reload their channel')),
            ('leave', Icons.logout, tr('Leave')),
          ].indexed)
            TvDialogOption(
              autofocus: i == 0,
              onPressed: () => Navigator.of(context).pop(id),
              child: Row(children: [
                Icon(icon, size: 22),
                const SizedBox(width: 14),
                Flexible(child: Text(label)),
              ]),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'text':
        await _typeText();
      case 'log':
        _action(AssistActions.sendLog);
      case 'reload':
        _action(AssistActions.reloadChannel);
      case 'leave':
        await _session.leave();
    }
    if (mounted && _session.state == AssistHelperState.connected) {
      _screenNode.requestFocus();
    }
  }

  void _action(String action) {
    unawaited(_session.sendAction(action));
    _showNote(action == AssistActions.sendLog
        ? tr('Sending their log…')
        : tr('Reloading their channel…'));
  }

  Future<void> _typeText() async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => const _TypeTextDialog(),
    );
    if (text != null && text.isNotEmpty) await _session.sendText(text);
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final state = _session.state;
    if (state == AssistHelperState.connected) return _connected(context);
    return withTvThemeIfNeeded(
      context,
      (context) => SettingsScaffold(
        title: tr('Help someone'),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: switch (state) {
              AssistHelperState.idle => _entry(context),
              AssistHelperState.joining => _waiting(context, null),
              AssistHelperState.waitingForOk =>
                _waiting(context, _session.checkNumber),
              _ => _ended(context),
            },
          ),
        ),
      ),
    );
  }

  Widget _entry(BuildContext context) {
    final intro = [
      Text(tr('Enter the code shown on their screen'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 18)),
      const SizedBox(height: 6),
      Text(
          tr('They open Settings > Help > Remote assistance on their box and read you the code.'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white60, fontSize: 13)),
      const SizedBox(height: 16),
    ];
    if (!_remote) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ...intro,
          TvTextFieldGate(
            focusNode: _codeFocus,
            builder: (context, readOnly) => TextField(
              key: const ValueKey('assistCodeField'),
              controller: _codeField,
              focusNode: _codeFocus,
              readOnly: readOnly,
              autofocus: true,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              maxLength: AssistHelperScreen.codeLength,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(
                  fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: 8),
              decoration: InputDecoration(
                hintText: '······',
                counterText: '',
                border: const OutlineInputBorder(),
                labelText: tr('Code'),
              ),
              onChanged: (v) => setState(() => _code = v),
              onSubmitted: (_) => _join(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            focusNode: _connectNode,
            onPressed:
                _code.length == AssistHelperScreen.codeLength ? _join : null,
            icon: const Icon(Icons.support_agent),
            label: Text(tr('Connect')),
          ),
        ]),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final codeText = _code.padRight(AssistHelperScreen.codeLength, '·');
    final info = Column(mainAxisSize: MainAxisSize.min, children: [
      ...intro,
      Text('${codeText.substring(0, 3)} ${codeText.substring(3)}',
          style: TextStyle(
              color: scheme.primary,
              fontSize: 40,
              fontWeight: FontWeight.w800,
              letterSpacing: 6)),
    ]);
    final keypad = Column(mainAxisSize: MainAxisSize.min, children: [
      for (final (r, row) in _keys.indexed)
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (c, key) in row.indexed)
            Padding(
              padding: const EdgeInsets.all(5),
              child: TransferCodeKey(
                focusNode: _keyNodes[r][c],
                autofocus: r == 0 && c == 0,
                label: key,
                enabled: key != 'ok' ||
                    _code.length == AssistHelperScreen.codeLength,
                onPressed: () => _type(key),
              ),
            ),
        ]),
    ]);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKeypadKey,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = MediaQuery.sizeOf(context);
          // Short TV screens: side by side (Transfer's Receive, 2026-11-22).
          if (size.width >= 720 && size.height < 600) {
            return Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: info),
              ),
              const SizedBox(width: 40),
              keypad,
            ]);
          }
          return Column(mainAxisSize: MainAxisSize.min, children: [
            info,
            const SizedBox(height: 12),
            keypad,
          ]);
        },
      ),
    );
  }

  Widget _waiting(BuildContext context, String? check) {
    final scheme = Theme.of(context).colorScheme;
    return Focus(
      autofocus: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (check == null) ...[
          const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(height: 16),
          Text(tr('Connecting…'),
              style: const TextStyle(color: Colors.white70, fontSize: 18)),
        ] else ...[
          Text(tr('Read this number to them:'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 20)),
          const SizedBox(height: 8),
          Text(check,
              key: const ValueKey('assistCheckNumber'),
              style: TextStyle(
                  color: scheme.primary,
                  fontSize: 64,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 10)),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Flexible(
              child: Text(tr('Waiting for them to press OK…'),
                  style: const TextStyle(color: Colors.white70, fontSize: 16)),
            ),
          ]),
        ],
      ]),
    );
  }

  static String endText(AssistEndReason? why) => switch (why) {
        AssistEndReason.noCode => tr(
            'That code isn\'t open. Check it with them, or ask them for a new one.'),
        AssistEndReason.denied => tr('They said no.'),
        AssistEndReason.hostLeft => tr('They ended remote assistance.'),
        AssistEndReason.tooMany =>
          tr('Too many tries from this network. Try again later.'),
        AssistEndReason.busy =>
          tr('Remote assistance is busy right now. Try again in a minute.'),
        AssistEndReason.timedOut => tr('Remote assistance timed out.'),
        AssistEndReason.left => tr('You left.'),
        _ => tr('The connection was lost.'),
      };

  Widget _ended(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.info_outline, size: 40, color: Colors.white70),
        const SizedBox(height: 12),
        Text(endText(_session.endReason),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 18)),
        const SizedBox(height: 20),
        Row(mainAxisSize: MainAxisSize.min, children: [
          FilledButton(
            autofocus: true,
            onPressed: _tryAgain,
            child: Text(tr('Try again')),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(tr('Close')),
          ),
        ]),
      ]);

  // ------------------------------------------------------------- connected

  Widget _connected(BuildContext context) {
    final view = _theirScreen();
    final Widget body;
    if (_remote) {
      // One node, its own key handler, no focusable child.
      body = Focus(
        focusNode: _screenNode,
        autofocus: true,
        onKeyEvent: _onScreenKey,
        child: Stack(children: [
          Positioned.fill(child: view),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _statusBar(tr(
                'Your remote presses their buttons · Hold Back for options')),
          ),
        ]),
      );
    } else {
      body = Focus(
        focusNode: _screenNode,
        autofocus: true,
        // Computers: the keyboard drives her box; a press on a pad button
        // bubbles up here first (before the app's own shortcuts).
        onKeyEvent: isDesktopTarget ? _onScreenKey : null,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth > box.maxHeight;
          final pad = _Pad(
            onKey: _press,
            onText: _typeText,
            onAction: _action,
            onLeave: () => _session.leave(),
            compact: wide,
          );
          if (wide) {
            // The picture fills the height; the pad is a column at the side,
            // scaled to fit (a phone on its side is ~390-430 dp high: no
            // scrolling).
            final side = (box.maxWidth * 0.3).clamp(200.0, 300.0);
            return Row(children: [
              Expanded(
                child: Column(children: [
                  Expanded(child: _pictureWithButton(fullScreen: true)),
                  _statusBar(null),
                ]),
              ),
              SizedBox(
                width: side,
                height: box.maxHeight,
                child: _fit(pad, _Pad.compactWidth, 1.15),
              ),
            ]);
          }
          // Portrait: the picture box is the picture's own shape (no black
          // above and below it); the pad takes the rest, bigger when it fits.
          return Column(children: [
            ValueListenableBuilder<AssistScreen?>(
              valueListenable: _session.screen,
              builder: (context, shot, _) {
                final ratio = shot == null || shot.height <= 0
                    ? 16 / 9
                    : (shot.width / shot.height).clamp(0.5, 3.0);
                return AspectRatio(
                  aspectRatio: ratio,
                  child: _pictureWithButton(fullScreen: false),
                );
              },
            ),
            _statusBar(null),
            Expanded(child: _fit(pad, _Pad.fullWidth, 1.4)),
          ]);
        }),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(child: body),
    );
  }

  /// [child] laid out [width] wide, then scaled to fit the space: smaller
  /// when it must (a short phone on its side, a big font), bigger up to
  /// [maxScale] when there is room. Never scrolls, never overflows.
  Widget _fit(Widget child, double width, double maxScale) =>
      LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : width;
        final h = box.maxHeight.isFinite ? box.maxHeight : 600.0;
        return Center(
          child: SizedBox(
            width: w.clamp(0.0, width * maxScale),
            height: h,
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(width: width, child: child),
            ),
          ),
        );
      });

  /// A phone or tablet: Full screen turns the phone on its side (the
  /// picture then fills the height), and back.
  bool _landscapeForced = false;

  Future<void> _setLandscape(bool on) async {
    setState(() => _landscapeForced = on);
    try {
      await SystemChrome.setPreferredOrientations(on
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight
            ]
          : const []);
    } catch (_) {}
  }

  Widget _pictureWithButton({required bool fullScreen}) {
    final view = _theirScreen();
    if (isDesktopTarget) return view;
    final exit = fullScreen && _landscapeForced;
    if (fullScreen && !exit) return view; // turned by hand: nothing to undo
    return Stack(children: [
      Positioned.fill(child: view),
      Positioned(
        right: 6,
        top: 6,
        child: IconButton.filledTonal(
          key: const ValueKey('assistFullScreen'),
          tooltip: exit ? tr('Exit full screen') : tr('Full screen'),
          icon: Icon(exit ? Icons.fullscreen_exit : Icons.fullscreen),
          onPressed: () => _setLandscape(!exit),
        ),
      ),
    ]);
  }

  Widget _theirScreen() => ValueListenableBuilder<AssistScreen?>(
        valueListenable: _session.screen,
        builder: (context, shot, _) => ColoredBox(
          color: Colors.black,
          child: shot == null
              ? Center(
                  child: Text(tr('Waiting for their screen…'),
                      style: const TextStyle(color: Colors.white60)))
              // Fills its box (contain): a 960 px frame grows on a big
              // window too, instead of staying at its own pixel size.
              : _clickable(
                  shot,
                  SizedBox.expand(
                    child: Image.memory(
                      shot.jpeg,
                      key: const ValueKey('assistFrame'),
                      gaplessPlayback: true,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
        ),
      );

  /// A mouse or a finger on her picture (a TV box helper has neither: its
  /// remote's presses go over as they are).
  Widget _clickable(AssistScreen shot, Widget picture) {
    if (_remote) return picture;
    return AssistPointerArea(
      frame: Size(shot.width.toDouble(), shot.height.toDouble()),
      onTap: (at, holdMs) =>
          unawaited(_session.sendTap(at.dx, at.dy, holdMs: holdMs)),
      onScroll: (at, notches) =>
          unawaited(_session.sendScroll(at.dx, at.dy, notches)),
      onBack: () => _press(AssistKeyCodes.back),
      child: picture,
    );
  }

  Widget _statusBar(String? hint) => ValueListenableBuilder<AssistScreen?>(
        valueListenable: _session.screen,
        builder: (context, shot, _) {
          final parts = [
            if (_session.hostName != null)
              tr('Helping {name}', {'name': _session.hostName!}),
            if (shot?.playing != null)
              tr('Playing: {name}', {'name': shot!.playing!}),
          ];
          final note = _note;
          return Container(
            color: Colors.black.withValues(alpha: 0.7),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (note != null)
                    Text(note,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                  if (parts.isNotEmpty || hint != null)
                    Text([...parts, if (hint != null) hint].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13)),
                ]),
          );
        },
      );
}

/// The phone / tablet / computer pad. [compact] = a phone on its side: the
/// D-pad over two rows of small keys and the actions as round buttons.
class _Pad extends StatelessWidget {
  const _Pad({
    required this.onKey,
    required this.onText,
    required this.onAction,
    required this.onLeave,
    this.compact = false,
  });

  /// The widths the pad is laid out at (then scaled to fit, [_fit]).
  static const fullWidth = 340.0, compactWidth = 230.0;

  final void Function(int code, {int holdMs}) onKey;
  final VoidCallback onText;
  final void Function(String action) onAction;
  final VoidCallback onLeave;
  final bool compact;

  Widget _round(IconData icon, String tip, VoidCallback onTap,
          {double size = 56}) =>
      Padding(
        padding: const EdgeInsets.all(3),
        child: SizedBox(
          width: size,
          height: size,
          child: IconButton.filledTonal(
            tooltip: tip,
            padding: EdgeInsets.zero,
            icon: Icon(icon, size: size * 0.45),
            onPressed: onTap,
          ),
        ),
      );

  Widget _key(IconData icon, String tip, int code, {double size = 56}) =>
      _round(icon, tip, () => onKey(code), size: size);

  Widget _chip(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.all(3),
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
        ),
      );

  Widget _ok(BuildContext context, double size) => Padding(
        padding: const EdgeInsets.all(3),
        child: SizedBox(
          width: size,
          height: size,
          child: GestureDetector(
            // Long-press OK = a hold on her box (hold menus).
            onLongPress: () => onKey(AssistKeyCodes.center, holdMs: 800),
            child: FilledButton(
              key: const ValueKey('assistOk'),
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                // The default 24 px sides left "OK" no room: it wrapped to
                // "O / K" on a phone (owner's screenshot).
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                backgroundColor: Theme.of(context).colorScheme.primary,
              ),
              onPressed: () => onKey(AssistKeyCodes.center),
              child: Padding(
                padding: EdgeInsets.all(size * 0.2),
                child: const FittedBox(
                  child: Text('OK',
                      maxLines: 1,
                      softWrap: false,
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final arrow = compact ? 52.0 : 60.0, ok = compact ? 62.0 : 76.0;
    final small = compact ? 46.0 : 52.0;
    final dpad = Column(mainAxisSize: MainAxisSize.min, children: [
      _key(Icons.keyboard_arrow_up, tr('Up'), AssistKeyCodes.up, size: arrow),
      Row(mainAxisSize: MainAxisSize.min, children: [
        _key(Icons.keyboard_arrow_left, tr('Left'), AssistKeyCodes.left,
            size: arrow),
        _ok(context, ok),
        _key(Icons.keyboard_arrow_right, tr('Right'), AssistKeyCodes.right,
            size: arrow),
      ]),
      _key(Icons.keyboard_arrow_down, tr('Down'), AssistKeyCodes.down,
          size: arrow),
    ]);
    final keys = [
      Row(mainAxisSize: MainAxisSize.min, children: [
        _key(Icons.arrow_back, tr('Back'), AssistKeyCodes.back, size: small),
        _key(Icons.home_outlined, tr('Home'), AssistKeyCodes.home, size: small),
        _key(Icons.settings_outlined, tr('Settings'), AssistKeyCodes.menu,
            size: small),
        _key(Icons.play_arrow, tr('Play / Pause'), AssistKeyCodes.playPause,
            size: small),
      ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        _key(Icons.fast_rewind, tr('Rewind'), AssistKeyCodes.rewind,
            size: small),
        _key(Icons.expand_less, tr('Channel up'), AssistKeyCodes.channelUp,
            size: small),
        _key(Icons.expand_more, tr('Channel down'), AssistKeyCodes.channelDown,
            size: small),
        _key(Icons.fast_forward, tr('Fast forward'), AssistKeyCodes.fastForward,
            size: small),
      ]),
    ];
    final Widget actions = compact
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            _round(Icons.keyboard_outlined, tr('Type text'), onText,
                size: small),
            _round(Icons.bug_report_outlined, tr('Send their log'),
                () => onAction(AssistActions.sendLog),
                size: small),
            _round(Icons.refresh, tr('Reload their channel'),
                () => onAction(AssistActions.reloadChannel),
                size: small),
            _round(Icons.logout, tr('Leave'), onLeave, size: small),
          ])
        : Wrap(alignment: WrapAlignment.center, children: [
            _chip(Icons.keyboard_outlined, tr('Type text'), onText),
            _chip(Icons.bug_report_outlined, tr('Send their log'),
                () => onAction(AssistActions.sendLog)),
            _chip(Icons.refresh, tr('Reload their channel'),
                () => onAction(AssistActions.reloadChannel)),
            _chip(Icons.logout, tr('Leave'), onLeave),
          ]);
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        dpad,
        SizedBox(height: compact ? 4 : 10),
        ...keys,
        SizedBox(height: compact ? 4 : 10),
        actions,
      ]),
    );
  }
}

/// Type text: what the helper types goes into the field Mom's box has
/// selected.
class _TypeTextDialog extends StatefulWidget {
  const _TypeTextDialog();

  @override
  State<_TypeTextDialog> createState() => _TypeTextDialogState();
}

class _TypeTextDialogState extends State<_TypeTextDialog> {
  final _text = TextEditingController();
  final _node = FocusNode();

  @override
  void dispose() {
    // After the close animation (CLAUDE.md: name dialogs).
    final text = _text, node = _node;
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      text.dispose();
      node.dispose();
    });
    super.dispose();
  }

  void _send() => Navigator.of(context).pop(_text.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Type text')),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('It goes into the field they have selected.'),
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 12),
            TvTextFieldGate(
              focusNode: _node,
              builder: (context, readOnly) => TextField(
                key: const ValueKey('assistTypeField'),
                controller: _text,
                focusNode: _node,
                readOnly: readOnly,
                autofocus: true,
                maxLength: 500,
                decoration: const InputDecoration(
                    border: OutlineInputBorder(), counterText: ''),
                onSubmitted: (_) => _send(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('Cancel'))),
          FilledButton(onPressed: _send, child: Text(tr('Send'))),
        ],
      );
}
