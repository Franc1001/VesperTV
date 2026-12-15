// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../services/app_preferences.dart';
import '../../services/news/news_bank.dart';
import '../../services/news/news_service.dart';
import '../settings/settings_catalog.dart';
import 'news_screen.dart' show newsTopicLabel;

/// Settings > News (never in an App Store build): the tab, Breaking news,
/// the country and region (state, province...), the outlets and the topics.
/// Per viewer.
SettingsCategory newsSettingsCategory(
    AppPreferences prefs, NewsService news, VoidCallback refresh) {
  // The feed list loads once; the page shows again when it's in.
  if (!news.bankLoaded) unawaited(news.loadBank().then((_) => refresh()));
  final p = news.prefs;
  final country = news.country;
  final countries = news.bank.countries.values.toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  final regions = country == null
      ? const <NewsRegion>[]
      : (country.regions.values.toList()
        ..sort((a, b) => a.name.compareTo(b.name)));
  Future<void> save(NewsPrefs next) async {
    await news.setPrefs(next);
    refresh();
  }

  final kids = prefs.storage.activeViewerRestricted;
  return SettingsCategory(
    id: 'news',
    icon: Icons.newspaper,
    title: tr('News'),
    description: tr('Headlines from public news feeds, by country and region.'),
    sections: [
      SettingsSection([
        SettingsToggle(
            id: 'news_tab',
            icon: Icons.newspaper,
            title: tr('News tab'),
            subtitle: kids ? tr('Not on a Kids profile') : null,
            help: tr(
                'Adds a News tab: headlines, summaries and pictures from public news feeds (no full articles). OK on a story shows a code to read it on your phone and the live channels from your playlists that carry it.'),
            value: prefs.showNewsTab,
            onChanged: prefs.setShowNewsTab),
        SettingsToggle(
            id: 'news_breaking',
            icon: Icons.campaign_outlined,
            title: tr('Breaking news'),
            subtitle: kids ? tr('Not on a Kids profile') : null,
            help: tr(
                'While VesperTV is open, a small pop-up at the top left when three or more of your outlets put the same story at the top within half an hour. It never takes the remote.'),
            value: p.breaking,
            onChanged: (v) => unawaited(save(p.copyWith(breaking: v)))),
      ]),
      SettingsSection(title: tr('Where'), [
        SettingsChoice(
            id: 'news_country',
            icon: Icons.public,
            title: tr('Country'),
            options: [
              SettingsOption('', tr('This device\'s country')),
              for (final c in countries) SettingsOption(c.code, c.name),
            ],
            selected: p.country ?? '',
            valueText: p.country == null
                ? '${tr('This device\'s country')} (${country?.name ?? '?'})'
                : null,
            onPick: (code) => unawaited(save(code.isEmpty
                ? p.copyWith(clearCountry: true, clearRegion: true)
                : p.copyWith(country: code, clearRegion: true)))),
        if (regions.isNotEmpty)
          SettingsChoice(
              id: 'news_region',
              icon: Icons.place_outlined,
              title: tr('Region'),
              help: tr(
                  'Adds your state, province or region\'s local news. A region with no outlet of its own reads Google News for that place.'),
              options: [
                SettingsOption('', tr('Whole country')),
                for (final r in regions) SettingsOption(r.code, r.name),
              ],
              selected: p.region ?? '',
              onPick: (code) => unawaited(save(code.isEmpty
                  ? p.copyWith(clearRegion: true)
                  : p.copyWith(region: code)))),
      ]),
      SettingsSection(title: tr('Outlets'), [
        for (final o in news.allOutlets())
          SettingsToggle(
              id: 'news_outlet_${o.id}',
              icon: Icons.rss_feed,
              title: o.name,
              value: !p.hiddenOutlets.contains(o.id),
              onChanged: (v) =>
                  unawaited(news.showOutlet(o.id, v).then((_) => refresh()))),
      ]),
      SettingsSection(title: tr('Topics'), [
        for (final t in newsTopics)
          SettingsToggle(
              id: 'news_topic_$t',
              icon: Icons.label_outline,
              title: newsTopicLabel(t),
              value: p.shownTopics.contains(t),
              onChanged: (v) {
                final shown = {...p.shownTopics};
                v ? shown.add(t) : shown.remove(t);
                // At least one chip stays.
                if (shown.isEmpty) return;
                final list = [
                  for (final x in newsTopics)
                    if (shown.contains(x)) x
                ];
                unawaited(save(p.copyWith(
                    topics:
                        list.length == newsTopics.length ? const [] : list)));
              }),
      ]),
    ],
  );
}
