// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/channel.dart';
import '../models/sports.dart';
import 'epg_service.dart';
import 'multiview_sports.dart';
import 'playlist_manager.dart';
import 'sports_channel_library.dart';
import 'sports_channel_matcher.dart';
import 'sports_service.dart';
import 'storage_service.dart';

/// The game a guide programme shows, as Sports Trak knows it: the drawn
/// game poster ([GamePoster]) of the preview box and the recording cards
/// (.r.o.m.a.n., Discord: "Posters for Sporting Events in the TV Guide").
///
/// No matcher of its own: the games of the programme's day from Sports
/// Trak's own feed (SportsService's cache), those starting inside the
/// programme (or up to 30 min before it), matched like Sports Trak's cards
/// (the shared [SportsChannelMatcher], its cached guide index, added
/// sources merged) and [gameOnChannel] for the channel. Nothing with
/// Sports Trak off ([MultiviewSports.leagues] is empty then), nothing for
/// a programme more than 12 h past or 3 days ahead (the days Sports Trak
/// itself loads).
///
/// Asked only where a programme's picture shows, never per guide row: a
/// request waits [settle] (the remote moving on along the guide drops it),
/// one lookup runs at a time and the newest request wins. Answers, a miss
/// included, are kept per channel + programme start ([_kept]); a live or
/// about-to-start game is looked up again after a minute (its score).
class GuideGames extends ChangeNotifier {
  GuideGames();

  static final instance = GuideGames();

  static const settle = Duration(milliseconds: 350);
  static const _kept = 64;

  final Map<String, ({SportsGame? game, DateTime at})> _known = {};
  _Want? _next;
  Timer? _timer;
  bool _running = false;

  /// Tests: answers [find] instead of the matcher.
  @visibleForTesting
  static Future<SportsGame?> Function(
      Channel channel, DateTime start, DateTime stop)? debugFind;

  static String keyOf(String channelId, DateTime start) =>
      '$channelId|${start.millisecondsSinceEpoch}';

  /// The game known for [channelId]'s programme at [start]; null = none or
  /// not looked up yet.
  SportsGame? peek(String channelId, DateTime start) =>
      _known[keyOf(channelId, start)]?.game;

  /// Asks for [channel]'s programme [start]-[stop] (after [settle]) unless
  /// a fresh answer is kept.
  void want(
    Channel channel,
    DateTime start,
    DateTime stop, {
    required StorageService storage,
    required PlaylistManager playlist,
    required EpgService epg,
  }) {
    if (!channel.isLive) return;
    final key = keyOf(channel.id, start);
    final last = _known[key];
    if (last != null && !_stale(last.game, last.at)) return;
    if (_next?.key == key) return;
    _next = _Want(key, channel, start, stop, storage, playlist, epg);
    _timer?.cancel();
    _timer = Timer(settle, _run);
  }

  static bool _stale(SportsGame? game, DateTime at) {
    final age = DateTime.now().difference(at);
    if (game != null && game.state != GameState.post) {
      return age >= const Duration(minutes: 1);
    }
    return age >= const Duration(minutes: 15);
  }

  Future<void> _run() async {
    if (_running) return;
    final w = _next;
    if (w == null) return;
    _next = null;
    _running = true;
    try {
      final game = await (debugFind?.call(w.channel, w.start, w.stop) ??
          find(w.channel, w.start, w.stop,
              storage: w.storage, playlist: w.playlist, epg: w.epg));
      final before = _known.remove(w.key);
      _known[w.key] = (game: game, at: DateTime.now());
      while (_known.length > _kept) {
        _known.remove(_known.keys.first);
      }
      if (before?.game != game) notifyListeners();
    } catch (e) {
      debugPrint('GuideGames: ${w.channel.name}: lookup failed: $e');
    } finally {
      _running = false;
      if (_next != null) _timer = Timer(Duration.zero, _run);
    }
  }

  /// The games whose start lies in [start] - 30 min .. [stop]: the ones a
  /// programme can be showing.
  static List<SportsGame> during(
          Iterable<SportsGame> games, DateTime start, DateTime stop) =>
      [
        for (final g in games)
          if (!g.start.isBefore(start.subtract(const Duration(minutes: 30))) &&
              g.start.isBefore(stop))
            g,
      ];

  /// The game [channel] shows from [start] to [stop], or null.
  static Future<SportsGame?> find(
    Channel channel,
    DateTime start,
    DateTime stop, {
    required StorageService storage,
    required PlaylistManager playlist,
    required EpgService epg,
  }) async {
    final now = DateTime.now();
    if (start.isBefore(now.subtract(const Duration(hours: 12))) ||
        start.isAfter(now.add(const Duration(days: 3)))) {
      return null;
    }
    final leagues = MultiviewSports.leagues(storage);
    if (leagues.isEmpty) return null;
    final games =
        await SportsService.instance.gamesForDay(leagues, start.toLocal());
    final near = during(games, start, stop);
    if (near.isEmpty) return null;
    final matcher = SportsChannelMatcher.shared(epg);
    await playlist.ensureLiveChannelsLoaded();
    final channels = playlist.sportsChannels();
    await matcher.prepare(channels, hidden: playlist.sportsHiddenChannels());
    final picks = SportsChannelPicks.load(storage);
    final matches = await matcher.matchDay(near, picks);
    SportsChannelLists(storage)
        .mergeAddedSources(near, matches, channels, picks);
    return gameOnChannel(channel, near, matches)?.game;
  }

  @visibleForTesting
  void debugSet(String channelId, DateTime start, SportsGame? game) {
    _known[keyOf(channelId, start)] = (game: game, at: DateTime.now());
    notifyListeners();
  }

  @visibleForTesting
  void debugReset() {
    _known.clear();
    _next = null;
    _timer?.cancel();
    _running = false;
  }
}

class _Want {
  _Want(this.key, this.channel, this.start, this.stop, this.storage,
      this.playlist, this.epg);
  final String key;
  final Channel channel;
  final DateTime start, stop;
  final StorageService storage;
  final PlaylistManager playlist;
  final EpgService epg;
}
