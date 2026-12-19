part of 'vesper_tools.dart';

// What the viewer watched, for AI apps (a user's AI keeps a watch list and
// read Trakt through a browser to follow it, 2026-12-10): progress of the
// watch list's titles, a show's episodes with their watched mark and
// resume point (playlist shows and Media Hub), recently finished titles
// (this TV, Trakt / Simkl), the Continue Watching rows, and marking a movie
// or an episode watched / unwatched like hold OK on an episode does.
// Everything is the profile in use's own data.

/// One episode of a show as the watched tool sees it: a playlist episode
/// or a Media Hub one, by the id its position is saved under.
class ShowEpisode {
  ShowEpisode({
    required this.id,
    required this.show,
    required this.season,
    required this.episode,
    this.title,
    this.airDate,
    this.durationSeconds = 0,
    this.tracked,
  });

  /// The channel id its position is saved under.
  final String id;
  final String show;
  final int season;
  final int episode;
  final String? title;

  /// Null = not said (counted as aired).
  final DateTime? airDate;
  final int durationSeconds;

  /// For Trakt / Simkl (null = the show has no id they know).
  final TrackedItem? tracked;

  bool get aired => airDate == null || !airDate!.isAfter(DateTime.now());
  String get code => 'S${season.toString().padLeft(2, '0')}'
      'E${episode.toString().padLeft(2, '0')}';
  String get key => 'ep:$id';
}

/// A show's episodes, oldest first.
class _ShowEpisodes {
  _ShowEpisodes(this.title, this.episodes, {this.hub = false});
  final String title;
  final List<ShowEpisode> episodes;
  final bool hub;
}

/// The date the watched tool says (local time, to the minute).
String _when(DateTime t) => '${_day(t)} ${_clock(t)}';

/// "2026-12-08", never "today": a history read later stays right.
String _date(DateTime t) {
  final l = t.toLocal();
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-'
      '${l.day.toString().padLeft(2, '0')}';
}

int? _minutes(int ms) => ms <= 0 ? null : (ms / 60000).round();

/// Watched fraction as a percent (null = never played here).
int? _percentOf(StorageService storage, String id) {
  final f = storage.getWatchedFraction(id);
  return f == null ? null : (f * 100).round();
}

/// When [ids] last started playing here (null = not known).
DateTime? _lastPlayed(StorageService storage, Iterable<String> ids) {
  final at = storage.getPlayedAt();
  int? best;
  for (final id in ids) {
    final t = at[id];
    if (t != null && (best == null || t > best)) best = t;
  }
  return best == null ? null : DateTime.fromMillisecondsSinceEpoch(best);
}

/// The newest Trakt / Simkl watch of [title] (an episode when [episodes]).
TrackerWatched? _trackerLast(TrackerHistory? h, String title,
    {bool episodes = false}) {
  if (h == null) return null;
  final want = TitleSearch.fold(title);
  for (final w in h.watchedLog) {
    if (w.isEpisode == episodes && TitleSearch.fold(w.title) == want) return w;
  }
  return null;
}

ArchiveSource? _hubSource(VesperToolbox box, HubTitle title) {
  for (final s in box.archive?.enabledSources ?? const <ArchiveSource>[]) {
    if (s.manifestUrl == title.sourceUrl) return s;
  }
  return null;
}

/// A playlist show's episodes (get_series_info, or an M3U show's lines),
/// with Trakt / Simkl marks filled in first, like the show page does.
Future<_ShowEpisodes> _iptvEpisodes(
    VesperToolbox box, XtreamSeries series) async {
  final result = await box.playlist.loadSeriesEpisodes(series);
  final seasons = result.episodes.keys.toList()..sort();
  final tmdb = (series.tmdbId ?? '').isEmpty ? null : series.tmdbId;
  final out = <ShowEpisode>[];
  for (final s in seasons) {
    final list = result.episodes[s]!;
    for (final (i, c) in list.indexed) {
      final d = result.details?.episodes[c.id];
      final code =
          RegExp(r'S(\d+)\s*E(\d+)', caseSensitive: false).firstMatch(c.name);
      final season = d?.season ?? s;
      final number = d?.episodeNumber ??
          (code == null ? i + 1 : int.parse(code.group(2)!));
      out.add(ShowEpisode(
        id: c.id,
        show: series.name,
        season: season,
        episode: number,
        title: (d?.title ?? '').isEmpty ? c.name : d!.title,
        airDate: DateTime.tryParse(d?.airDate ?? ''),
        durationSeconds: d?.durationSeconds ?? 0,
        tracked: tmdb == null
            ? null
            : TrackedItem.episode(null,
                tmdb: tmdb, season: season, episode: number),
      ));
    }
  }
  if (tmdb != null && out.isNotEmpty) {
    await TrackerSync.instance.applyToSeries(box.storage,
        tmdb: tmdb,
        episodes: {for (final e in out) e.id: (e.season, e.episode)});
  }
  return _ShowEpisodes(series.name, out);
}

/// A Media Hub show's episodes (its full details), same as above.
Future<_ShowEpisodes> _hubEpisodes(VesperToolbox box, HubTitle title) async {
  final hub = box.hub;
  final source = _hubSource(box, title);
  final full = hub == null || source == null ? null : await hub.details(title);
  if (full == null || source == null) {
    throw VesperToolError("This title's Media Hub source is not available.");
  }
  final meta = full.meta;
  final imdb = meta.imdb;
  final out = [
    for (final v in meta.videos)
      if (v.season > 0 && v.episode > 0)
        ShowEpisode(
          id: ArchiveService.channelId(source, v.id, episode: true),
          show: meta.name,
          season: v.season,
          episode: v.episode,
          title: v.title.isEmpty ? null : v.title,
          airDate: DateTime.tryParse(v.released ?? ''),
          tracked: imdb == null
              ? null
              : TrackedItem.episode(imdb, season: v.season, episode: v.episode),
        )
  ]..sort((a, b) => a.season != b.season
      ? a.season.compareTo(b.season)
      : a.episode.compareTo(b.episode));
  if (imdb != null && out.isNotEmpty) {
    await TrackerSync.instance.applyToSeries(box.storage,
        imdb: imdb,
        episodes: {for (final e in out) e.id: (e.season, e.episode)});
  }
  return _ShowEpisodes(meta.name, out, hub: true);
}

/// What the next episode is: the first not watched after the last one
/// watched (the show page's Next up), or null when it is all watched.
ShowEpisode? _nextUp(StorageService storage, List<ShowEpisode> episodes) {
  final last = episodes.lastIndexWhere((e) => storage.isFullyWatched(e.id));
  return episodes
      .skip(last + 1)
      .where((e) => !storage.isFullyWatched(e.id))
      .firstOrNull;
}

Map<String, Object?> _describeEpisode(
    VesperToolbox box, ShowEpisode e, StorageService storage) {
  final watched = storage.isFullyWatched(e.id);
  final fraction = storage.isResumeFraction(e.id);
  final position = storage.getLastPosition(e.id);
  final duration = storage.getLastDuration(e.id);
  return {
    'ref': box.refFor(e),
    'season': e.season,
    'episode': e.episode,
    if (e.title != null && e.title!.isNotEmpty) 'title': e.title,
    if (e.airDate != null) 'air_date': _date(e.airDate!),
    if (!e.aired) 'aired': false,
    'watched': watched,
    if (!watched && position > 0) ...{
      'percent': _percentOf(storage, e.id),
      // A Trakt / Simkl pause known only as a percent has no time.
      if (!fraction) 'position_min': _minutes(position),
    },
    if (!fraction && duration > 1) 'duration_min': _minutes(duration),
  };
}

/// A show's progress for the watch list: watched / aired, the next
/// episode, finished, last watched.
Map<String, Object?> _showProgress(
    VesperToolbox box, _ShowEpisodes show, TrackerHistory? trackers) {
  final storage = box.storage;
  final aired = show.episodes.where((e) => e.aired).toList();
  final watched = aired.where((e) => storage.isFullyWatched(e.id)).length;
  final next = _nextUp(storage, show.episodes);
  final last = _lastPlayed(storage, [for (final e in show.episodes) e.id]);
  final tracker =
      last == null ? _trackerLast(trackers, show.title, episodes: true) : null;
  return {
    'episodes_watched': watched,
    'episodes_aired': aired.length,
    'finished': aired.isNotEmpty && watched == aired.length,
    if (next != null)
      'next_episode': {
        'season': next.season,
        'episode': next.episode,
        if (next.title != null && next.title!.isNotEmpty) 'title': next.title,
        'aired': next.aired,
        if (next.airDate != null) 'air_date': _date(next.airDate!),
        if (_percentOf(storage, next.id) case final p? when p > 0) 'percent': p,
      },
    ..._lastWatched(last, tracker),
  };
}

Map<String, Object?> _lastWatched(DateTime? here, TrackerWatched? tracker) =>
    here != null
        ? {'last_watched': _when(here), 'last_watched_source': 'this TV'}
        : tracker != null
            ? {
                'last_watched': _when(tracker.at),
                'last_watched_source': tracker.service,
              }
            : {'last_watched': 'unknown'};

Map<String, Object?> _movieProgress(
    String id, String title, StorageService storage, TrackerHistory? trackers) {
  final last = _lastPlayed(storage, [id]);
  final tracker = last == null ? _trackerLast(trackers, title) : null;
  return {
    'percent': _percentOf(storage, id) ?? 0,
    'finished': storage.isFullyWatched(id),
    ..._lastWatched(last, tracker),
  };
}

/// The show a ref or a name points at: a playlist show, an M3U show (its
/// episode channel), or a Media Hub show.
Future<Object> _findShow(VesperToolbox box, Map<String, Object?> args) async {
  final ref = _str(args, 'ref');
  final name = _str(args, 'name');
  final item = ref.isEmpty ? null : box.lookup(ref);
  if (item is XtreamSeries) return item;
  if (item is HubTitle) {
    if (item.meta.type != ArchiveType.series) {
      throw VesperToolError('${item.meta.name} is a movie.');
    }
    return item;
  }
  if (item is ShowEpisode) {
    throw VesperToolError('That is an episode ref; give the show\'s ref.');
  }
  if (item is Channel && !item.isLive && item.seriesId != null) {
    return XtreamSeries(
        seriesId: item.seriesId!,
        playlistId: item.playlistId,
        name: item.seriesName ?? item.name,
        categoryId: '');
  }
  if (name.isEmpty) {
    throw VesperToolError('Give a show ref (search, media_hub search or '
        'watched watchlist) or its name.');
  }
  final source = _str(args, 'source');
  if (source != 'media_hub') {
    final found = (await box.findSeries(name, limit: 1)).firstOrNull;
    if (found != null) return found;
    final m3u = box.findM3uShows(name, limit: 1).firstOrNull;
    if (m3u != null && m3u.seriesId != null) {
      return XtreamSeries(
          seriesId: m3u.seriesId!,
          playlistId: m3u.playlistId,
          name: m3u.seriesName ?? m3u.name,
          categoryId: '');
    }
  }
  final hub = box.hub;
  if (source != 'iptv' && hub != null && !box.prefs.hideArchive) {
    final found = (await hub.search(name, type: ArchiveType.series, limit: 1))
        .firstOrNull;
    if (found != null) return found;
  }
  throw VesperToolError('No show called "$name" here.');
}

Future<_ShowEpisodes> _episodesOf(VesperToolbox box, Object show) =>
    show is HubTitle
        ? _hubEpisodes(box, show)
        : _iptvEpisodes(box, show as XtreamSeries);

/// The watch list with each title's progress.
Future<Map<String, Object?>> _watchedWatchlist(VesperToolbox box) async {
  final storage = box.storage;
  final trackers = await TrackerSync.instance.history();
  final items = WatchList.instance.load(storage).where((i) {
    final c = i.channel;
    final s = i.series;
    final playlistId = c?.playlistId ?? s?.playlistId;
    if (playlistId != null && box.playlist.isPlaylistOffForViewer(playlistId)) {
      return false;
    }
    return c == null || !box.playlist.isChannelLocked(c);
  }).toList();
  Future<Map<String, Object?>> one(WatchListItem i) async {
    final out = <String, Object?>{
      'ref': box.refFor((i.channel ?? i.series ?? i.hub)!),
      'title': i.title,
      'kind': i.isShow ? 'series' : 'movie',
      if (i.hub != null) 'source': 'Media Hub',
      if (i.isDone) 'done_on_list': true,
    };
    try {
      if (i.channel case final c? when !i.isShow) {
        if (box.restrictedViewer &&
            c.rawId.startsWith('xt_vod_') &&
            await box.playlist.visibleCatalogMovie(c.id) == null) {
          return const {};
        }
        out.addAll(_movieProgress(c.id, c.name, storage, trackers));
      } else if (i.hub case final h? when !i.isShow) {
        final source = _hubSource(box, h);
        if (source == null) {
          out['progress'] = 'unknown (its Media Hub source is not available)';
        } else {
          out.addAll(_movieProgress(
              ArchiveService.channelId(source, h.meta.id, episode: false),
              h.meta.name,
              storage,
              trackers));
        }
      } else {
        if (i.series case final s? when box.restrictedViewer) {
          if (await box.playlist.visibleCatalogShow(s.id) == null) {
            return const {};
          }
        }
        final Object show = i.hub ?? i.series!;
        final episodes =
            await _episodesOf(box, show).timeout(const Duration(seconds: 25));
        out.addAll(_showProgress(box, episodes, trackers));
      }
    } on VesperToolError catch (e) {
      out['progress'] = 'unknown (${e.message})';
    } catch (_) {
      out['progress'] = 'unknown (its episodes could not be loaded)';
    }
    return out;
  }

  // A few shows at a time: each one is a request to its provider.
  final results = List<Map<String, Object?>>.filled(items.length, const {});
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final at = next++;
      results[at] = await one(items[at]);
    }
  }

  await Future.wait([for (var i = 0; i < 4; i++) worker()]);
  return {
    'watchlist': [
      for (final r in results)
        if (r.isNotEmpty) r
    ],
    if (items.isEmpty) 'note': 'The watch list is empty.',
  };
}

/// Recently finished movies and episodes: this TV's, then Trakt / Simkl's.
Future<Map<String, Object?>> _watchedHistory(
    VesperToolbox box, Map<String, Object?> args) async {
  final storage = box.storage;
  final days = _int(args, 'days', 30, max: 365);
  final limit = _int(args, 'limit', 50, max: 200);
  final since = DateTime.now().subtract(Duration(days: days));
  final playedAt = storage.getPlayedAt();
  final out = <(DateTime?, Map<String, Object?>)>[];
  final seen = <String>{};
  final keys = <String>{};
  String key(String title, int? season, int? episode) =>
      '${TitleSearch.fold(title)}|${season ?? ''}:${episode ?? ''}';

  void add(String id, String title, String where,
      {int? season, int? episode, String? episodeTitle, Object? ref}) {
    if (!seen.add(id) || !storage.isFullyWatched(id)) return;
    final at = playedAt[id];
    final when = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
    if (when != null && when.isBefore(since)) return;
    keys.add(key(title, season, episode));
    out.add((
      when,
      {
        if (ref != null) 'ref': box.refFor(ref),
        'title': title,
        if (season != null) ...{'season': season, 'episode': episode},
        if (episodeTitle != null && episodeTitle.isNotEmpty)
          'episode_title': episodeTitle,
        'kind': season != null ? 'episode' : 'movie',
        'date': when == null ? 'unknown' : _when(when),
        'source': 'this TV',
        'from': where,
      }
    ));
  }

  // This TV: the viewer's last plays (playlists and Media Hub).
  for (final c in box.playback.recentlyPlayed) {
    if (c.isLive || c.transientPlayback) continue;
    final hub = c.playlistId == ArchiveService.playlistId;
    final code =
        RegExp(r'^S(\d+)E(\d+)(?: - (.*))?$').firstMatch(c.name.trim());
    final episode = c.seriesId != null || code != null;
    final show = c.seriesName ?? (hub ? c.group : null) ?? c.name;
    add(c.id, episode ? show : c.name, hub ? 'Media Hub' : 'playlist',
        season: code == null ? null : int.parse(code.group(1)!),
        episode: code == null ? null : int.parse(code.group(2)!),
        episodeTitle:
            code?.group(3) ?? (episode && code == null ? c.name : null),
        ref: hub ? null : c);
  }
  // Media Hub's own history keeps its shows' episodes (more than the
  // last plays above).
  final archive = box.archive;
  if (archive != null) {
    for (final t in archive.recentlyWatched()) {
      if (t.meta.type != ArchiveType.series) {
        add(ArchiveService.channelId(t.source, t.meta.id, episode: false),
            t.meta.name, 'Media Hub',
            ref: HubTitle(t.source.manifestUrl, t.meta));
        continue;
      }
      for (final v in t.meta.videos) {
        add(ArchiveService.channelId(t.source, v.id, episode: true),
            t.meta.name, 'Media Hub',
            season: v.season, episode: v.episode, episodeTitle: v.title);
      }
    }
  }
  // Trakt / Simkl: what the accounts say was watched (another device or
  // app too), unless this TV already listed it.
  final trackers = await TrackerSync.instance.history();
  for (final w in trackers?.watchedLog ?? const <TrackerWatched>[]) {
    if (w.at.isBefore(since)) break;
    if (!keys.add(key(w.title, w.season, w.episode))) continue;
    out.add((
      w.at,
      {
        'title': w.title,
        if (w.year != null) 'year': w.year,
        if (w.isEpisode) ...{'season': w.season, 'episode': w.episode},
        'kind': w.isEpisode ? 'episode' : 'movie',
        'date': _when(w.at),
        'source': w.service,
      }
    ));
  }
  out.sort((a, b) => a.$1 == null
      ? (b.$1 == null ? 0 : 1)
      : b.$1 == null
          ? -1
          : b.$1!.compareTo(a.$1!));
  return {
    'days': days,
    'history': [for (final e in out.take(limit)) e.$2],
    'note': 'this TV: date = when its last play started here; unknown = '
        'played before Hometivi kept dates. '
        '${trackers == null ? 'No Trakt / Simkl account on this profile.' : 'Trakt / Simkl: their watched date.'}',
  };
}

Map<String, Object?> _describeContinue(VesperToolbox box, ContinueEntry e) {
  final storage = box.storage;
  final c = e.channel;
  final hub = e.hub;
  return {
    'title': e.title,
    if (c != null) 'ref': box.refFor(c),
    if (hub != null)
      'ref': box.refFor(HubTitle(hub.source.manifestUrl, hub.meta)),
    'kind': switch (e.kind) {
      ContinueKind.episode => 'series',
      ContinueKind.movie || ContinueKind.trackerMovie => 'movie',
      ContinueKind.hub =>
        hub!.meta.type == ArchiveType.series ? 'series' : 'movie',
      ContinueKind.notice => 'series',
    },
    if (e.kind == ContinueKind.episode && !e.finished) 'episode': c!.name,
    if (hub?.episode case final v?) 'episode': _episodeLabel(v),
    if (e.finished) 'episode_finished': c!.name,
    if (e.nextCode != null) 'next_episode': e.nextCode,
    if (e.progress != null) 'percent': (e.progress! * 100).round(),
    if (c != null &&
        !e.finished &&
        storage.getLastPosition(c.id) > 0 &&
        !storage.isResumeFraction(c.id))
      'position_min': _minutes(storage.getLastPosition(c.id)),
    if (e.notice != null) 'new_episode': e.notice!.code,
    if (e.airs != null) 'next_airs': _date(e.airs!),
    if (e.kind == ContinueKind.trackerMovie)
      'source': 'paused on Trakt / Simkl',
    if (hub != null) 'source': 'Media Hub · ${hub.source.name}',
  };
}

/// Marks a movie or an episode watched / unwatched: this TV's mark (the
/// show page's hold OK) and the same on Trakt / Simkl.
Future<Map<String, Object?>> _watchedMark(
    VesperToolbox box, Map<String, Object?> args, VesperCaller caller) async {
  final storage = box.storage;
  final watched = args['watched'] != false;
  final ref = _str(args, 'ref');
  final name = _str(args, 'name');
  final hasEpisode = args['season'] != null && args['episode'] != null;
  var item = ref.isEmpty ? null : box.lookup(ref);
  String id;
  String label;
  int durationSeconds = 0;
  TrackedItem? tracked;

  if (item == null && !hasEpisode && name.isNotEmpty) {
    if (_str(args, 'source') != 'media_hub') {
      item = (await box.findMovies(name, limit: 1)).firstOrNull;
    }
    if (item == null &&
        _str(args, 'source') != 'iptv' &&
        box.hub != null &&
        !box.prefs.hideArchive) {
      item = (await box.hub!.search(name, type: ArchiveType.movie, limit: 1))
          .firstOrNull;
    }
    if (item == null) {
      throw VesperToolError('No movie called "$name". For an episode give '
          'the show with season and episode.');
    }
  }
  final isShow = item is XtreamSeries ||
      (item is HubTitle && item.meta.type == ArchiveType.series) ||
      (item == null && hasEpisode);
  if (isShow) {
    if (!hasEpisode) {
      throw VesperToolError('Which episode? Give season and episode.');
    }
    final show = await _findShow(box, args);
    final episodes = await _episodesOf(box, show);
    final season = _int(args, 'season', 1, min: 0, max: 200);
    final number = _int(args, 'episode', 1, min: 0, max: 5000);
    item = episodes.episodes
        .where((e) => e.season == season && e.episode == number)
        .firstOrNull;
    if (item == null) {
      throw VesperToolError('${episodes.title} has no season $season '
          'episode $number here (the episodes action lists them).');
    }
  }
  switch (item) {
    case ShowEpisode e:
      id = e.id;
      label = '${e.show} ${e.code}';
      durationSeconds = e.durationSeconds;
      tracked = e.tracked;
    case Channel c when !c.isLive:
      id = c.id;
      label = c.seriesName == null ? c.name : '${c.seriesName} ${c.name}';
      final tmdb = (c.tmdbId ?? '').isEmpty ? null : c.tmdbId;
      // An episode channel alone has no numbers: this TV's mark only.
      if (c.seriesId == null && (c.imdbId != null || tmdb != null)) {
        tracked = TrackedItem.movie(c.imdbId, tmdb: tmdb);
      }
    case HubTitle h when h.meta.type != ArchiveType.series:
      final source = _hubSource(box, h);
      if (source == null) {
        throw VesperToolError(
            "This title's Media Hub source is not available.");
      }
      id = ArchiveService.channelId(source, h.meta.id, episode: false);
      label = h.meta.name;
      if (h.meta.imdb != null) tracked = TrackedItem.movie(h.meta.imdb);
    default:
      throw VesperToolError('Give a movie or episode ref (search, '
          'watched episodes), or a show with season and episode.');
  }
  if (storage.isFullyWatched(id) == watched) {
    return {'title': label, 'watched': watched, 'changed': false};
  }
  await _confirmRemote(
      box,
      caller,
      watched
          ? 'An AI app wants to mark {title} as watched.'
          : 'An AI app wants to mark {title} as unwatched.',
      {'title': label});
  final send = tracked;
  if (send != null) {
    unawaited(TrackerSync.instance
        .setWatched(send, watched: watched)
        .catchError((Object e) => debugPrint('VesperWatched: $e')));
  }
  await TrackerSync.setLocalWatched(storage, id,
      watched: watched, durationSeconds: durationSeconds);
  return {
    'title': label,
    'watched': watched,
    'changed': true,
    'trakt_simkl': send == null
        ? 'not sent (no id they know)'
        : 'sent to the connected accounts, if any',
  };
}

final _watchedTool = VesperTool(
  name: 'watched',
  description: 'What the viewer watched (this profile). watchlist: the '
      'watch list with progress (a show: episodes watched / aired, the next '
      'episode, finished; a movie: percent, finished at 95 %), last watched '
      'date and where it is from. episodes: a show\'s episodes (playlist '
      'or Media Hub) with watched, percent, position and length (season = '
      'one season). history: movies and episodes finished in the last days '
      '(default 30), from this TV and Trakt / Simkl, source per item. '
      'continue: the Continue Watching rows (playlists, Media Hub) with '
      'progress. mark: a movie or an episode watched (watched false = '
      'unwatched), also on Trakt / Simkl. Watch list done / undone is the '
      'watchlist tool.',
  schema: {
    'type': 'object',
    'properties': {
      'action': {
        'type': 'string',
        'enum': ['watchlist', 'episodes', 'history', 'continue', 'mark'],
      },
      'ref': {
        'type': 'string',
        'description': 'A title, show or episode ref.',
      },
      'name': {
        'type': 'string',
        'description': 'Title name when there is no ref.',
      },
      'source': {
        'type': 'string',
        'enum': ['iptv', 'media_hub'],
        'description': 'For a name: only look there.',
      },
      'season': {'type': 'integer'},
      'episode': {'type': 'integer'},
      'watched': {
        'type': 'boolean',
        'description': 'For mark (default true).',
      },
      'days': {'type': 'integer', 'description': 'For history, 1-365.'},
      'limit': {'type': 'integer', 'description': 'For history, 1-200.'},
    },
    'required': ['action'],
  },
  run: (box, args, caller) async {
    final action = _str(args, 'action');
    switch (action) {
      case 'watchlist':
        return _watchedWatchlist(box);
      case 'episodes':
        final show = await _findShow(box, args);
        final episodes = await _episodesOf(box, show);
        final list = episodes.episodes;
        if (list.isEmpty) {
          return {
            'title': episodes.title,
            'episodes': const [],
            'note': 'No episodes listed for this show.',
          };
        }
        final next = _nextUp(box.storage, list);
        final seasons = {for (final e in list) e.season}.toList()..sort();
        final int? season = args['season'] != null
            ? _int(args, 'season', 1, min: 0, max: 200)
            : list.length > 60
                ? (next ?? list.last).season
                : null;
        final trackers = await TrackerSync.instance.history();
        return {
          'title': episodes.title,
          if (episodes.hub) 'source': 'Media Hub',
          'seasons': seasons,
          ..._showProgress(box, episodes, trackers),
          'episodes': [
            for (final e in list)
              if (season == null || e.season == season)
                _describeEpisode(box, e, box.storage)
          ],
          if (season != null && args['season'] == null)
            'note': 'Season $season is listed (the next episode\'s); give '
                'season for another.',
        };
      case 'history':
        return _watchedHistory(box, args);
      case 'continue':
        final archive = box.archive;
        List<Map<String, Object?>> row(bool hub) => archive == null && hub
            ? const []
            : [
                for (final e in continueWatchingEntries(
                        playback: box.playback,
                        storage: box.storage,
                        archive: archive!,
                        alerts: box.episodeAlerts,
                        playlists: !hub,
                        hub: hub)
                    .take(20))
                  _describeContinue(box, e)
              ];
        if (archive == null) {
          throw VesperToolError('Continue Watching is not available here.');
        }
        return {
          'playlists': row(false),
          if (!box.prefs.hideArchive) 'media_hub': row(true),
        };
      case 'mark':
        return _watchedMark(box, args, caller);
    }
    throw VesperToolError('Unknown watched action $action.');
  },
);
