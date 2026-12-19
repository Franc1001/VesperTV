// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../services/app_preferences.dart';
import '../../../services/playlist_manager.dart';
import '../../../utils/desktop_platform.dart';
import '../../settings/add_playlist_screen.dart';
import '../walkthrough_card.dart';
import '../walkthrough_coach.dart';
import '../walkthrough_step.dart';

/// Answers key: the id of the playlist added in the walkthrough (the groups
/// page opens Group Management on it).
const walkthroughPlaylistId = 'playlistId';

/// Answers key: true = that playlist's groups were picked while it was added
/// (Choose Groups First / Choose on your phone): no groups pages.
const walkthroughGroupsChosen = 'groupsChosen';

/// What a playlist is, then Add Playlist itself with a coach line. Goes on
/// by itself once a playlist was saved and loaded (Add Playlist goes back
/// here when it's done); with playlists already there (Settings > Help >
/// Setup walkthrough) it offers Next or Add another playlist.
class PlaylistStep extends WalkthroughStep {
  const PlaylistStep({this.addRoute});

  /// Add Playlist's route (tests give their own).
  final Route<void> Function()? addRoute;

  @override
  String get id => 'playlist';

  @override
  String get section => 'playlist';

  @override
  Widget build(BuildContext context, WalkthroughHost host) =>
      _PlaylistPage(host: host, addRoute: addRoute);
}

class _PlaylistPage extends StatefulWidget {
  const _PlaylistPage({required this.host, this.addRoute});
  final WalkthroughHost host;
  final Route<void> Function()? addRoute;

  @override
  State<_PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<_PlaylistPage> {
  /// Came back from Add Playlist without a new playlist.
  bool _noneAdded = false;
  bool _open = false;

  List<String> _ids() =>
      context.read<PlaylistManager?>()?.profiles.map((p) => p.id).toList() ??
      const [];

  /// The coach line over Add Playlist.
  String _coach() {
    final remote = (context.read<AppPreferences?>()?.isTelevision ?? false) ||
        isDesktopTarget;
    return remote
        ? withWalkthroughLanHint(tr(
            'Pick what your provider gave you: Xtream Codes (server, username, password), an M3U URL or a File. From phone lets you type it all on your phone.'))
        : tr(
            'Pick what your provider gave you: Xtream Codes (server, username, password), an M3U URL or a File.');
  }

  Future<void> _add() async {
    if (_open) return;
    _open = true;
    final before = _ids().toSet();
    await widget.host.openScreen<void>(
        widget.addRoute?.call() ??
            MaterialPageRoute<void>(builder: (_) => const AddPlaylistScreen()),
        coach: _coach());
    _open = false;
    if (!mounted) return;
    final added = _ids().where((id) => !before.contains(id)).toList();
    if (added.isEmpty) {
      setState(() => _noneAdded = true);
      return;
    }
    widget.host.answers[walkthroughPlaylistId] = added.last;
    widget.host.answers[walkthroughGroupsChosen] =
        AddPlaylistScreen.groupsChosenFirst.contains(added.last);
    widget.host.next();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<PlaylistManager?>();
    final count = _ids().length;
    final host = widget.host;
    return WalkthroughCard(
      picture: Icon(Icons.playlist_add,
          size: 64, color: Theme.of(context).colorScheme.primary),
      title: tr('Add your playlist'),
      body: tr(
          'A playlist is what your TV provider gave you: an Xtream login (server, username and password), an M3U link, or a file. Hometivi comes with no channels of its own: everything you watch comes from your playlist.'),
      actions: count > 0
          ? [
              WalkthroughAction(tr('Next'), host.next, primary: true),
              WalkthroughAction(tr('Add another playlist'), _add),
              WalkthroughAction(tr('Back'), host.back),
            ]
          : [
              WalkthroughAction(tr('Add a playlist'), _add, primary: true),
              WalkthroughAction(tr('Skip this part'), host.skipSection),
              WalkthroughAction(tr('Back'), host.back),
            ],
      child: count > 0 || _noneAdded
          ? Text(
              count > 0
                  ? (count == 1
                      ? tr('You already have 1 playlist.')
                      : tr('You already have {n} playlists.', {'n': '$count'}))
                  : tr(
                      'No playlist was added. Try again, or skip this part and add one later in Settings > Playlist Manager.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: count > 0
                      ? Colors.white
                      : Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600),
            )
          : null,
    );
  }
}
