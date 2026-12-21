import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sofer_vmone/backup_service.dart';
import 'package:sofer_vmone/l10n/app_localizations.dart';
import 'package:sofer_vmone/room/room_models.dart';
import 'package:sofer_vmone/room/scribe_room_backup.dart';
import 'package:sofer_vmone/room/scribe_room_banner.dart';
import 'package:sofer_vmone/room/scribe_room_repository.dart';
import 'package:sofer_vmone/room/scribe_room_runtime.dart';
import 'package:sofer_vmone/room/scribe_room_settings_screen.dart';
import 'package:sofer_vmone/room/sqlite_profile_store.dart';
import 'package:sofer_vmone/storage_service.dart';

void main() {
  group('Scribe Room configuration', () {
    test('round-trips profiles and keeps paused scribes out of auto-open', () {
      final config = ScribeRoomConfig(
        enabled: true,
        primaryId: 'p1',
        profiles: [
          ScribeRoomProfile(
            id: 'p1',
            name: 'דוד',
            createdAt: DateTime(2026, 12, 21),
          ),
          ScribeRoomProfile(
            id: 'p2',
            name: 'יוסי',
            autoOpen: false,
            createdAt: DateTime(2026, 12, 21),
          ),
          ScribeRoomProfile(
            id: 'p3',
            name: 'משה',
            createdAt: DateTime(2026, 12, 21),
          ),
        ],
      );
      final decoded = ScribeRoomConfig.decode(config.encode());
      expect(decoded.enabled, isTrue);
      expect(decoded.primary?.name, 'דוד');
      expect(decoded.autoOpenProfiles.map((p) => p.name), ['דוד', 'משה']);
      expect(decoded.pausedProfiles.map((p) => p.name), ['יוסי']);
      expect(decoded.byId('p2')?.isPaused, isTrue);
    });

    test('primary can never be paused; duplicate names are rejected', () {
      final pausedPrimary = ScribeRoomConfig(
        enabled: true,
        primaryId: 'p1',
        profiles: [
          ScribeRoomProfile(
            id: 'p1',
            name: 'דוד',
            autoOpen: false,
            createdAt: DateTime(2026, 12, 21),
          ),
        ],
      ).normalized();
      expect(pausedPrimary.primary?.autoOpen, isTrue);

      expect(
        () => ScribeRoomConfig(
          enabled: true,
          primaryId: 'p1',
          profiles: [
            ScribeRoomProfile(
              id: 'p1',
              name: 'דוד',
              createdAt: DateTime(2026, 12, 21),
            ),
            ScribeRoomProfile(
              id: 'p2',
              name: ' דוד ',
              createdAt: DateTime(2026, 12, 21),
            ),
          ],
        ).normalized(),
        throwsFormatException,
      );
    });
  });

  group('Scribe Room tile layout', () {
    test('two scribes sit side by side', () {
      final tiles = ScribeRoomLayout.tiles(
        available: const Size(1920, 1080),
        count: 2,
      );
      expect(tiles, hasLength(2));
      expect(tiles[0].top, tiles[1].top);
      expect(tiles[0].left, 0);
      expect(tiles[1].left, tiles[0].right);
      expect(tiles[0].width + tiles[1].width, 1920);
      expect(tiles[0].height, 1080);
      expect(tiles[0].overlaps(tiles[1]), isFalse);
    });

    test('four scribes use a readable 2x2 grid', () {
      final tiles = ScribeRoomLayout.tiles(
        available: const Size(1920, 1080),
        count: 4,
      );
      expect(tiles, hasLength(4));
      expect(tiles[0].size, const Size(960, 540));
      expect(tiles[1].left, 960);
      expect(tiles[2].top, 540);
      for (var i = 0; i < tiles.length; i++) {
        for (var j = i + 1; j < tiles.length; j++) {
          expect(tiles[i].overlaps(tiles[j]), isFalse);
        }
        expect(tiles[i].left >= 0 && tiles[i].top >= 0, isTrue);
        expect(tiles[i].right <= 1920 && tiles[i].bottom <= 1080, isTrue);
      }
    });

    test('tiles respect origin and cover every requested window', () {
      final tiles = ScribeRoomLayout.tiles(
        available: const Size(1366, 728),
        origin: const Offset(10, 20),
        count: 3,
      );
      expect(tiles, hasLength(3));
      expect(tiles.first.left, 10);
      expect(tiles.first.top, 20);
      for (final tile in tiles) {
        expect(tile.width > 0 && tile.height > 0, isTrue);
        expect(tile.left >= 10 && tile.top >= 20, isTrue);
        expect(tile.right <= 1376 && tile.bottom <= 748, isTrue);
      }
    });
  });

  group('Per-scribe SQLite store', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('sofer_room_store_');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('stores typed values, commits transactions and rolls back failures',
        () async {
      final dir = Directory('${temp.path}/one');
      var store = await SqliteProfileStore.open(dir, profileId: 'one');
      await store.setString('projects', '[{"id":"p"}]');
      await store.setString('sofer_name', 'דוד');
      await store.setBool('smart_workflow_enabled', true);
      await store.setInt('day_rollover_hour', 3);
      expect(store.getString('projects'), '[{"id":"p"}]');
      expect(store.getBool('smart_workflow_enabled'), isTrue);
      expect(store.getInt('day_rollover_hour'), 3);
      // A wrong typed accessor must not silently reinterpret another value.
      expect(store.getString('day_rollover_hour'), isNull);
      expect(store.getInt('sofer_name'), isNull);

      await store.transaction((prefs) async {
        await prefs.setString('sofer_name', 'יוסי');
        await prefs.setInt('day_rollover_hour', 5);
      });
      expect(store.getString('sofer_name'), 'יוסי');
      expect(store.getInt('day_rollover_hour'), 5);

      await expectLater(
        store.transaction((prefs) async {
          await prefs.setString('sofer_name', 'טעות');
          await prefs.setInt('day_rollover_hour', 9);
          throw StateError('abort');
        }),
        throwsStateError,
      );
      expect(store.getString('sofer_name'), 'יוסי');
      expect(store.getInt('day_rollover_hour'), 5);

      await store.setString('sofer_name', 'משה');
      await store.close();

      store = await SqliteProfileStore.open(dir, profileId: 'one');
      expect(store.getString('sofer_name'), 'משה');
      expect(store.getInt('day_rollover_hour'), 5);
      expect(store.snapshot().keys,
          containsAll(['projects', 'sofer_name', 'smart_workflow_enabled']));
      await store.close();
    });

    test('isolates two profiles and refuses a duplicate open', () async {
      final dirA = Directory('${temp.path}/a');
      final dirB = Directory('${temp.path}/b');
      final a = await SqliteProfileStore.open(dirA, profileId: 'a');
      final b = await SqliteProfileStore.open(dirB, profileId: 'b');
      await a.setString('sofer_name', 'דוד');
      await a.setString('projects', '[1]');
      await b.setString('sofer_name', 'יוסי');
      await b.setString('projects', '[]');

      expect(a.getString('sofer_name'), 'דוד');
      expect(b.getString('sofer_name'), 'יוסי');
      expect(b.getString('projects'), '[]');

      await expectLater(
        SqliteProfileStore.open(dirA, profileId: 'a'),
        throwsA(isA<ProfileInUseException>()),
      );
      await a.close();
      final reopened =
          await SqliteProfileStore.open(dirA, profileId: 'a');
      expect(reopened.getString('projects'), '[1]');
      await reopened.close();
      await b.close();
    });
  });

  group('Scribe Room migration and management', () {
    late Directory temp;
    late ScribeRoomRepository repo;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('sofer_room_repo_');
      repo = ScribeRoomRepository(Directory('${temp.path}/room'));
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('moves existing data to the primary profile and starts others empty',
        () async {
      final legacy = <String, Object?>{
        'projects': '[{"id":"project-1","name":"סת"}]',
        'history': '[{"id":"entry-1"}]',
        'sofer_name': 'דוד',
        'app_language': 'he',
        'app_theme': 'klaf',
        'smart_workflow_enabled': true,
        'day_rollover_hour': 3,
        'unrelated_number': 17,
      };
      final config = await repo.enableRoom(
        primaryName: 'דוד',
        additionalNames: ['יוסי'],
        legacySnapshot: legacy,
      );
      expect(config.enabled, isTrue);
      expect(config.profiles, hasLength(2));
      expect(config.primary?.name, 'דוד');
      expect(config.profiles.map((p) => p.name), ['דוד', 'יוסי']);
      expect(config.autoOpenProfiles.map((p) => p.name), ['דוד', 'יוסי']);

      final primaryId = config.primaryId!;
      final secondary = config.profiles.firstWhere((p) => p.id != primaryId);
      final primary = await repo.openProfile(primaryId);
      try {
        expect(primary.getString('projects'), legacy['projects']);
        expect(primary.getString('history'), legacy['history']);
        expect(primary.getBool('smart_workflow_enabled'), isTrue);
        expect(primary.getInt('day_rollover_hour'), 3);
        expect(primary.getInt('unrelated_number'), 17);
      } finally {
        await primary.close();
      }
      final other = await repo.openProfile(secondary.id);
      try {
        expect(other.getString('sofer_name'), 'יוסי');
        expect(other.getString('app_language'), 'he');
        expect(other.getString('app_theme'), 'klaf');
        expect(other.getBool('onboarding_seen'), isTrue);
        expect(other.getString('projects'), isNull);
        expect(other.getString('history'), isNull);
        expect(other.getBool('smart_workflow_enabled'), isNull);
      } finally {
        await other.close();
      }
      final reloaded = await repo.load();
      expect(reloaded.enabled, isTrue);
      expect(reloaded.profiles, hasLength(2));
      await expectLater(
        repo.enableRoom(
          primaryName: 'אחר',
          additionalNames: const [],
          legacySnapshot: const {},
        ),
        throwsA(isA<ScribeRoomAlreadyEnabledException>()),
      );
    });

    test('validates names and leaves no room behind after a failed migration',
        () async {
      await expectLater(
        repo.enableRoom(
          primaryName: 'דוד',
          additionalNames: ['דוד'],
          legacySnapshot: const {},
        ),
        throwsA(isA<ScribeRoomException>()),
      );
      expect((await repo.load()).enabled, isFalse);
      expect(await repo.profilesRoot.exists(), isFalse);

      final config = await repo.enableRoom(
        primaryName: 'דוד',
        additionalNames: const [],
        legacySnapshot: const {'sofer_name': ''},
      );
      final primary = await repo.openProfile(config.primaryId!);
      expect(primary.getString('sofer_name'), 'דוד');
      await primary.close();
    });

    test('primary-only management, pausing and adding profiles', () async {
      final config = await repo.enableRoom(
        primaryName: 'דוד',
        additionalNames: ['יוסי'],
        legacySnapshot: const {'sofer_name': 'דוד'},
      );
      final primaryId = config.primaryId!;
      final secondary = config.profiles.firstWhere((p) => p.id != primaryId);

      await expectLater(
        repo.addProfile('משה', asPrimary: false),
        throwsA(isA<ScribeRoomPermissionException>()),
      );
      await expectLater(
        repo.setAutoOpen(secondary.id, false, asPrimary: false),
        throwsA(isA<ScribeRoomPermissionException>()),
      );
      await expectLater(
        repo.setAutoOpen(primaryId, false, asPrimary: true),
        throwsA(isA<ScribeRoomException>()),
      );

      var updated =
          await repo.setAutoOpen(secondary.id, false, asPrimary: true);
      expect(updated.autoOpenProfiles.map((p) => p.name), ['דוד']);
      expect(updated.byId(secondary.id)?.isPaused, isTrue);
      updated =
          await repo.setAutoOpen(secondary.id, true, asPrimary: true);
      expect(updated.autoOpenProfiles.map((p) => p.name), ['דוד', 'יוסי']);

      updated = await repo.renameProfile(secondary.id, 'יוסף', asPrimary: true);
      expect(updated.byId(secondary.id)?.name, 'יוסף');
      final secondaryStore = await repo.openProfile(secondary.id);
      try {
        expect(secondaryStore.getString('sofer_name'), 'יוסף');
      } finally {
        await secondaryStore.close();
      }
      await expectLater(
        repo.renameProfile(secondary.id, 'דוד', asPrimary: true),
        throwsA(isA<ScribeRoomException>()),
      );

      updated = await repo.addProfile('משה', asPrimary: true);
      expect(updated.profiles, hasLength(3));
      expect(updated.profiles.last.autoOpen, isTrue);
      final third = await repo.openProfile(updated.profiles.last.id);
      try {
        expect(third.getString('sofer_name'), 'משה');
      } finally {
        await third.close();
      }
    });

    test('manages scribes while the primary window is open', () async {
      final config = await repo.enableRoom(
        primaryName: 'דוד',
        additionalNames: ['יוסי'],
        legacySnapshot: const {'sofer_name': 'דוד', 'app_language': 'yi'},
      );
      final primaryId = config.primaryId!;
      final open = await repo.openProfile(primaryId);
      addTearDown(open.close);

      // A refused addition leaves no directory behind.
      await expectLater(repo.addProfile('משה', asPrimary: true),
          throwsA(isA<ProfileInUseException>()));
      expect(await repo.profilesRoot.list().length, 2);

      final updated =
          await repo.addProfile('משה', asPrimary: true, openStore: open);
      final third = await repo.openProfile(updated.profiles.last.id);
      expect(third.getString('sofer_name'), 'משה');
      expect(third.getString('app_language'), 'yi');
      await third.close();

      await repo.renameProfile(primaryId, 'דויד',
          asPrimary: true, openStore: open);
      expect(open.getString('sofer_name'), 'דויד');
    });

    test('an update waits for the other scribes and names whoever stays open',
        () async {
      final config = await repo.enableRoom(
        primaryName: 'דוד',
        additionalNames: ['יוסי'],
        legacySnapshot: const {},
      );
      expect(await ScribeRoomRuntime.closeOthersForUpdate(), isEmpty);
      ScribeRoomRuntime.repository = repo;
      ScribeRoomRuntime.session =
          ScribeRoomSession(profile: config.primary!, isPrimary: true);
      addTearDown(ScribeRoomRuntime.resetForTesting);
      final other = await repo.openProfile(config.profiles.last.id);
      expect(
          await ScribeRoomRuntime.closeOthersForUpdate(
              timeout: const Duration(milliseconds: 300)),
          ['יוסי']);
      Timer(const Duration(milliseconds: 300), other.close);
      expect(await ScribeRoomRuntime.closeOthersForUpdate(), isEmpty);
    });

    test('whole-room backup contains a valid standard backup for every scribe',
        () async {
      final config = await repo.enableRoom(
        primaryName: 'דוד',
        additionalNames: ['יוסי'],
        legacySnapshot: const {
          'projects': '[{"id":"p1","name":"סת"}]',
          'history': '[{"id":"h1"}]',
          'sofer_name': 'דוד',
          'app_language': 'he',
        },
      );
      final bytes = await ScribeRoomBackup.exportZip(repo);
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, containsAll(['manifest.json', 'scribe_room.json']));
      for (final profile in config.profiles) {
        expect(names, contains('profile-${profile.id}.json'));
      }
      final roomJson = jsonDecode(
              utf8.decode(archive.findFile('scribe_room.json')!.content as List<int>))
          as Map<String, dynamic>;
      expect(roomJson['primaryId'], config.primaryId);
      expect((roomJson['profiles'] as List).length, 2);

      final primaryId = config.primaryId!;
      final primaryFile = archive.findFile('profile-$primaryId.json')!;
      final primaryBackup = jsonDecode(
              utf8.decode(primaryFile.content as List<int>))
          as Map<String, dynamic>;
      final checksum = primaryBackup.remove('checksum');
      expect(checksum,
          sha256.convert(utf8.encode(jsonEncode(primaryBackup))).toString());
      expect((primaryBackup['projects'] as List).length, 1);

      final secondary =
          config.profiles.firstWhere((p) => p.id != primaryId);
      final secondaryFile = archive.findFile('profile-${secondary.id}.json')!;
      final secondaryBackup = jsonDecode(
              utf8.decode(secondaryFile.content as List<int>))
          as Map<String, dynamic>;
      expect((secondaryBackup['projects'] as List), isEmpty);
      expect((secondaryBackup['settings'] as Map)['sofer_name'], 'יוסי');
    });
  });

  group('Scribe Room integration seams', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('sofer_room_ui_');
      SharedPreferences.setMockInitialValues({});
      StorageService.demoStore = null;
      StorageService.activeProfileBackupSuffix = null;
      StorageService.onChanged = null;
    });

    tearDown(() async {
      StorageService.demoStore = null;
      StorageService.activeProfileBackupSuffix = null;
      StorageService.onChanged = null;
      ScribeRoomRuntime.session = null;
      ScribeRoomRuntime.hiddenCount.value = 0;
      await ScribeRoomRuntime.resetForTesting();
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('live automatic backup uses a separate file per profile', () async {
      StorageService.demoStore =
          MemoryStore({'auto_backup_folder': temp.path});
      StorageService.activeProfileBackupSuffix = 'scribe_david';
      expect(await BackupService.instance.writeAutoBackup(), isTrue);
      final ownFile = File('${temp.path}${Platform.pathSeparator}'
          'sofer-vmone-live-scribe_david.json');
      final sharedFile = File('${temp.path}${Platform.pathSeparator}'
          '${BackupService.liveBackupFileName}');
      expect(await ownFile.exists(), isTrue);
      expect(await sharedFile.exists(), isFalse);
      expect(ownFile.path, isNot(sharedFile.path));
      expect(BackupService.instance.autoBackupFileName(DateTime(2026)),
          ownFile.uri.pathSegments.last);
    });

    testWidgets('settings screen shows the enable action when room is off',
        (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = ScribeRoomRepository(Directory('${temp.path}/ui-off'));
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('he'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ScribeRoomSettingsScreen(
          repository: repo,
          initialConfig: ScribeRoomConfig.disabled,
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('scribe-room-enable')), findsOneWidget);
      expect(find.text('חדר סופרים'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('settings screen shows primary management and read-only view',
        (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = ScribeRoomRepository(Directory('${temp.path}/ui-on'));
      final config = await tester.runAsync(() => repo.enableRoom(
            primaryName: 'דוד',
            additionalNames: ['יוסי'],
            legacySnapshot: const {'sofer_name': 'דוד'},
          ));
      ScribeRoomRuntime.session = ScribeRoomSession(
        profile: config!.primary!,
        isPrimary: true,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('he'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ScribeRoomSettingsScreen(
          repository: repo,
          initialConfig: config,
        ),
      ));
      await tester.pump();
      expect(find.text('דוד'), findsOneWidget);
      expect(find.text('יוסי'), findsOneWidget);
      expect(find.byKey(const ValueKey('scribe-room-add-profile')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('scribe-room-backup-all')), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
      expect(tester.takeException(), isNull);

      ScribeRoomRuntime.session = ScribeRoomSession(
        profile: config.profiles.firstWhere((p) => p.name == 'יוסי'),
        isPrimary: false,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('he'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ScribeRoomSettingsScreen(
          repository: repo,
          initialConfig: config,
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('scribe-room-add-profile')),
          findsNothing);
      expect(
          find.byKey(const ValueKey('scribe-room-backup-all')), findsNothing);
      expect(find.byType(Switch), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('banner shows the large scribe name and primary controls',
        (tester) async {
      ScribeRoomRuntime.session = ScribeRoomSession(
        profile: ScribeRoomProfile(
          id: 'p1',
          name: 'דוד הכהן',
          createdAt: DateTime(2026, 12, 21),
        ),
        isPrimary: true,
        tile: null,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('he'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(
          appBar: null,
          body: SizedBox(
            height: 80,
            child: ScribeRoomProfileBanner(),
          ),
        ),
      ));
      await tester.pump();
      final name = find.byKey(const ValueKey('scribe-room-profile-name'));
      expect(name, findsOneWidget);
      expect(tester.widget<Text>(name).data, 'דוד הכהן');
      expect(tester.widget<Text>(name).style?.fontSize, greaterThanOrEqualTo(24));
      expect(find.byKey(const ValueKey('scribe-room-banner-open-all')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('scribe-room-banner-only-me')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('scribe-room-banner-arrange')),
          findsOneWidget);
    });

    test('primary launch opens active profiles only with tiled bounds',
        () async {
      final roomRepo = ScribeRoomRepository(Directory('${temp.path}/launch'));
      final config = await roomRepo.enableRoom(
        primaryName: 'דוד',
        additionalNames: ['יוסי', 'משה'],
        legacySnapshot: const {'sofer_name': 'דוד'},
      );
      final primaryId = config.primaryId!;
      final yossi =
          config.profiles.firstWhere((p) => p.name == 'יוסי');
      final moshe =
          config.profiles.firstWhere((p) => p.name == 'משה');
      await roomRepo.setAutoOpen(yossi.id, false, asPrimary: true);

      final calls = <List<String>>[];
      ScribeRoomRuntime.repository = roomRepo;
      ScribeRoomRuntime.session = ScribeRoomSession(
        profile: config.primary!,
        isPrimary: true,
      );
      ScribeRoomRuntime.debugAvailableDisplay = const Size(1920, 1080);
      ScribeRoomRuntime.debugProfileLauncher =
          (executable, arguments) async {
        calls.add(arguments);
      };
      await ScribeRoomRuntime.launchAutoProfiles();
      expect(calls, hasLength(1));
      final parsed = ScribeRoomArguments.parse(calls.single);
      expect(parsed.profileId, moshe.id);
      expect(parsed.profileId, isNot(yossi.id));
      expect(parsed.profileId, isNot(primaryId));
      expect(parsed.bounds, isNotNull);
      expect(parsed.bounds!.width, closeTo(960, 0.01));
      expect(parsed.bounds!.height, closeTo(1080, 0.01));

      // A paused profile can still be opened manually by the primary.
      calls.clear();
      await ScribeRoomRuntime.openProfile(yossi.id);
      expect(calls, hasLength(1));
      expect(ScribeRoomArguments.parse(calls.single).profileId, yossi.id);
      await ScribeRoomRuntime.resetForTesting();
    });

    testWidgets('banner hides room controls for non-primary scribes',
        (tester) async {
      ScribeRoomRuntime.session = ScribeRoomSession(
        profile: ScribeRoomProfile(
          id: 'p2',
          name: 'יוסי',
          createdAt: DateTime(2026, 12, 21),
        ),
        isPrimary: false,
        tile: null,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('he'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(
          body: SizedBox(
            height: 80,
            child: ScribeRoomProfileBanner(),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('יוסי'), findsOneWidget);
      expect(find.byKey(const ValueKey('scribe-room-banner-only-me')),
          findsNothing);
    });
  });
}
