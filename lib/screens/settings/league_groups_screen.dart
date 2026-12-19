// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/sports.dart';
import '../../services/league_groups.dart';
import '../../services/multiview_sports.dart';
import '../../services/playlist_manager.dart';
import '../../services/storage_service.dart';
import '../../widgets/settings_scaffold.dart';
import '../../widgets/tv_menu_tile.dart';
import '../../widgets/tv_text_field_gate.dart';

/// Hometivi: Settings > Sports Trak > Groups for a league. Each of the
/// viewer's leagues can take groups of their playlists that show its games
/// (a provider's "LaLiga Hypermotion" group with no guide): Sports Trak
/// then offers those channels for the league's games ([LeagueGroups]).
class LeagueGroupsScreen extends StatefulWidget {
  const LeagueGroupsScreen({super.key});

  @override
  State<LeagueGroupsScreen> createState() => _LeagueGroupsScreenState();
}

class _LeagueGroupsScreenState extends State<LeagueGroupsScreen> {
  late final StorageService _storage;
  late Map<String, List<String>> _groups;
  late final List<SportsLeague> _leagues;

  @override
  void initState() {
    super.initState();
    _storage = context.read<StorageService>();
    _groups = LeagueGroups.read(_storage);
    final mine = MultiviewSports.leagues(_storage);
    final ids = {for (final l in mine) l.id};
    _leagues = [
      ...mine,
      // A league linked before and since taken out of Sports Trak.
      for (final id in _groups.keys)
        if (!ids.contains(id))
          if (sportsLeagueById(id) case final l?) l,
    ];
  }

  Future<void> _pick(SportsLeague league) async {
    final picked = await Navigator.of(context).push<List<String>>(
        MaterialPageRoute(
            builder: (_) => _GroupPicker(
                league: league,
                selected: _groups[league.id] ?? const [])));
    if (picked == null || !mounted) return;
    setState(() => _groups[league.id] = picked);
    await LeagueGroups.save(_storage, {..._groups});
  }

  @override
  Widget build(BuildContext context) => SettingsScaffold(
        title: tr('Groups for a league'),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(tr(
                'Pick groups of your playlists that show a league\'s games, like "LaLiga Hypermotion" for LaLiga 2. Sports Trak then offers their channels for that league\'s games, even with no TV guide: first the ones named after a team, then the rest of the group.')),
            const SizedBox(height: 16),
            if (_leagues.isEmpty)
              Text(tr('Add leagues in Sports Trak first.'))
            else
              for (final (i, league) in _leagues.indexed)
                TvMenuTile(
                  key: ValueKey('league-${league.id}'),
                  autofocus: i == 0,
                  leading: SizedBox(
                    width: 32,
                    height: 32,
                    child: Image.network(league.logoUrl,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.sports_soccer)),
                  ),
                  title: league.name,
                  subtitle: (_groups[league.id] ?? const []).isEmpty
                      ? tr('No groups')
                      : _groups[league.id]!.join(' · '),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _pick(league),
                ),
          ],
        ),
      );
}

/// Ticks the playlist groups for one league; Back keeps the ticks.
class _GroupPicker extends StatefulWidget {
  const _GroupPicker({required this.league, required this.selected});
  final SportsLeague league;
  final List<String> selected;

  @override
  State<_GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends State<_GroupPicker> {
  late final Set<String> _ticked = {...widget.selected};
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'league group search');
  late final List<(String, int)> _all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    final counts = <String, int>{};
    for (final c in context.read<PlaylistManager>().sportsChannels()) {
      if (c.group.trim().isEmpty) continue;
      counts[c.group] = (counts[c.group] ?? 0) + 1;
    }
    // Ticked groups first, then by name.
    _all = counts.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) {
        final ta = _ticked.contains(a.$1), tb = _ticked.contains(b.$1);
        if (ta != tb) return ta ? -1 : 1;
        return a.$1.toLowerCase().compareTo(b.$1.toLowerCase());
      });
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = LeagueGroups.fold(_query);
    final shown = q.isEmpty
        ? _all
        : _all.where((g) => LeagueGroups.fold(g.$1).contains(q)).toList();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_ticked.toList());
      },
      child: SettingsScaffold(
        title: widget.league.name,
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TvTextFieldGate(
                focusNode: _searchFocus,
                builder: (context, readOnly) => TextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  readOnly: readOnly,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => setState(() => _query = v),
                  onSubmitted: (_) => FocusScope.of(context).nextFocus(),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: tr('Search groups'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                  tr('{n} picked · Back saves', {'n': _ticked.length})),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(tr('No groups match.')))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final (title, count) = shown[i];
                        final on = _ticked.contains(title);
                        return TvMenuTile(
                          key: ValueKey('group-$title'),
                          autofocus: i == 0 && _query.isEmpty,
                          icon: on
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          title: title,
                          subtitle: tr('{n} channels', {'n': count}),
                          onTap: () => setState(() =>
                              on ? _ticked.remove(title) : _ticked.add(title)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
