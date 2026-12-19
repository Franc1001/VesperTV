// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../services/app_preferences.dart';
import '../../../services/content_updates.dart';
import '../../../services/epg_service.dart';
import '../../../services/playlist_manager.dart';
import '../../../services/storage_service.dart';
import '../../../utils/constants.dart';
import '../../settings/free_guides_screen.dart';
import '../walkthrough_card.dart';
import '../walkthrough_step.dart';

/// The walkthrough's TV guide part (plan section 11, "fill the gaps"):
/// how full the playlist's own guide is, Free guides by country when it is
/// thin, and how often the guide updates (+ the closed-app updates on
/// Android). Left out in Music only mode (no live TV) and with no playlist.
bool _guideShown(BuildContext context) =>
    !AppPreferences.musicOnly &&
    (context.read<PlaylistManager?>()?.shownProfiles.isNotEmpty ?? false);

/// How many of the viewer's live channels have a guide now, and the
/// playlist with the thinnest one (the one Free guides by country opens on).
class GuideCoverage {
  const GuideCoverage(this.withGuide, this.channels, this.thinnest);

  final int withGuide;
  final int channels;

  /// The shown playlist with the smallest share of channels with a guide.
  final String? thinnest;

  /// Null = no channels yet.
  double? get share => channels == 0 ? null : withGuide / channels;

  /// Under this share the walkthrough offers Free guides by country.
  static const offerFreeBelow = 0.7;

  static GuideCoverage of(PlaylistManager playlists, EpgService epg) {
    var withGuide = 0, channels = 0;
    String? thinnest;
    var lowest = 2.0;
    for (final p in playlists.shownProfiles) {
      final live = playlists.visibleChannels(playlistId: p.id, category: 'tv');
      if (live.isEmpty) continue;
      final filled = live.where((c) => epg.hasPrograms(c.epgId)).length;
      withGuide += filled;
      channels += live.length;
      final share = filled / live.length;
      if (share < lowest) {
        lowest = share;
        thinnest = p.id;
      }
    }
    return GuideCoverage(withGuide, channels, thinnest);
  }
}

/// `guide_intro`: the playlist's guide loads by itself; how full it is.
class GuideIntroStep extends WalkthroughStep {
  const GuideIntroStep();

  @override
  String get id => 'guide_intro';

  @override
  String get section => 'guide';

  @override
  bool available(BuildContext context, WalkthroughAnswers answers) =>
      _guideShown(context);

  @override
  Widget build(BuildContext context, WalkthroughHost host) =>
      _GuideIntroPage(host: host);
}

class _GuideIntroPage extends StatefulWidget {
  const _GuideIntroPage({required this.host});

  final WalkthroughHost host;

  @override
  State<_GuideIntroPage> createState() => _GuideIntroPageState();
}

class _GuideIntroPageState extends State<_GuideIntroPage> {
  @override
  void initState() {
    super.initState();
    // Live lists load after launch: counted once they are in.
    final playlists = context.read<PlaylistManager>();
    unawaited(playlists.ensureLiveChannelsLoaded().then((_) {
      if (mounted) setState(() {});
    }));
  }

  @override
  Widget build(BuildContext context) {
    final playlists = context.watch<PlaylistManager>();
    final epg = context.watch<EpgService>();
    final coverage = GuideCoverage.of(playlists, epg);
    final String line;
    if (epg.isLoading) {
      line = tr('Loading guide…');
    } else if (coverage.channels == 0) {
      line = tr('How full the guide is shows here once your channels load.');
    } else {
      line = tr('{n} of {m} channels have a guide.',
          {'n': coverage.withGuide, 'm': coverage.channels});
    }
    return WalkthroughCard(
      title: tr('TV guide (EPG)'),
      body: tr(
          'Your playlist\'s own guide loads by itself and updates on its own. It shows what is on now and next on each channel.'),
      actions: [
        WalkthroughAction(tr('Next'), widget.host.next, primary: true),
        WalkthroughAction(tr('Skip TV guide'), widget.host.skipSection),
      ],
      child: Row(children: [
        Icon(Icons.calendar_month_outlined,
            color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(line,
              key: const ValueKey('guide-coverage'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

/// `guide_free`: Free guides by country (the existing page, the countries
/// the playlist's groups name ticked) when under 70 % of the channels have
/// a guide.
class GuideFreeStep extends WalkthroughStep {
  const GuideFreeStep();

  @override
  String get id => 'guide_free';

  @override
  String get section => 'guide';

  @override
  bool available(BuildContext context, WalkthroughAnswers answers) {
    if (!_guideShown(context)) return false;
    final epg = context.read<EpgService?>();
    final playlists = context.read<PlaylistManager?>();
    if (epg == null || playlists == null || epg.isLoading) return false;
    final share = GuideCoverage.of(playlists, epg).share;
    return share != null && share < GuideCoverage.offerFreeBelow;
  }

  static String coach() =>
      tr('Tick the countries you want, pick Add, then press Back to go on.');

  @override
  Widget build(BuildContext context, WalkthroughHost host) {
    final coverage = GuideCoverage.of(
        context.read<PlaylistManager>(), context.read<EpgService>());
    final percent = ((coverage.share ?? 0) * 100).round();
    return WalkthroughCard(
      title: tr('Free guides by country'),
      body: tr(
          'Only {p} % of your channels have a guide. Free guides by country can fill many of the others: the countries your groups name are ticked already.',
          {'p': percent}),
      actions: [
        WalkthroughAction(tr('Add free guides'), () async {
          final id = coverage.thinnest;
          if (id != null) {
            await host.openScreen<void>(
                MaterialPageRoute<void>(
                    builder: (_) => FreeGuidesScreen(playlistId: id),
                    settings:
                        const RouteSettings(name: 'walkthrough-free-guides')),
                coach: coach());
          }
          host.next();
        }, primary: true),
        WalkthroughAction(tr('Next'), host.next),
        WalkthroughAction(tr('Skip TV guide'), host.skipSection),
      ],
    );
  }
}

/// `guide_updates`: how often the guide updates (Settings > TV guide >
/// Auto-refresh interval) and, on Android, Update while VesperTV is closed.
/// Same setters as Settings, so Settings shows what is picked here.
class GuideUpdatesStep extends WalkthroughStep {
  const GuideUpdatesStep();

  @override
  String get id => 'guide_updates';

  @override
  String get section => 'guide';

  @override
  bool available(BuildContext context, WalkthroughAnswers answers) =>
      _guideShown(context);

  /// Tests: act as Android (closed-app updates), or not; null = real.
  @visibleForTesting
  static bool? debugClosedUpdates;

  static bool get closedUpdates =>
      debugClosedUpdates ?? ContentUpdates.supported;

  @override
  Widget build(BuildContext context, WalkthroughHost host) =>
      _GuideUpdatesPage(host: host);
}

class _GuideUpdatesPage extends StatefulWidget {
  const _GuideUpdatesPage({required this.host});

  final WalkthroughHost host;

  @override
  State<_GuideUpdatesPage> createState() => _GuideUpdatesPageState();
}

class _GuideUpdatesPageState extends State<_GuideUpdatesPage> {
  late int _minutes = context.read<StorageService>().getRefreshInterval();

  /// EpgSettingsScreen._applyInterval's steps: saved, and the app's timer
  /// restarted on it.
  Future<void> _pick(int minutes) async {
    setState(() => _minutes = minutes);
    await context.read<StorageService>().setRefreshInterval(minutes);
    if (!mounted) return;
    final playlists = context.read<PlaylistManager>();
    context.read<EpgService>().startAutoRefresh(minutes, playlists.epgSources);
  }

  static String _label(int m) =>
      m == 60 ? tr('1 hour') : tr('{p} hours', {'p': m ~/ 60});

  @override
  Widget build(BuildContext context) {
    final prefs = context.watch<AppPreferences>();
    final accent = Theme.of(context).colorScheme.primary;
    return WalkthroughCard(
      title: tr('Guide updates'),
      body: tr(
          'How often the guide downloads again. Every 12 hours suits most playlists; a slow box is happier with fewer updates.'),
      actions: [
        WalkthroughAction(tr('Next'), widget.host.next, primary: true),
        WalkthroughAction(tr('Skip TV guide'), widget.host.skipSection),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in AppConstants.refreshIntervalOptions)
              ChoiceChip(
                key: ValueKey('guide-every-$m'),
                label: Text(_label(m)),
                selected: m == _minutes,
                selectedColor: accent.withValues(alpha: 0.35),
                onSelected: (_) => unawaited(_pick(m)),
              ),
          ]),
          if (GuideUpdatesStep.closedUpdates) ...[
            const SizedBox(height: 12),
            // The card is a plain panel: the tile's ink needs a Material.
            Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  key: const ValueKey('guide-closed-updates'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Update while Hometivi is closed')),
                  subtitle: Text(tr(
                      'The guide and your playlists stay fresh overnight, ready when you open the app.')),
                  value: prefs.contentUpdates,
                  onChanged: (on) => unawaited(prefs.setContentUpdates(on)),
                )),
          ],
        ],
      ),
    );
  }
}
