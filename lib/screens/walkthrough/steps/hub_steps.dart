// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../services/app_preferences.dart';
import '../../../services/archive_service.dart';
import '../../../utils/app_store.dart';
import '../../settings/archive_sources_screen.dart';
import '../walkthrough_card.dart';
import '../walkthrough_step.dart';

/// The walkthrough's Media Hub part (plan section 8): what Media Hub is,
/// then Media Hub sources with a coach line. Left out while the Media Hub
/// tab is hidden and on a kids profile (its sources ask the PIN).
///
/// App Store builds (iPhone, iPad, Apple TV): only what those builds show,
/// a media server and Trakt / Simkl (and a V-Musik server from a box);
/// the add-on lines are behind the const [kAppStoreBinary], so their words
/// never reach the binary (tools/appstore/check_binary.py).
bool _hubShown(BuildContext context) {
  final prefs = context.read<AppPreferences?>();
  if (prefs != null && prefs.hideArchive) return false;
  final hub = context.read<ArchiveService?>();
  return !(hub?.isKidsProfile ?? false);
}

/// `hub_intro`: what Media Hub is, with examples.
class HubIntroStep extends WalkthroughStep {
  const HubIntroStep();

  @override
  String get id => 'hub_intro';

  @override
  String get section => 'hub';

  @override
  bool available(BuildContext context, WalkthroughAnswers answers) =>
      _hubShown(context);

  /// The examples, in the order the page lists them.
  @visibleForTesting
  static List<(IconData, String)> examples() => [
        (
          Icons.dns_outlined,
          tr('Your own media server: Jellyfin, Emby, Plex or Silo.')
        ),
        // Apple has no V-Musik of its own: it plays a box's
        // (dev-notes/vmusik-server.md), added here as a server.
        if (Platform.isIOS)
          (
            Icons.library_music_outlined,
            tr('A V-Musik server: an Android box or computer with Hometivi shares its V-Musik. Add its address like a Jellyfin server.')
          ),
        // On the const itself, so an App Store binary has none of it.
        if (!kAppStoreBinary)
          if (!appStoreBuild) ...[
            (
              Icons.link,
              tr('Add-ons, by their link (it ends with manifest.json). Several links at once work too.')
            ),
            (
              Icons.move_down,
              tr('Import from Stremio: sign in once, then pick your add-ons.')
            ),
          ],
        (
          Icons.playlist_add_check,
          tr('Trakt or Simkl: your watch list and what you watched, as rows.')
        ),
      ];

  @override
  Widget build(BuildContext context, WalkthroughHost host) => WalkthroughCard(
        title: tr('Media Hub'),
        body: tr(
            'Media Hub plays films and shows from sources you add yourself. Hometivi comes with no content of its own. You can add them now or later in Settings > Media Hub sources.'),
        actions: [
          WalkthroughAction(tr('Add sources'), host.next, primary: true),
          WalkthroughAction(tr('Skip Media Hub'), host.skipSection),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (icon, text) in examples())
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon,
                        size: 22, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 12),
                    Expanded(child: Text(text)),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// `hub_sources`: Settings > Media Hub sources (the real page, opened on
/// Add a source) with a coach line; leaving it goes on to the next step.
/// The card under it is what shows if the viewer comes back here.
class HubSourcesStep extends WalkthroughStep {
  const HubSourcesStep();

  @override
  String get id => 'hub_sources';

  @override
  String get section => 'hub';

  @override
  bool available(BuildContext context, WalkthroughAnswers answers) =>
      _hubShown(context);

  /// The page the step opens (a test can look at its route).
  static Route<void> route() => MaterialPageRoute<void>(
      builder: (_) => const ArchiveSourcesScreen(startOnAdd: true),
      settings: const RouteSettings(name: 'walkthrough-hub-sources'));

  static String coach() => tr('Add a source, then press Back to go on.');

  @override
  Widget build(BuildContext context, WalkthroughHost host) =>
      _HubSourcesPage(host: host);
}

class _HubSourcesPage extends StatefulWidget {
  const _HubSourcesPage({required this.host});

  final WalkthroughHost host;

  @override
  State<_HubSourcesPage> createState() => _HubSourcesPageState();
}

class _HubSourcesPageState extends State<_HubSourcesPage> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    // Straight into the page (the intro card just said what's there).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openSources(thenNext: true));
    });
  }

  Future<void> _openSources({bool thenNext = false}) async {
    if (_open) return;
    setState(() => _open = true);
    await widget.host.openScreen<void>(HubSourcesStep.route(),
        coach: HubSourcesStep.coach());
    if (!mounted) return;
    setState(() => _open = false);
    if (thenNext) widget.host.next();
  }

  @override
  Widget build(BuildContext context) => WalkthroughCard(
        title: tr('Media Hub sources'),
        body: HubSourcesStep.coach(),
        actions: [
          WalkthroughAction(tr('Next'), widget.host.next, primary: true),
          WalkthroughAction(
              tr('Open Media Hub sources'), () => unawaited(_openSources())),
          WalkthroughAction(tr('Skip Media Hub'), widget.host.skipSection),
        ],
      );
}
