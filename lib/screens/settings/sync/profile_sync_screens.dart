// Copyright (C) 2026 VesperTV contributors
// SPDX-License-Identifier: GPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/viewer_profile.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/parental_pin.dart';
import '../../../services/profile_sync.dart';
import '../../../services/sync_parts.dart';
import '../../../services/viewer_profile_service.dart';
import '../../../utils/tv_theme.dart';
import '../../../widgets/pin_pad.dart';
import '../../../widgets/profile_card.dart';
import '../../../widgets/settings_scaffold.dart';
import '../../../widgets/top_notice_overlay.dart';
import '../../../widgets/tv_menu_tile.dart';
import '../../../widgets/tv_switch_list_tile.dart';
import '../profiles_here_screen.dart';
import '../sync_screen.dart';

// Profile-first sync, steps 3-4 (owner + cillfog, 2026-12-17; plan:
// https://claude.ai/artifact/Y1WqQRZFrZP7SsiXmjLN49): Settings > Sync >
// Profiles. Each person can have a sync of their own (favourites, history,
// look), and choose per device what of it that device keeps to itself.

/// "a device" for a device without a name, else its name.
String _deviceName(String name) => name.isEmpty ? tr('a device') : name;

/// The devices still on an older VesperTV, in one line.
String _updateFirst(List<String> names) => tr(
    'Update VesperTV on {names} first',
    {'names': names.map(_deviceName).join(', ')});

/// A profile's sync in a few words.
String profileSyncLine(CloudSyncService sync, String viewerId) {
  if (!sync.hasOwnSync(viewerId)) return tr('Syncs with the household');
  if (sync.profileSyncError(viewerId) case final error?) {
    return syncErrorText(error, sync) ?? tr('The last sync didn\'t go through');
  }
  final last = sync.profileLastSync(viewerId);
  return last == null
      ? tr('Its own sync · not synced yet on this device')
      : tr('Its own sync · {time}', {'time': syncAge(last)});
}

/// A Kids profile, a profile locked with the PIN, or any profile while a
/// Kids profile is in use: the PIN first (as Settings > Profiles asks).
Future<bool> _unlockProfile(BuildContext context, ViewerProfile profile) async {
  final viewers = context.read<ViewerProfileService>();
  final needs = viewers.isActiveRestricted ||
      profile.isRestricted ||
      (profile.isLocked && profile.id != viewers.active.id);
  if (!needs || !context.read<ParentalPin>().isSet) return true;
  return promptForPin(context);
}

/// Settings > Sync > Profiles: one card per profile.
class SyncProfilesScreen extends StatefulWidget {
  const SyncProfilesScreen({super.key});

  @override
  State<SyncProfilesScreen> createState() => _SyncProfilesScreenState();
}

class _SyncProfilesScreenState extends State<SyncProfilesScreen> {
  final _back = FocusNode();
  final _nodes = <String, FocusNode>{};

  /// How many devices show each profile with its own sync (loaded once).
  final _devices = <String, int>{};

  FocusNode _node(String id) => _nodes.putIfAbsent(id, FocusNode.new);

  @override
  void initState() {
    super.initState();
    unawaited(_count());
  }

  Future<void> _count() async {
    final sync = context.read<CloudSyncService>();
    final viewers = context.read<ViewerProfileService>();
    for (final p in viewers.profiles) {
      if (!sync.hasOwnSync(p.id)) continue;
      try {
        final n = (await sync.profileDevices(p.id)).length;
        if (mounted) setState(() => _devices[p.id] = n);
      } catch (e) {
        debugPrint('SyncProfiles: no device count for a profile ($e)');
      }
    }
  }

  @override
  void dispose() {
    _back.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  String _line(CloudSyncService sync, String id) {
    if (!sync.hasOwnSync(id)) return tr('Syncs with the household');
    final n = _devices[id];
    if (n == null) return tr('Its own sync');
    return n == 1
        ? tr('Its own sync · on 1 device')
        : tr('Its own sync · on {n} devices', {'n': n});
  }

  Future<void> _open(ViewerProfile p) async {
    if (!await _unlockProfile(context, p) || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SyncProfileScreen(viewerId: p.id)));
    if (!mounted) return;
    _devices.clear();
    setState(() {});
    unawaited(_count());
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<CloudSyncService>();
    final viewers = context.watch<ViewerProfileService>();
    final profiles = viewers.profiles;
    return withTvThemeIfNeeded(
      context,
      (context) => SyncNavigation(
        nodes: [_back, for (final p in profiles) _node(p.id)],
        child: SettingsScaffold(
          title: tr('Profiles'),
          backFocusNode: _back,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    tr('Each person\'s favourites, history and look, and the devices they use.'),
                    style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 16),
                for (final (i, p) in profiles.indexed)
                  TvMenuTile(
                    key: ValueKey('sync-profile-card-${p.id}'),
                    focusNode: _node(p.id),
                    autofocus: i == 0,
                    leading: ProfilePortrait(profile: p, width: 44, height: 58),
                    title: p.displayName,
                    subtitle: _line(sync, p.id),
                    onTap: () => unawaited(_open(p)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings > Sync > Profiles > a profile: how it syncs, its devices, and
/// its own sync on / off.
class SyncProfileScreen extends StatefulWidget {
  const SyncProfileScreen({super.key, required this.viewerId});
  final String viewerId;

  @override
  State<SyncProfileScreen> createState() => _SyncProfileScreenState();
}

class _SyncProfileScreenState extends State<SyncProfileScreen> {
  final _back = FocusNode();
  final _devices = FocusNode();
  final _switch = FocusNode();
  bool _busy = false;
  String? _error;

  /// Devices still on an older VesperTV (null = not known yet).
  List<String>? _older;

  @override
  void initState() {
    super.initState();
    unawaited(_loadOlder());
  }

  Future<void> _loadOlder() async {
    final sync = context.read<CloudSyncService>();
    if (sync.hasOwnSync(widget.viewerId)) return;
    try {
      final older = await sync.devicesWithoutProfileSyncs();
      if (mounted) setState(() => _older = older);
    } catch (e) {
      // Giving it its own sync asks again (and says why it can't).
      debugPrint('SyncProfile: devices not listed ($e)');
    }
  }

  @override
  void dispose() {
    _back.dispose();
    _devices.dispose();
    _switch.dispose();
    super.dispose();
  }

  void _focusLater(FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && node.context != null) node.requestFocus();
      });

  Future<void> _toggle(String name) async {
    if (_busy) return;
    final sync = context.read<CloudSyncService>();
    final own = sync.hasOwnSync(widget.viewerId);
    final ok = own
        ? await confirmSync(
            context,
            tr('Sync {name} with the household again', {'name': name}),
            tr('{name}\'s favourites, history and look go back into the household\'s sync. Their own sync ends on every device.',
                {'name': name}))
        : await confirmSync(
            context,
            tr('Give {name} their own sync', {'name': name}),
            tr('{name}\'s favourites, history and look will sync on their own. {name}\'s devices join it by themselves.',
                {'name': name}));
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (own) {
        await sync.returnToHousehold(widget.viewerId);
      } else {
        await sync.giveOwnSync(widget.viewerId);
      }
    } on ProfileSyncNotReady catch (e) {
      if (mounted) setState(() => _older = e.devices);
    } catch (e) {
      final text = syncErrorText(e, sync);
      if (text == null) rethrow;
      if (mounted) setState(() => _error = text);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // The button may have turned into the update line: Devices then.
        _focusLater(_switch.context != null && (_older?.isEmpty ?? true)
            ? _switch
            : _devices);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<CloudSyncService>();
    final viewers = context.watch<ViewerProfileService>();
    final profile =
        viewers.profiles.where((p) => p.id == widget.viewerId).firstOrNull;
    final name = profile?.displayName ?? '';
    final own = sync.hasOwnSync(widget.viewerId);
    final older = own ? const <String>[] : (_older ?? const <String>[]);
    return withTvThemeIfNeeded(
      context,
      (context) => SyncNavigation(
        nodes: [_back, _devices, if (older.isEmpty) _switch],
        child: SettingsScaffold(
          title: name,
          backFocusNode: _back,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (profile != null)
                  Row(children: [
                    ProfilePortrait(profile: profile, width: 44, height: 58),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(profileSyncLine(sync, widget.viewerId),
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                const SizedBox(height: 16),
                TvMenuTile(
                  key: const ValueKey('sync-profile-devices'),
                  focusNode: _devices,
                  autofocus: true,
                  icon: Icons.devices_other,
                  title: tr('Devices'),
                  subtitle: tr(
                      'The devices {name} uses, and what each one syncs for them.',
                      {'name': name}),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => SyncProfileDevicesScreen(
                              viewerId: widget.viewerId))),
                ),
                if (older.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Text(_updateFirst(older),
                        key: const ValueKey('sync-profile-update-first'),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600)),
                  )
                else
                  TvMenuTile(
                    key: const ValueKey('sync-profile-switch'),
                    focusNode: _switch,
                    icon: own ? Icons.group_outlined : Icons.person_outline,
                    title: own
                        ? tr('Sync {name} with the household again',
                            {'name': name})
                        : tr('Give {name} their own sync', {'name': name}),
                    subtitle: own
                        ? tr(
                            'Their settings go back into the household\'s sync.')
                        : tr(
                            'Their favourites, history and look sync on their own.'),
                    onTap: () => unawaited(_toggle(name)),
                  ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings > Sync > Profiles > a profile > Devices: the devices that show
/// it, this one first.
class SyncProfileDevicesScreen extends StatefulWidget {
  const SyncProfileDevicesScreen({super.key, required this.viewerId});
  final String viewerId;

  @override
  State<SyncProfileDevicesScreen> createState() =>
      _SyncProfileDevicesScreenState();
}

class _SyncProfileDevicesScreenState extends State<SyncProfileDevicesScreen> {
  final _back = FocusNode();
  final _retry = FocusNode();
  final _rows = <String, FocusNode>{};
  List<ProfileDevice>? _list;
  String? _error;
  bool _busy = false;

  FocusNode _row(String id) => _rows.putIfAbsent(id, FocusNode.new);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _back.dispose();
    _retry.dispose();
    for (final n in _rows.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _focusLater(FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && node.context != null) node.requestFocus();
      });

  Future<void> _load({String? focus}) async {
    final sync = context.read<CloudSyncService>();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final list = await sync.profileDevices(widget.viewerId);
      if (!mounted) return;
      setState(() => _list = list);
      final keep = list.where((d) => d.slot.id == focus).firstOrNull;
      final first = keep ?? list.firstOrNull;
      _focusLater(first == null ? _back : _row(first.slot.id));
    } catch (e) {
      final text = syncErrorText(e, sync);
      if (text == null) rethrow;
      if (!mounted) return;
      setState(() => _error = text);
      _focusLater(_retry);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _name(ProfileDevice d) => d.slot.you
      ? tr('This device')
      : d.slot.label?.name ?? tr('A device without a name');

  IconData _icon(ProfileDevice d) => switch (d.slot.label?.kind) {
        'tv' => Icons.tv,
        'phone' => Icons.smartphone,
        'computer' => Icons.computer,
        _ => Icons.devices_other,
      };

  Future<void> _open(ProfileDevice d) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SyncProfileDeviceScreen(
            viewerId: widget.viewerId,
            slot: d.slot.id,
            device: _name(d),
            you: d.slot.you)));
    if (mounted) await _load(focus: d.slot.id);
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<CloudSyncService>();
    final viewers = context.watch<ViewerProfileService>();
    final name = viewers.profiles
            .where((p) => p.id == widget.viewerId)
            .firstOrNull
            ?.displayName ??
        '';
    final list = _list ?? const <ProfileDevice>[];
    return withTvThemeIfNeeded(
      context,
      (context) => SyncNavigation(
        nodes: [
          _back,
          for (final d in list) _row(d.slot.id),
          if (_error != null) _retry,
        ],
        child: SettingsScaffold(
          title: tr('{name}\'s devices', {'name': name}),
          backFocusNode: _back,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    tr('The devices that show {name}. OK on one: what it syncs for {name}.',
                        {'name': name}),
                    style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 12),
                for (final d in list)
                  TvMenuTile(
                    key: ValueKey('sync-profile-device-${d.slot.id}'),
                    focusNode: _row(d.slot.id),
                    icon: _icon(d),
                    title: _name(d),
                    subtitle: [
                      if (!d.slot.you)
                        tr('Last synced: {time}',
                            {'time': syncAge(d.slot.seen)}),
                      if ({
                        ...sync.choiceOf(d.slot.id).offFor[widget.viewerId] ??
                            d.off,
                        ...d.deviceOff
                      }.isNotEmpty)
                        tr('Keeps its own: {parts}', {
                          'parts': [
                            for (final p in SyncPart.values)
                              if (d.deviceOff.contains(p) ||
                                  (sync
                                              .choiceOf(d.slot.id)
                                              .offFor[widget.viewerId] ??
                                          d.off)
                                      .contains(p))
                                syncPartText(p).$1
                          ].join(', ')
                        }),
                    ].join('\n'),
                    onTap: () => unawaited(_open(d)),
                  ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
                  TvMenuTile(
                      focusNode: _retry,
                      icon: Icons.refresh,
                      title: tr('Try again'),
                      onTap: () => unawaited(_load())),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings > Sync > Profiles > a profile > Devices > a device: the 8 parts
/// for that profile on that device, and Remove.
class SyncProfileDeviceScreen extends StatefulWidget {
  const SyncProfileDeviceScreen(
      {super.key,
      required this.viewerId,
      required this.slot,
      required this.device,
      required this.you});
  final String viewerId;
  final String slot;

  /// The device's name ("This device" for this one).
  final String device;
  final bool you;

  @override
  State<SyncProfileDeviceScreen> createState() =>
      _SyncProfileDeviceScreenState();
}

class _SyncProfileDeviceScreenState extends State<SyncProfileDeviceScreen> {
  final _back = FocusNode();
  final _nodes = <String, FocusNode>{};
  FocusNode _node(String id) => _nodes.putIfAbsent(id, FocusNode.new);

  @override
  void initState() {
    super.initState();
    // The first part takes the remote (no hunting on a TV).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node('part-${SyncPart.values.first.id}').requestFocus();
    });
  }

  @override
  void dispose() {
    _back.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  String get _where => widget.you ? tr('this device') : widget.device;

  Future<void> _togglePart(
      CloudSyncService sync, String name, SyncPart part, bool on) async {
    final choice = sync.choiceOf(widget.slot);
    if (choice.off.contains(part)) {
      TopNotice.show(tr('Off for everyone on this device'));
      return;
    }
    if (!sync.canEditProfileOn(widget.slot, widget.viewerId)) {
      TopNotice.show(tr('Change this on that device, or from the mother ship'));
      return;
    }
    final off = {...?choice.offFor[widget.viewerId]};
    if (on) {
      final partName = syncPartText(part).$1;
      final ok = await confirmSync(
          context,
          tr('Sync {part} again', {'part': partName}),
          tr('{name}\'s own {part} on {device} will be replaced by the synced one.',
              {'name': name, 'part': partName, 'device': _where}));
      if (!ok || !mounted) return;
      off.remove(part);
    } else {
      off.add(part);
    }
    await sync.setProfilePartsOff(widget.slot, widget.viewerId, off);
  }

  Future<void> _remove(CloudSyncService sync, String name) async {
    final title = widget.you
        ? tr('Remove {name} from this device', {'name': name})
        : tr('Remove {name} from {device}',
            {'name': name, 'device': widget.device});
    // Another device: only the mother ship (as Profiles on that device).
    if (!widget.you && !sync.canEdit(widget.slot)) {
      TopNotice.show(tr('Change this on that device, or from the mother ship'));
      return;
    }
    final ok = await confirmSync(
        context,
        title,
        tr('{name} no longer shows on {device}. Their settings stay in the sync and on their other devices.',
            {'name': name, 'device': _where}));
    if (!ok || !mounted) return;
    if (widget.you) {
      // The profile in use and the last one shown stay (it says why).
      final viewers = context.read<ViewerProfileService>();
      await ProfilesHereScreen.toggle(context, widget.viewerId, false);
      if (!viewers.isHiddenHere(widget.viewerId)) return;
    } else {
      final choice = sync.choiceOf(widget.slot);
      if (choice.profilesHidden == null) {
        TopNotice.show(tr(
            'Its profiles show here once it has synced with this version of VesperTV.'));
        return;
      }
      final viewers = context.read<ViewerProfileService>();
      final hidden = {...?choice.profilesHidden, widget.viewerId};
      if (viewers.profiles.every((p) => hidden.contains(p.id))) {
        TopNotice.show(tr('At least one profile stays on {device}.',
            {'device': widget.device}));
        return;
      }
      await sync.removeProfileFrom(widget.slot, widget.viewerId);
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<CloudSyncService>();
    final viewers = context.watch<ViewerProfileService>();
    final name = viewers.profiles
            .where((p) => p.id == widget.viewerId)
            .firstOrNull
            ?.displayName ??
        '';
    final choice = sync.choiceOf(widget.slot);
    final off = choice.offFor[widget.viewerId] ?? const <SyncPart>{};
    final editable = sync.canEditProfileOn(widget.slot, widget.viewerId);
    final ids = [for (final p in SyncPart.values) 'part-${p.id}', 'remove'];
    return withTvThemeIfNeeded(
      context,
      (context) => SyncNavigation(
        nodes: [_back, for (final id in ids) _node(id)],
        child: SettingsScaffold(
          title:
              tr('{name} on {device}', {'name': name, 'device': widget.device}),
          backFocusNode: _back,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    tr('A part that is off keeps {name}\'s own copy on {device}: it isn\'t sent to {name}\'s other devices and their changes don\'t arrive there.',
                        {'name': name, 'device': _where}),
                    style: const TextStyle(color: Colors.white70)),
                if (!editable) ...[
                  const SizedBox(height: 8),
                  Text(
                      tr('Change this on that device, or from the mother ship'),
                      key: const ValueKey('sync-profile-read-only'),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 12),
                for (final p in SyncPart.values)
                  TvSwitchListTile(
                    key: ValueKey('sync-profile-part-${p.id}'),
                    focusNode: _node('part-${p.id}'),
                    title: Text(syncPartText(p).$1),
                    subtitle: Text(choice.off.contains(p)
                        ? tr('Off for everyone on this device')
                        : syncPartText(p).$2),
                    value: !choice.off.contains(p) && !off.contains(p),
                    onChanged: (on) =>
                        unawaited(_togglePart(sync, name, p, on)),
                  ),
                const SizedBox(height: 8),
                TvMenuTile(
                  key: const ValueKey('sync-profile-remove'),
                  focusNode: _node('remove'),
                  icon: Icons.person_remove_outlined,
                  title: widget.you
                      ? tr('Remove {name} from this device', {'name': name})
                      : tr('Remove {name} from {device}',
                          {'name': name, 'device': widget.device}),
                  onTap: () => unawaited(_remove(sync, name)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
