// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../storage_service.dart';
import 'news_bank.dart';
import 'news_story.dart';

/// The viewer's News choices (per viewer, synced like other viewer keys).
@immutable
class NewsPrefs {
  const NewsPrefs({
    this.country,
    this.region,
    this.hiddenOutlets = const {},
    this.topics = const [],
    this.breaking = false,
  });

  /// null = the device's country.
  final String? country;

  /// A region code of [country] (a state, province...), or null.
  final String? region;
  final Set<String> hiddenOutlets;

  /// Topic chips shown, in [newsTopics] order; empty = all of them.
  final List<String> topics;

  /// Breaking news pop-ups (off by default).
  final bool breaking;

  List<String> get shownTopics => topics.isEmpty
      ? newsTopics
      : [
          for (final t in newsTopics)
            if (topics.contains(t)) t
        ];

  NewsPrefs copyWith({
    String? country,
    bool clearCountry = false,
    String? region,
    bool clearRegion = false,
    Set<String>? hiddenOutlets,
    List<String>? topics,
    bool? breaking,
  }) =>
      NewsPrefs(
        country: clearCountry ? null : country ?? this.country,
        region: clearRegion ? null : region ?? this.region,
        hiddenOutlets: hiddenOutlets ?? this.hiddenOutlets,
        topics: topics ?? this.topics,
        breaking: breaking ?? this.breaking,
      );

  static NewsPrefs parse(String? raw) {
    if (raw == null || raw.isEmpty) return const NewsPrefs();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const NewsPrefs();
      return NewsPrefs(
        country: j['country'] as String?,
        region: j['region'] as String?,
        hiddenOutlets: {
          if (j['hidden'] is List)
            for (final h in j['hidden'] as List)
              if (h is String) h
        },
        topics: [
          if (j['topics'] is List)
            for (final t in j['topics'] as List)
              if (t is String && newsTopics.contains(t)) t
        ],
        breaking: j['breaking'] == true,
      );
    } catch (_) {
      return const NewsPrefs();
    }
  }

  String encode() => jsonEncode({
        if (country != null) 'country': country,
        if (region != null) 'region': region,
        if (hiddenOutlets.isNotEmpty) 'hidden': hiddenOutlets.toList()..sort(),
        if (topics.isNotEmpty) 'topics': topics,
        if (breaking) 'breaking': true,
      });
}

/// News: the feed bank, the viewer's choices and the stories (owner,
/// 2026-12-15). Android + computers; never in an App Store build (callers
/// gate on `kAppStoreBinary`). Feeds are public RSS / Atom: headline,
/// summary, picture and time only.
class NewsService extends ChangeNotifier {
  NewsService(this._storage);

  /// The app's one (main.dart makes it; null in an App Store build).
  static NewsService? instance;

  final StorageService _storage;

  NewsBank _bank = NewsBank.empty;
  NewsBank get bank => _bank;
  bool _bankLoaded = false;
  bool get bankLoaded => _bankLoaded;

  NewsPrefs get prefs => NewsPrefs.parse(_storage.getNewsPrefs());

  Future<void> setPrefs(NewsPrefs value) async {
    await _storage.setNewsPrefs(value.encode());
    _stories.clear();
    notifyListeners();
  }

  /// The device's country (the default).
  static String? get deviceCountry =>
      PlatformDispatcher.instance.locale.countryCode;

  /// Tests: a fixed bank, no asset / network.
  @visibleForTesting
  void debugSetBank(NewsBank bank) {
    _bank = bank;
    _bankLoaded = true;
  }

  /// Tests: feeds answered without the network.
  @visibleForTesting
  Future<String?> Function(String url)? debugFetch;

  /// The bundled list, the site's list cached for a day merged over it.
  Future<void> loadBank() async {
    if (_bankLoaded) return;
    _bankLoaded = true;
    NewsBank bundled = NewsBank.empty;
    try {
      bundled =
          NewsBank.parse(await rootBundle.loadString(NewsBank.assetPath)) ??
              NewsBank.empty;
    } catch (e) {
      debugPrint('News: no bundled feed list ($e)');
    }
    _bank = bundled.merge(NewsBank.parse(_storage.getNewsBank()));
    notifyListeners();
    final age =
        DateTime.now().millisecondsSinceEpoch - _storage.getNewsBankAt();
    if (age < const Duration(days: 1).inMilliseconds) return;
    final fresh = await NewsBank.fetch();
    if (fresh == null) return;
    await _storage.setNewsBank(fresh, DateTime.now().millisecondsSinceEpoch);
    _bank = bundled.merge(NewsBank.parse(fresh));
    debugPrint('News: feed list from the site, '
        '${_bank.countries.length} countries');
    notifyListeners();
  }

  NewsCountry? get country => _bank.countryFor(prefs.country, deviceCountry);

  NewsRegion? get region {
    final c = country;
    final r = prefs.region;
    return c == null || r == null ? null : c.regions[r];
  }

  /// Every outlet for the viewer's country + region, hidden ones too:
  /// national first, then the region's (or Google News for a region with
  /// none), then Google News for the country.
  List<NewsOutlet> allOutlets() {
    final c = country;
    if (c == null) return const [];
    final r = region;
    final regional = r == null
        ? const <NewsOutlet>[]
        : r.outlets.isNotEmpty
            ? r.outlets
            : [if (c.googleRegion(r) case final g?) g];
    return [
      ...c.outlets,
      ...regional,
      if (c.googleOutlet case final g?) g,
    ];
  }

  /// The outlets shown (Settings > News, hold OK on a story = hide one).
  List<NewsOutlet> outlets() {
    final hidden = prefs.hiddenOutlets;
    return [
      for (final o in allOutlets())
        if (!hidden.contains(o.id)) o
    ];
  }

  NewsOutlet? outletById(String id) {
    for (final o in allOutlets()) {
      if (o.id == id) return o;
    }
    return null;
  }

  Future<void> hideOutlet(String id) =>
      setPrefs(prefs.copyWith(hiddenOutlets: {...prefs.hiddenOutlets, id}));

  Future<void> showOutlet(String id, bool shown) {
    final hidden = {...prefs.hiddenOutlets};
    shown ? hidden.remove(id) : hidden.add(id);
    return setPrefs(prefs.copyWith(hiddenOutlets: hidden));
  }

  // ---- stories ---------------------------------------------------------

  /// Breaking news shown in the last hour: on top of the News tab's All /
  /// Top stories with a BREAKING tag.
  final List<({NewsStory story, DateTime until})> _pinned = [];

  void pinBreaking(NewsStory story, {DateTime? now}) {
    final at = now ?? DateTime.now();
    _pinned.removeWhere((p) => p.story.key == story.key);
    _pinned.insert(0, (story: story, until: at.add(const Duration(hours: 1))));
    notifyListeners();
  }

  /// The pinned stories still on (newest first).
  List<NewsStory> pinned({DateTime? now}) {
    final at = now ?? DateTime.now();
    _pinned.removeWhere((p) => !p.until.isAfter(at));
    return [for (final p in _pinned) p.story];
  }

  bool isPinned(NewsStory story) =>
      _pinned.any((p) => p.story.key == story.key);

  final Map<String, ({DateTime at, List<NewsStory> stories})> _feedCache = {};
  final Map<String, List<NewsStory>> _stories = {};
  final Set<String> _loading = {};

  /// Stories for [outletId] (null = every shown outlet) on [topic], newest
  /// first; null while the first load runs.
  List<NewsStory>? stories(String? outletId, String topic) =>
      _stories['${outletId ?? '*'}|$topic'];

  bool loading(String? outletId, String topic) =>
      _loading.contains('${outletId ?? '*'}|$topic');

  /// Loads (or reloads with [force]) the chip pair's stories. A feed read
  /// in the last 10 minutes isn't asked again unless [force].
  Future<void> load(String? outletId, String topic,
      {bool force = false}) async {
    final key = '${outletId ?? '*'}|$topic';
    if (_loading.contains(key)) return;
    if (!force && _stories.containsKey(key)) return;
    _loading.add(key);
    notifyListeners();
    final picked = outletId == null
        ? outlets()
        : [if (outletById(outletId) case final o?) o];
    final jobs = <(NewsOutlet, String)>[
      for (final o in picked)
        // "Top stories" on All = each outlet's own top feed; a topic its
        // outlet has no feed for is left out.
        if (o.feeds[topic] case final url?) (o, url),
    ];
    final results = <NewsStory>[];
    // Four at a time.
    for (var i = 0; i < jobs.length; i += 4) {
      final batch = jobs.skip(i).take(4);
      final lists = await Future.wait([
        for (final (o, url) in batch) feed(o.id, url, topic, force: force),
      ]);
      for (final l in lists) {
        results.addAll(l);
      }
    }
    final seen = <String>{};
    final unique = [
      for (final s in results)
        if (seen.add(s.key)) s
    ];
    unique.sort((a, b) {
      final ap = a.published, bp = b.published;
      if (ap == null && bp == null) return 0;
      if (ap == null) return 1;
      if (bp == null) return -1;
      return bp.compareTo(ap);
    });
    _stories[key] = unique.take(200).toList();
    _loading.remove(key);
    notifyListeners();
  }

  /// One feed, kept 10 minutes.
  Future<List<NewsStory>> feed(String outletId, String url, String topic,
      {bool force = false}) async {
    final cached = _feedCache[url];
    if (!force &&
        cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 10)) {
      return cached.stories;
    }
    final body = await _get(url);
    if (body == null) return cached?.stories ?? const [];
    final stories =
        NewsFeedParser.parse(body, outletId: outletId, topic: topic);
    _feedCache[url] = (at: DateTime.now(), stories: stories);
    return stories;
  }

  Future<String?> _get(String url) async {
    final fetch = debugFetch;
    if (fetch != null) return fetch(url);
    try {
      final r = await http.get(Uri.parse(url), headers: {
        'User-Agent': 'Mozilla/5.0 (compatible; VesperTV news reader)',
        'Accept': 'application/rss+xml, application/atom+xml, application/xml'
      }).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) {
        debugPrint('News: HTTP ${r.statusCode} from ${Uri.parse(url).host}');
        return null;
      }
      return utf8.decode(r.bodyBytes, allowMalformed: true);
    } catch (e) {
      debugPrint('News: ${Uri.parse(url).host} failed ($e)');
      return null;
    }
  }

  /// Every shown outlet's top feed, for Breaking news. Google News is left
  /// out: it carries the other outlets' stories, so it would count twice.
  Future<Map<String, List<NewsStory>>> tops() async {
    final out = <String, List<NewsStory>>{};
    final list = [
      for (final o in outlets())
        if (!o.id.startsWith('gnews-')) o
    ];
    for (var i = 0; i < list.length; i += 4) {
      final batch = list.skip(i).take(4).toList();
      final lists = await Future.wait([
        for (final o in batch) feed(o.id, o.feeds['top']!, 'top'),
      ]);
      for (var j = 0; j < batch.length; j++) {
        if (lists[j].isNotEmpty) out[batch[j].id] = lists[j];
      }
    }
    return out;
  }
}
