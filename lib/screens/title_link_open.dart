// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/archive_models.dart';
import '../services/app_preferences.dart';
import '../services/archive_service.dart';
import '../services/playlist_manager.dart';
import '../services/storage_service.dart';
import '../services/title_link.dart';
import '../widgets/top_notice_overlay.dart';
import 'archive_detail_screen.dart';
import 'archive_playback.dart';
import 'movie_detail_screen.dart';
import 'series_detail_screen.dart';

/// Opens a [TitleLink]'s page for the viewer in use: Media Hub's (an add-on
/// plays IMDb titles; its Sources list the playlists' copies as well), else
/// the playlist's own movie / show with that TMDB id, else a notice. Hidden
/// categories, PIN-locked groups and a kids profile's limits apply as for a
/// launcher card (PlaylistManager.launcherMovie / launcherShow; no Media Hub
/// on a kids profile).
Future<void> openTitleLink(NavigatorState nav, TitleLink link) async {
  nav.popUntil((r) => r.isFirst);
  final context = nav.context;
  final archive = context.read<ArchiveService>();
  final playlist = context.read<PlaylistManager>();
  final prefs = context.read<AppPreferences>();
  final tmdbKey = context.read<StorageService>().getTmdbApiKey() ?? '';
  var imdb = link.imdb;
  if (imdb == null && link.tmdb != null && tmdbKey.isNotEmpty) {
    imdb = await imdbOfTmdb(link, tmdbKey);
  }
  if (!context.mounted) return;
  if (imdb != null && !prefs.hideArchive && !playlist.activeViewerRestricted) {
    final source = hubSourceFor(archive.enabledSources, link.type);
    if (source != null) {
      ArchiveMeta? meta;
      try {
        meta = await archive.meta(
            source, ArchiveMeta(id: imdb, type: link.type, name: ''));
      } catch (e) {
        debugPrint('TitleLink: Media Hub details failed ($e)');
      }
      if (!context.mounted) return;
      if (meta != null && meta.name.trim().isNotEmpty) {
        debugPrint('TitleLink: ${link.describe()} -> Media Hub page');
        if (link.type == ArchiveType.series) {
          await openArchiveSeries(context, source, meta);
        } else {
          await nav.push(MaterialPageRoute(
              builder: (_) =>
                  ArchiveDetailScreen(source: source, preview: meta!)));
        }
        return;
      }
    }
  }
  final tmdb = link.tmdb;
  if (tmdb != null) {
    if (link.type == ArchiveType.movie) {
      final movie = await playlist.movieByTmdb(tmdb);
      if (movie != null && nav.mounted) {
        debugPrint('TitleLink: ${link.describe()} -> playlist movie page');
        await nav.push(MaterialPageRoute(
            builder: (_) => MovieDetailScreen(channel: movie)));
        return;
      }
    } else {
      final show = await playlist.showByTmdb(tmdb);
      if (show != null && nav.mounted) {
        debugPrint('TitleLink: ${link.describe()} -> playlist show page');
        await nav.push(MaterialPageRoute(
            builder: (_) => SeriesDetailScreen(series: show)));
        return;
      }
    }
  }
  debugPrint('TitleLink: ${link.describe()} -> not found for this viewer');
  TopNotice.show(tr('Title not found for this link'));
}

/// The Media Hub source a link's IMDb title opens under: an add-on that
/// plays IMDb titles (stream-only first, it borrows Cinemeta's pages), else
/// a Trakt / Simkl or list-only source when something can play its titles.
/// Never a source under Other. Null = no Media Hub path.
@visibleForTesting
ArchiveSource? hubSourceFor(List<ArchiveSource> enabled, ArchiveType type) {
  final shown = [
    for (final s in enabled)
      if (!s.underOther) s
  ];
  final plays =
      shown.any((s) => s.streamOnly || s.supportsImdb('stream', type.wire));
  if (!plays) return null;
  // A stream-only add-on that plays this type first (a movies-only one was
  // picked for a show link: El Capitain's review), then any stream-only.
  for (final s in shown) {
    if (s.streamOnly && s.supportsImdb('stream', type.wire)) return s;
  }
  for (final s in shown) {
    if (s.streamOnly) return s;
  }
  for (final s in shown) {
    if (s.tracker != null || s.listOnly) return s;
  }
  for (final s in shown) {
    if (s.supportsImdb('stream', type.wire)) return s;
  }
  return null;
}

/// TMDB's IMDb id for [link]'s TMDB id (the viewer's own key), or null.
Future<String?> imdbOfTmdb(TitleLink link, String key,
    {http.Client? client}) async {
  final kind = link.type == ArchiveType.series ? 'tv' : 'movie';
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(Uri.https('api.themoviedb.org',
            '/3/$kind/${link.tmdb}/external_ids', {'api_key': key}))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final id = (jsonDecode(r.body) as Map?)?['imdb_id'];
    return id is String && RegExp(r'^tt\d+$').hasMatch(id) ? id : null;
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}
