// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import '../../services/app_preferences.dart';
import '../../services/epg_service.dart';
import '../../services/guide_key.dart';
import '../../services/music/music_player.dart';
import '../../services/play_on_tv/play_on_tv.dart';
import '../../services/playback_service.dart';
import '../../services/recording_service.dart';
import '../../services/remote_buttons.dart';
import '../../services/vesper_remote/remote_fields.dart';
import '../../services/vesper_remote/remote_protocol.dart';
import '../../services/vesper_remote/remote_server.dart';
import '../../utils/constants.dart';
import '../../widgets/player_options_order.dart';
import '../../widgets/top_notice_overlay.dart';

/// Vesper Remote's TV side in the app (remote_server.dart runs the
/// sessions): a phone's key goes to the activity like the remote's own
/// (RemoteAssistBridge.kt `keyDown` / `keyUp`: real holds, the TV's own
/// repeats), its buttons run the same actions as Remote buttons, a section
/// tile opens the main tab as the pill does, a reorder writes the viewer's
/// `vesper_tab_order`, and typed text goes into the focused field as if
/// typed there.
class AppRemoteTvHost implements RemoteTvHost {
  AppRemoteTvHost({
    required this.navigatorKey,
    required this.playback,
    required this.prefs,
    required this.epg,
    required this.profileName,
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('vespertv/assist');

  final GlobalKey<NavigatorState> navigatorKey;
  final PlaybackService playback;
  final AppPreferences prefs;
  final EpgService epg;
  final String Function() profileName;
  final MethodChannel _channel;

  bool _muted = false;
  bool _listening = false;

  // ------------------------------------------------------------------ keys

  @override
  Future<void> key(int code, RemoteKeyAction action) async {
    try {
      switch (action) {
        case RemoteKeyAction.down:
          await _channel.invokeMethod<void>('keyDown', {'code': code});
        case RemoteKeyAction.up:
          await _channel.invokeMethod<void>('keyUp', {'code': code});
        case RemoteKeyAction.press:
          await _channel.invokeMethod<void>('keyDown', {'code': code});
          await _channel.invokeMethod<void>('keyUp', {'code': code});
      }
    } on MissingPluginException {
      // Not an Android build: nothing presses keys here.
    }
  }

  @override
  Future<void> releaseKeys() async {
    try {
      await _channel.invokeMethod<void>('keysUp');
    } on MissingPluginException {
      // Not Android.
    }
  }

  // --------------------------------------------------------------- actions

  @override
  Future<void> action(String id) async {
    final player = RemoteButtons.instance.player;
    switch (id) {
      case RemoteActions.mute:
        _setMuted(!_muted);
        return;
      case RemoteActions.options:
        if (player != null) {
          player.showOptions();
        } else {
          TopNotice.show(tr('Not available here'),
              duration: const Duration(seconds: 2));
        }
        return;
      case RemoteActions.recall:
        // The player's Recall (recent channels); out of it, the channel
        // before this one.
        if (player != null && PlayerOptionsOrder.activate('recall')) return;
        await RemoteButtons.instance.runner?.call(RemoteActions.lastChannel);
        return;
      case RemoteActions.fullScreen:
        // The phone's now-on card (owner, box 1312): the playing channel /
        // movie / episode full screen, as OK on the preview. Already full
        // screen, or nothing playing (V-Musik isn't a player) = nothing,
        // not even a notice.
        if (player != null ||
            playback.currentChannel == null ||
            playback.controller == null) {
          return;
        }
    }
    // Full screen and Settings are Remote buttons' own actions (Settings
    // through the TV home's opener: its PIN, as More > Settings).
    await RemoteButtons.instance.runner?.call(id);
  }

  /// VesperTV's own sound (never the TV's volume): the playing video's.
  void _setMuted(bool on) {
    _muted = on;
    unawaited(playback.controller?.setVolume(on ? 0 : 1));
    debugPrint('VesperRemote: sound ${on ? 'off' : 'on'}');
    PlayOnTv.instance.remoteChanged();
  }

  /// A new channel while muted stays muted.
  void _playbackChanged() {
    if (_muted) unawaited(playback.controller?.setVolume(0));
    PlayOnTv.instance.remoteChanged();
  }

  // -------------------------------------------------------------- sections

  @override
  Future<bool> open(String tab) async {
    if (!AppPreferences.mainTabIds.contains(tab) || !_shown(tab)) return false;
    final nav = navigatorKey.currentState;
    if (nav == null) return false;
    final opened = GuideKey.openMainTab(nav, tab) ?? false;
    if (!opened) {
      TopNotice.show(tr('Not available here'),
          duration: const Duration(seconds: 2));
    }
    return opened;
  }

  @override
  Future<void> reorder(List<String> tabs, List<String> more) async {
    // Hidden tabs keep their place among the shown ones: the phone only
    // knows the shown ones.
    final shownTabs = [
      for (final t in tabs)
        if (_shown(t)) t
    ];
    final shownMore = [
      for (final t in more)
        if (_shown(t)) t
    ];
    // At least two tabs stay in the pill (the pill's own rule).
    if (shownTabs.length < 2) return;
    prefs.setTabLayout(mergeOrder(prefs.tabOrder, shownTabs, shownMore),
        mergeOrder(prefs.moreTabs, shownMore, shownTabs));
    debugPrint('VesperRemote: tab order from the phone');
  }

  /// [saved]'s hidden ids where they were, the [order] of shown ones in
  /// the shown places, [order]'s ids new to this list at the end; [other]'s
  /// out.
  @visibleForTesting
  static List<String> mergeOrder(
      List<String> saved, List<String> order, List<String> other) {
    final shown = {...order};
    final out = <String>[];
    var next = 0;
    for (final id in saved) {
      if (other.contains(id)) continue;
      if (shown.contains(id)) {
        if (next < order.length) out.add(order[next++]);
      } else {
        out.add(id);
      }
    }
    while (next < order.length) {
      out.add(order[next++]);
    }
    return out;
  }

  /// The pill shows tab [id] (TvHomeScreen's `_destSpec` on an Android TV).
  bool _shown(String id) => switch (id) {
        'Home' => !prefs.homeHidden,
        'search' => true,
        'multiview' => !prefs.hideMultiview,
        'sports' => !prefs.sportsTabHidden,
        'TV' => !prefs.isTabHidden('TV'),
        'ondemand' => prefs.onDemandTabs.isNotEmpty,
        'hub' => !prefs.hideArchive,
        'music' => !prefs.musicTabHidden,
        'recordings' =>
          !prefs.hideRecordings && RecordingService.downloadsSupported,
        _ => false,
      };

  static String _label(String id) => switch (id) {
        'Home' => 'Home',
        'search' => 'Search',
        'multiview' => 'Multiview',
        'sports' => AppConstants.sportsTabName,
        'TV' => 'TV',
        'ondemand' => 'On Demand',
        'hub' => 'Media Hub',
        'music' => 'V-Musik',
        'recordings' => RecordingService.supported ? 'Recordings' : 'Downloads',
        _ => id,
      };

  // ----------------------------------------------------------------- text

  @override
  Future<bool> text(String field, String value, {required bool submit}) async {
    final ok = RemoteFields.type(field, value, submit: submit);
    if (ok) PlayOnTv.instance.remoteChanged();
    return ok;
  }

  // ----------------------------------------------------------------- state

  @override
  RemoteState state() {
    return RemoteState(
      now: _now(),
      section: RemoteButtons.instance.player != null
          ? 'player'
          : GuideKey.remoteSection(),
      tabs: [
        for (final id in prefs.tabOrder)
          if (_shown(id)) RemoteTab(id, _label(id)),
        for (final id in prefs.moreTabs)
          if (_shown(id)) RemoteTab(id, _label(id), inMore: true),
      ],
      field: RemoteFields.focused(),
      muted: _muted,
      profile: profileName(),
      ready: PlayOnTv.instance.ready?.call() ?? true,
    );
  }

  RemoteNow? _now() {
    final c = playback.liveChannel;
    final controller = playback.controller;
    if (c != null) {
      final value = controller?.value;
      final paused = value != null && value.isInitialized && !value.isPlaying;
      final logo = c.logoUrl ?? '';
      if (c.isLive) {
        final programme = epg.getCurrentProgram(c.epgId);
        return RemoteNow(
          kind: playback.catchup != null ? 'catchup' : 'live',
          title: c.name,
          subtitle: programme?.title ?? '',
          logo: logo,
          startMs: programme?.start.millisecondsSinceEpoch ?? 0,
          endMs: programme?.stop.millisecondsSinceEpoch ?? 0,
          paused: paused,
        );
      }
      final playing = playback.currentChannel ?? c;
      return RemoteNow(
        kind: 'movie',
        title: playing.name,
        logo: playing.logoUrl ?? logo,
        positionMs: value != null && value.isInitialized
            ? value.position.inMilliseconds
            : 0,
        durationMs: value != null && value.isInitialized
            ? value.duration.inMilliseconds
            : 0,
        paused: paused,
      );
    }
    final music = MusicPlayer.instance;
    final track = music.current;
    if (music.active && track != null) {
      return RemoteNow(
        kind: 'music',
        title: track.title,
        subtitle: track.artistLine,
        logo: track.thumbnailAt(240) ?? track.thumbnail ?? '',
        positionMs: music.position.inMilliseconds,
        durationMs: track.duration?.inMilliseconds ?? 0,
        paused: !music.playing,
      );
    }
    return null;
  }

  // -------------------------------------------------------------- sessions

  @override
  void sessionsChanged(int open, {String? phone}) {
    if (phone != null) {
      TopNotice.show(tr('Remote: {phone}', {'phone': phone}),
          duration: const Duration(seconds: 2));
    }
    unawaited(_lowLatency(open > 0));
    if (open > 0 && !_listening) {
      _listening = true;
      FocusManager.instance.addListener(_focusChanged);
      playback.addListener(_playbackChanged);
      prefs.addListener(_prefsChanged);
    } else if (open == 0 && _listening) {
      _listening = false;
      FocusManager.instance.removeListener(_focusChanged);
      playback.removeListener(_playbackChanged);
      prefs.removeListener(_prefsChanged);
    }
  }

  /// A text field taking or losing focus: the phone's text box follows at
  /// once (the 1 s look would show it late).
  String? _lastField;
  void _focusChanged() {
    final id = RemoteFields.focused()?.id;
    if (id == _lastField) return;
    _lastField = id;
    PlayOnTv.instance.remoteChanged();
  }

  void _prefsChanged() => PlayOnTv.instance.remoteChanged();

  bool _lowLatencyOn = false;
  Future<void> _lowLatency(bool on) async {
    if (_lowLatencyOn == on) return;
    _lowLatencyOn = on;
    try {
      await _channel.invokeMethod<void>('lowLatency', {'on': on});
    } on MissingPluginException {
      // Not Android.
    }
  }
}
