// Settings > Sync, its own category (profile-first sync plan, step 1,
// 2026-12-17): off = one question + I have a code; on = the status (OK =
// Sync now), Add a device, This device, Devices, Advanced.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nox_iptv/screens/settings/settings_menu_screen.dart';
import 'package:nox_iptv/screens/settings/sync_screen.dart';
import 'package:nox_iptv/services/app_preferences.dart';
import 'package:nox_iptv/services/catalog_database.dart';
import 'package:nox_iptv/services/cloud_sync_service.dart';
import 'package:nox_iptv/services/playback_service.dart';
import 'package:nox_iptv/services/playlist_manager.dart';
import 'package:nox_iptv/services/viewer_profile_service.dart';
import 'package:nox_iptv/services/parental_pin.dart';
import 'package:nox_iptv/services/storage_service.dart';
import 'package:nox_iptv/widgets/setting_row.dart';
import 'package:nox_iptv/widgets/tv_menu_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sync extends CloudSyncService {
  _Sync(super.storage);
  SyncStatus state = SyncStatus.off;
  String? slot;
  DateTime? last;
  int syncs = 0;

  @override
  SyncStatus get status => state;
  @override
  String? get ownSlot => slot;
  @override
  DateTime? get lastSync => last;
  @override
  Future<void> stop() async {
    state = SyncStatus.off;
    notifyListeners();
  }

  @override
  Future<int> syncNow({bool pushLocal = true}) async {
    syncs++;
    notifyListeners();
    return 0;
  }
}

const _question = 'Who uses VesperTV on this device?';
const _haveCode = 'I have a code from another device';

void main() {
  Future<_Sync> pump(WidgetTester tester,
      {SyncStatus state = SyncStatus.off,
      String? slot,
      bool profiles = false}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.init();
    final prefs = AppPreferences(storage);
    await prefs.init();
    final sync = _Sync(storage)
      ..state = state
      ..slot = slot
      ..last = DateTime.now().subtract(const Duration(minutes: 2));
    addTearDown(sync.dispose);
    final playlist = PlaylistManager(storage, CatalogDatabase());
    final viewers = ViewerProfileService(
        storage, playlist, PlaybackService(storage, playlist));
    await tester.pumpWidget(MultiProvider(
      providers: [
        if (profiles) ChangeNotifierProvider.value(value: viewers),
        Provider.value(value: storage),
        ChangeNotifierProvider.value(value: prefs),
        ChangeNotifierProvider<CloudSyncService>.value(value: sync),
        Provider.value(value: ParentalPin(storage)),
      ],
      child: MaterialApp(
          theme: ThemeData.dark(), home: const SettingsMenuScreen()),
    ));
    await tester.pumpAndSettle();
    return sync;
  }

  Finder row(String title) => find.widgetWithText(SettingRow, title);

  Future<void> openSync(WidgetTester tester) async {
    await tester.tap(row('Sync').first);
    await tester.pumpAndSettle();
  }

  testWidgets('off: only the question and I have a code', (tester) async {
    await pump(tester);
    await openSync(tester);
    expect(row(_question), findsOneWidget);
    expect(row(_haveCode), findsOneWidget);
    for (final hidden in ['Add a device', 'This device', 'Devices']) {
      expect(row(hidden), findsNothing, reason: hidden);
    }
    // Only the Advanced category itself, not Sync's own row.
    expect(row('Advanced'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on: status, Add a device, This device, Devices, Advanced',
      (tester) async {
    final sync = await pump(tester, state: SyncStatus.on, slot: 'a');
    await openSync(tester);
    final status = row('In sync · 2 min ago');
    expect(status, findsOneWidget);
    for (final title in ['Add a device', 'This device', 'Devices']) {
      expect(row(title), findsOneWidget, reason: title);
    }
    // "Advanced" is also a category of its own: this one's under Sync.
    expect(row('Advanced'), findsNWidgets(2));
    expect(row(_question), findsNothing);
    // OK on the status = Sync now.
    await tester.tap(status);
    await tester.pumpAndSettle();
    expect(sync.syncs, 1);
    expect(tester.takeException(), isNull);
  });

  // CLAUDE.md §10: a page that closes itself leaves a focus target.
  // CLAUDE.md §10: what replaces the focused row leaves a focus target.
  testWidgets('Advanced > Stop syncing: the page shows the first question',
      (tester) async {
    await pump(tester, state: SyncStatus.on);
    await openSync(tester);
    await tester.tap(row('Advanced').last);
    await tester.pumpAndSettle();
    // The Sync page, on its Advanced tab.
    expect(find.byType(SyncScreen), findsOneWidget);
    final stop = find.widgetWithText(TvMenuTile, 'Stop syncing on this device');
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TvMenuTile>(find.widgetWithText(TvMenuTile, 'Cancel'))
            .focusNode!
            .hasFocus,
        isTrue);
    await tester.tap(stop.last);
    await tester.pumpAndSettle();
    // Off now: no tabs, the first question with Just me focused.
    expect(find.byType(SyncScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('sync-tab-advanced')), findsNothing);
    expect(find.text(_question), findsOneWidget);
    expect(
        tester
            .widget<TvMenuTile>(find.widgetWithText(TvMenuTile, 'Just me'))
            .focusNode!
            .hasFocus,
        isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on, with profiles: a Profiles row after This device',
      (tester) async {
    await pump(tester, state: SyncStatus.on, slot: 'a', profiles: true);
    await openSync(tester);
    final profilesRows = find.descendant(
        of: find.byType(SettingRow),
        matching: find.text(
            "Each person's favourites, history and look, and the devices they use."));
    expect(profilesRows, findsOneWidget);
    expect(tester.getTopLeft(profilesRows).dy,
        greaterThan(tester.getTopLeft(row('This device')).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on without a place of its own and one profile: no This device',
      (tester) async {
    await pump(tester, state: SyncStatus.on);
    await openSync(tester);
    expect(row('Add a device'), findsOneWidget);
    expect(row('This device'), findsNothing);
  });

  testWidgets('the question opens three answers, Just me focused',
      (tester) async {
    await pump(tester);
    await openSync(tester);
    await tester.tap(row(_question));
    await tester.pumpAndSettle();
    final justMe = find.widgetWithText(TvMenuTile, 'Just me');
    expect(justMe, findsOneWidget);
    expect(tester.widget<TvMenuTile>(justMe).focusNode!.hasFocus, isTrue);
    expect(find.widgetWithText(TvMenuTile, 'My household'), findsOneWidget);
    expect(find.widgetWithText(TvMenuTile, _haveCode), findsOneWidget);
    expect(find.byType(SyncScreen), findsOneWidget);
  });

  testWidgets('Backup & devices no longer has a Sync row', (tester) async {
    await pump(tester);
    await tester.tap(row('Backup & devices'));
    await tester.pumpAndSettle();
    expect(row('Transfer to another device'), findsOneWidget);
    expect(
        find.text('Keep your setup and watch progress together across devices'),
        findsNothing);
  });

  testWidgets('Settings search still finds sync', (tester) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sync');
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-sync')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-sync_join')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
