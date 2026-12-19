// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

/// Hometivi: groups of the viewer's own playlists that show a league's
/// games (Settings > Sports Trak > Groups for a league). Providers often
/// have a group such as "LaLiga Hypermotion" whose channels carry the
/// games without any guide, so Sports Trak can't find them by itself. A
/// linked group's channels become the game's sources: first the ones whose
/// name mentions a team of the game, then the rest of the group as
/// "may show it".
library;

import 'dart:convert';

import '../models/channel.dart';
import '../models/sports.dart';
import 'sports_channel_matcher.dart';
import 'storage_service.dart';
import '../l10n/l10n.dart';

class LeagueGroups {
  LeagueGroups._();

  /// League id -> group titles (as the channels carry them), per viewer.
  static Map<String, List<String>> read(StorageService storage) {
    try {
      final raw = storage.getLeagueGroups();
      if (raw == null) return {};
      final map = jsonDecode(raw) as Map;
      return {
        for (final e in map.entries)
          if (e.value is List)
            e.key as String: (e.value as List).whereType<String>().toList(),
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(
      StorageService storage, Map<String, List<String>> groups) {
    groups.removeWhere((_, v) => v.isEmpty);
    return storage.setLeagueGroups(jsonEncode(groups));
  }

  /// Most group channels added to one game when none names its teams.
  static const _maxUnnamed = 12;

  /// The linked groups' channels for [game]: named after one of its teams
  /// first, then the others of those groups.
  static List<ChannelMatch> matchesFor(SportsGame game, List<Channel> live,
      Map<String, List<String>> groups) {
    final titles = groups[game.league.id];
    if (titles == null || titles.isEmpty) return const [];
    final wanted = titles.toSet();
    final words = [..._teamWords(game.home), ..._teamWords(game.away)];
    final named = <ChannelMatch>[];
    final others = <ChannelMatch>[];
    for (final c in live) {
      if (!wanted.contains(c.group)) continue;
      final name = fold(c.name);
      if (words.any(name.contains)) {
        named.add(ChannelMatch(c, MatchReason.pick, 960,
            detail: tr('Named after a team, in your group {group}',
                {'group': c.group}),
            gameEvidence: true));
      } else if (others.length < _maxUnnamed) {
        others.add(ChannelMatch(c, MatchReason.pick, 900,
            detail: tr('May show it: your group {group}', {'group': c.group})));
      }
    }
    return [...named, ...others];
  }

  /// A team's names to look for in channel names: its full name, nickname
  /// and the longer words of the full name ("Racing Santander" ->
  /// "racing santander", "santander", "racing").
  static List<String> _teamWords(SportsTeam team) {
    const common = {
      'club', 'real', 'city', 'united', 'sporting', 'deportivo', 'athletic',
      'atletico', 'union', 'calcio', 'sport', 'olympique', 'football',
    };
    final out = <String>{
      fold(team.name),
      fold(team.shortName),
      for (final w in fold(team.name).split(' '))
        if (w.length >= 5 && !common.contains(w)) w,
    }..removeWhere((w) => w.length < 4);
    return out.toList();
  }

  /// Lower case, Latin accents off, single spaces.
  static String fold(String s) {
    const from = 'áàâäãåçéèêëíìîïñóòôöõúùûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? (RegExp(r'[a-z0-9]').hasMatch(ch) ? ch : ' ') : to[i]);
    }
    return b.toString().replaceAll(RegExp(r' +'), ' ').trim();
  }
}
