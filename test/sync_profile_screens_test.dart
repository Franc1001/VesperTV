// Settings > Sync > Profiles (profile-first sync, steps 3-4, 2026-12-17):
// a card per profile, its page (own sync on / off, the update line), its
// Devices and the 8 parts for it on each device.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nox_iptv/screens/settings/sync/profile_sync_screens.dart';
import 'package:nox_iptv/services/app_preferences.dart';
import 'package:nox_iptv/services/catalog_database.dart';
import 'package:nox_iptv/services/cloud_sync.dart';
import 'package:nox_iptv/services/cloud_sync_service.dart';
import 'package:nox_iptv/services/parental_pin.dart';
import 'package:nox_iptv/services/playback_service.dart';
import 'package:nox_iptv/services/playlist_manager.dart';
import 'package:nox_iptv/services/profile_sync.dart';
import 'package:nox_iptv/services/storage_service.dart';
import 'package:nox_iptv/services/sync_device_choice.dart';
import 'package:nox_iptv/services/sync_parts.dart';
import 'package:nox_iptv/services/viewer_profile_service.dart';
import 'package:nox_iptv/widgets/tv_menu_tile.dart';
import 'package:nox_iptv/widgets/tv_switch_list_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sync extends CloudSyncService {
  _Sync(super.storage);
  final own = <String>{};
  List<String> older = const [];
  bool notReady = false;
  bool editable = true;
  bool mother = false;
  final choices = <String, SyncDeviceChoice>{};
  final removed = <(String, String)>[];
  final gives = <String>[];
  final returns = <String>[];

  @override
  SyncStatus get status => SyncStatus.on;
  @override
  String? get ownSlot => 'me';
  @override
  bool get isMothership => mother;
  @override
  bool hasOwnSync(String viewerId) => own.contains(viewerId);
  @override
  DateTime? profileLastSync(String viewerId) => null;
  @override
  Object? profileSyncError(String viewerId) => null;
  @override
  Future<List<String>> devicesWithoutProfileSyncs() async => older;
  @override
  Future<void> giveOwnSync(String viewerId) async {
    if (notReady) throw const ProfileSyncNotReady(['Den TV', '']);
    gives.add(viewerId);
    own.add(viewerId);
    notifyListeners();
  }

  @override
  Future<void> returnToHousehold(String viewerId) async {
    returns.add(viewerId);
    own.remove(viewerId);
    notifyListeners();
  }

  @override
  Future<List<ProfileDevice>> profileDevices(String viewerId) async => [
        ProfileDevice(
            slot: SyncDeviceSlot(id: 'me', seen: DateTime(2026, 12), you: true),
            off: const {},
            deviceOff: choiceOf('me').off,
            canEdit: editable),
        ProfileDevice(
            slot: SyncDeviceSlot(
                id: 'box',
                seen: DateTime(2026, 12),
                label: const SyncDeviceLabel(name: 'Living room', kind: 'tv')),
            off: const {},
            deviceOff: choiceOf('box').off,
            canEdit: editable),
      ];
  @override
  SyncDeviceChoice choiceOf(String slot) =>
      choices[slot] ?? const SyncDeviceChoice(profilesHidden: {});
  @override
  bool canEditProfileOn(String slot, String viewerId) => editable;
  @override
  bool canEdit(String slot) => mother || slot == 'me';
  @override
  Future<void> setProfilePartsOff(
      String slot, String viewerId, Set<SyncPart> off) async {
    final c = choiceOf(slot);
    choices[slot] =
        c.copyWith(offFor: {...c.offFor, viewerId: off}, by: 'me', at: 1);
    notifyListeners();
  }

  @override
  Future<void> removeProfileFrom(String slot, String viewerId) async {
    removed.add((slot, viewerId));
    notifyListeners();
  }
}

void main() {
  late _Sync sync;
  late ViewerProfileService viewers;
  late ParentalPin pin;

  String bellaId() => viewers.profiles.firstWhere((p) => p.name == 'Bella').id;

  Future<void> pump(WidgetTester tester,
      {Widget? home, bool bellaOwn = false, bool bella = true}) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.init();
    final prefs = AppPreferences(storage)..isTelevision = true;
    await prefs.init();
    final playlist = PlaylistManager(storage, CatalogDatabase());
    final playback = PlaybackService(storage, playlist);
    viewers = ViewerProfileService(storage, playlist, playback);
    if (bella) {
      await viewers.createProfile(
          name: 'Bella', colorIndex: 2, isRestricted: false);
    }
    pin = ParentalPin(storage);
    sync = _Sync(storage);
    if (bellaOwn) sync.own.add(bellaId());
    addTearDown(sync.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider.value(value: storage),
        ChangeNotifierProvider.value(value: prefs),
        ChangeNotifierProvider<CloudSyncService>.value(value: sync),
        ChangeNotifierProvider.value(value: viewers),
        Provider.value(value: pin),
      ],
      child: MaterialApp(
          theme: ThemeData.dark(), home: home ?? const SyncProfilesScreen()),
    ));
    await tester.pumpAndSettle();
  }

  Finder tile(String title) => find.widgetWithText(TvMenuTile, title);

  bool focused(WidgetTester tester, String title) =>
      tester.widget<TvMenuTile>(tile(title).last).focusNode!.hasFocus;

  Future<void> tap(WidgetTester tester, String title) async {
    await tester.ensureVisible(tile(title).last);
    await tester.tap(tile(title).last);
    await tester.pumpAndSettle();
  }

  testWidgets('Profiles: a card per profile, how each one syncs',
      (tester) async {
    await pump(tester, bellaOwn: true);
    expect(focused(tester, 'Main'), isTrue);
    expect(find.text('Syncs with the household'), findsOneWidget);
    // Two devices show Bella (the fake's list).
    expect(find.text('Its own sync · on 2 devices'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(tester, 'Bella'), isTrue);
  });

  testWidgets('with one profile the page still shows it', (tester) async {
    await pump(tester, bella: false);
    expect(tile('Main'), findsOneWidget);
    expect(tile('Bella'), findsNothing);
  });

  testWidgets('give own sync asks first (Cancel focused), then back again',
      (tester) async {
    await pump(tester);
    await tap(tester, 'Bella');
    expect(focused(tester, 'Devices'), isTrue);
    await tap(tester, 'Give Bella their own sync');
    expect(
        find.text(
            "Bella's favourites, history and look will sync on their own. Bella's devices join it by themselves."),
        findsOneWidget);
    expect(focused(tester, 'Cancel'), isTrue);
    await tap(tester, 'Cancel');
    expect(sync.gives, isEmpty);
    await tap(tester, 'Give Bella their own sync');
    await tap(tester, 'Give Bella their own sync');
    expect(sync.gives, [bellaId()]);
    expect(find.textContaining('Its own sync'), findsOneWidget);
    expect(focused(tester, 'Sync Bella with the household again'), isTrue);
    await tap(tester, 'Sync Bella with the household again');
    expect(focused(tester, 'Cancel'), isTrue);
    await tap(tester, 'Sync Bella with the household again');
    expect(sync.returns, [bellaId()]);
    expect(find.text('Syncs with the household'), findsOneWidget);
  });

  testWidgets('older devices: the update line instead of the button',
      (tester) async {
    await pump(tester);
    sync.older = const ['Den TV', ''];
    await tap(tester, 'Bella');
    expect(
        find.text('Update VesperTV on Den TV, a device first'), findsOneWidget);
    expect(tile('Give Bella their own sync'), findsNothing);
  });

  testWidgets('ProfileSyncNotReady says the same', (tester) async {
    await pump(tester);
    sync.notReady = true;
    await tap(tester, 'Bella');
    await tap(tester, 'Give Bella their own sync');
    await tap(tester, 'Give Bella their own sync');
    expect(
        find.text('Update VesperTV on Den TV, a device first'), findsOneWidget);
    expect(tile('Give Bella their own sync'), findsNothing);
    expect(focused(tester, 'Devices'), isTrue);
  });

  testWidgets('a Kids profile asks for the PIN first', (tester) async {
    await pump(tester);
    await pin.setPin('1234');
    await viewers.createProfile(name: 'Kid', colorIndex: 1, isRestricted: true);
    await tester.pumpAndSettle();
    await tap(tester, 'Kid');
    expect(find.text('Enter PIN'), findsOneWidget);
    expect(find.text('Give Kid their own sync'), findsNothing);
  });

  testWidgets('Devices: this device first; the parts for Bella there',
      (tester) async {
    await pump(tester);
    sync.choices['me'] =
        const SyncDeviceChoice(off: {SyncPart.sports}, profilesHidden: {});
    await tap(tester, 'Bella');
    await tap(tester, 'Devices');
    final rows = find.byType(TvMenuTile);
    expect(tester.widget<TvMenuTile>(rows.first).title, 'This device');
    expect(tile('Living room'), findsOneWidget);
    await tap(tester, 'This device');
    // Off for the whole device: shown off, says why, can't be turned on.
    final sports = find.byKey(const ValueKey('sync-profile-part-sports'));
    expect(tester.widget<TvSwitchListTile>(sports).value, isFalse);
    expect(find.text('Off for everyone on this device'), findsOneWidget);
    await tester.tap(sports);
    await tester.pumpAndSettle();
    expect(sync.choices['me']!.offFor, isEmpty);
    // Off for Bella only, then back on after the warning.
    final history = find.byKey(const ValueKey('sync-profile-part-history'));
    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(sync.choices['me']!.offFor[bellaId()], {SyncPart.history});
    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(
        find.text(
            "Bella's own Watch history on this device will be replaced by the synced one."),
        findsOneWidget);
    expect(focused(tester, 'Cancel'), isTrue);
    await tap(tester, 'Sync Watch history again');
    expect(sync.choices['me']!.offFor[bellaId()], isEmpty);
  });

  testWidgets('read-only when this device may not change it', (tester) async {
    await pump(tester);
    sync.editable = false;
    await tap(tester, 'Bella');
    await tap(tester, 'Devices');
    await tap(tester, 'Living room');
    expect(find.text('Change this on that device, or from the mother ship'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync-profile-part-history')));
    await tester.pumpAndSettle();
    expect(sync.choices['box']?.offFor ?? const {}, isEmpty);
  });

  testWidgets('Remove Bella from another device: confirm, Cancel focused',
      (tester) async {
    await pump(tester);
    sync.mother = true;
    await tap(tester, 'Bella');
    await tap(tester, 'Devices');
    await tap(tester, 'Living room');
    await tap(tester, 'Remove Bella from Living room');
    expect(focused(tester, 'Cancel'), isTrue);
    await tap(tester, 'Cancel');
    expect(sync.removed, isEmpty);
    await tap(tester, 'Remove Bella from Living room');
    await tap(tester, 'Remove Bella from Living room');
    expect(sync.removed, [('box', bellaId())]);
    // Back on Bella's devices.
    expect(find.text("Bella's devices"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
