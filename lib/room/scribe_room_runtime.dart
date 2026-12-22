import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../backup_service.dart';
import '../platform_support.dart';
import '../storage_service.dart';
import 'room_models.dart';
import 'scribe_room_repository.dart';
import 'sqlite_profile_store.dart';

/// Arguments passed by the primary window when it starts a scribe process.
class ScribeRoomArguments {
  final String? profileId;
  final Rect? bounds;

  const ScribeRoomArguments({this.profileId, this.bounds});

  static ScribeRoomArguments parse(List<String> args) {
    String? profileId;
    Rect? bounds;
    for (final arg in args) {
      if (arg.startsWith('--scribe-room-profile=')) {
        final value = arg.substring('--scribe-room-profile='.length).trim();
        if (value.isNotEmpty) profileId = value;
      } else if (arg.startsWith('--scribe-room-bounds=')) {
        final parts = arg
            .substring('--scribe-room-bounds='.length)
            .split(',')
            .map((part) => double.tryParse(part.trim()))
            .toList();
        if (parts.length == 4 && parts.every((value) => value != null)) {
          final left = parts[0]!;
          final top = parts[1]!;
          final width = parts[2]!;
          final height = parts[3]!;
          if (width > 0 && height > 0) {
            bounds = Rect.fromLTWH(left, top, width, height);
          }
        }
      }
    }
    return ScribeRoomArguments(profileId: profileId, bounds: bounds);
  }
}

class ScribeRoomSession {
  final ScribeRoomProfile profile;
  final bool isPrimary;
  final Rect? tile;

  const ScribeRoomSession({
    required this.profile,
    required this.isPrimary,
    this.tile,
  });
}

class _RuntimeEntry {
  final int port;
  final int pid;
  final String profileId;
  final String name;
  final bool isPrimary;

  const _RuntimeEntry({
    required this.port,
    required this.pid,
    required this.profileId,
    required this.name,
    required this.isPrimary,
  });

  Map<String, dynamic> toJson() => {
        'port': port,
        'pid': pid,
        'profileId': profileId,
        'name': name,
        'isPrimary': isPrimary,
      };

  static _RuntimeEntry? fromJson(Object? value) {
    if (value is! Map) return null;
    final port = value['port'];
    final pid = value['pid'];
    final profileId = value['profileId'];
    final name = value['name'];
    if (port is! int || pid is! int || profileId is! String) return null;
    return _RuntimeEntry(
      port: port,
      pid: pid,
      profileId: profileId,
      name: name is String ? name : profileId,
      isPrimary: value['isPrimary'] == true,
    );
  }
}

/// Runtime for Scribe Room mode. Only Windows enters this file. Each profile is
/// its own OS process with its own database lock; local loopback HTTP is used
/// solely for window commands between those processes.
class ScribeRoomRuntime {
  static ScribeRoomSession? session;
  static ScribeRoomRepository? repository;
  static SqliteProfileStore? profileStore;
  static Rect? startupTile;
  static bool shouldExit = false;
  static HttpServer? _commandServer;
  static Set<String> _hiddenByPrimary = <String>{};

  /// Number of scribe windows currently hidden by the primary window.
  static final ValueNotifier<int> hiddenCount = ValueNotifier<int>(0);

  /// Test seam: when set, launches a profile through this callback instead of
  /// starting the packaged executable.
  @visibleForTesting
  static Future<void> Function(String executable, List<String> arguments)?
      debugProfileLauncher;

  /// Test seam: avoids the desktop display plugin when arranging windows.
  @visibleForTesting
  static Size? debugAvailableDisplay;

  static bool get isRoomMode => session != null;
  static bool get isPrimary => session?.isPrimary ?? false;
  static ScribeRoomProfile? get currentProfile => session?.profile;

  /// The room repository, also available while room mode is still off (the
  /// settings screen uses it to enable the room for the first time).
  static Future<ScribeRoomRepository> repositoryForSettings() async {
    final existing = repository;
    if (existing != null) return existing;
    // A demo keeps its records in memory; a room enabled from it must not
    // reach the folder the writer's own app opens.
    final support = StorageService.demoStore != null
        ? await Directory.systemTemp.createTemp('sofer-demo-')
        : await getApplicationSupportDirectory();
    return ScribeRoomRepository(
      Directory('${support.path}${Platform.pathSeparator}scribe_room'),
    );
  }

  /// Keeps the primary window's large banner in step after a rename.
  static Future<void> updateCurrentProfileName(String name) async {
    final current = session;
    if (current == null) return;
    session = ScribeRoomSession(
      profile: current.profile.copyWith(name: name),
      isPrimary: current.isPrimary,
      tile: current.tile,
    );
    try {
      await windowManager.setTitle('סופר ומונה — $name');
    } catch (_) {}
  }

  /// Called from main before the first frame. Returns without touching storage
  /// in ordinary single-scribe mode, on Android, and in demo/test builds.
  static Future<void> boot(List<String> args) async {
    if (!PlatformSupport.isWindows) return;
    if (StorageService.demoStore != null ||
        StorageService.browserAccountStore != null) {
      return;
    }
    final parsed = ScribeRoomArguments.parse(args);
    final repo = await repositoryForSettings();
    ScribeRoomConfig config;
    try {
      config = await repo.load();
    } catch (error) {
      throw ScribeRoomException('Cannot read Scribe Room configuration: $error');
    }
    if (!config.enabled) {
      repository = null;
      return;
    }
    repository = repo;
    final primaryId = config.primaryId;
    if (primaryId == null) {
      throw const ScribeRoomException('Scribe Room primary is missing');
    }

    if (parsed.profileId != null) {
      final profile = config.byId(parsed.profileId!);
      if (profile == null) {
        throw ScribeRoomException('Unknown scribe profile: ${parsed.profileId}');
      }
      try {
        await _attach(repo, profile, isPrimary: false, tile: parsed.bounds);
      } on ProfileInUseException {
        shouldExit = true;
      }
      return;
    }

    final primary = config.byId(primaryId);
    if (primary == null) {
      throw const ScribeRoomException('Scribe Room primary profile is missing');
    }
    final tiles = await _tilesFor(config.autoOpenProfiles);
    final index = config.autoOpenProfiles.indexWhere((p) => p.id == primary.id);
    final primaryTile =
        tiles.isEmpty ? null : tiles[index < 0 ? 0 : index];
    try {
      await _attach(repo, primary, isPrimary: true, tile: primaryTile);
    } on ProfileInUseException {
      // The room is already running. A second launch must not create a
      // duplicate window or database; ask the running primary window to show
      // the room again instead, then let this short-lived process exit.
      await _requestShowAll(primary.id);
      shouldExit = true;
    }
  }

  static Future<void> _requestShowAll(String primaryId) async {
    final repo = repository;
    if (repo == null) return;
    try {
      final file = _runtimeFile(repo, primaryId);
      if (!await file.exists()) return;
      final entry = _RuntimeEntry.fromJson(
          jsonDecode(await file.readAsString()));
      if (entry == null) return;
      final client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 700);
      try {
        final request = await client.postUrl(
          Uri.parse('http://127.0.0.1:${entry.port}/command'),
        );
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode({'action': 'showAll'}));
        final response =
            await request.close().timeout(const Duration(seconds: 2));
        await response.drain<void>();
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      // The old process may be shutting down; exiting cleanly is enough.
    }
  }

  static Future<void> _attach(
    ScribeRoomRepository repo,
    ScribeRoomProfile profile, {
    required bool isPrimary,
    required Rect? tile,
  }) async {
    final store = await repo.openProfile(profile.id);
    StorageService.activeProfileStore = store;
    StorageService.activeProfileBackupSuffix = profile.id;
    profileStore = store;
    startupTile = tile;
    session = ScribeRoomSession(
      profile: profile,
      isPrimary: isPrimary,
      tile: tile,
    );
    await _startCommandServer(repo, profile, isPrimary: isPrimary);
  }

  static Future<List<Rect>> _tilesFor(List<ScribeRoomProfile> profiles) async {
    if (profiles.isEmpty) return const [];
    try {
      final debugDisplay = debugAvailableDisplay;
      final Size available;
      if (debugDisplay != null) {
        available = debugDisplay;
      } else {
        final display = await screenRetriever.getPrimaryDisplay();
        available = display.visibleSize ?? display.size;
      }
      return ScribeRoomLayout.tiles(
        available: available,
        count: profiles.length,
      );
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _startCommandServer(
    ScribeRoomRepository repo,
    ScribeRoomProfile profile, {
    required bool isPrimary,
  }) async {
    try {
      await repo.runtimeRoot.create(recursive: true);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _commandServer = server;
      final entry = _RuntimeEntry(
        port: server.port,
        pid: pid,
        profileId: profile.id,
        name: profile.name,
        isPrimary: isPrimary,
      );
      await _runtimeFile(repo, profile.id)
          .writeAsString(jsonEncode(entry.toJson()), flush: true);
      server.listen((request) async {
        final response = request.response;
        try {
          if (request.method == 'POST' && request.uri.path == '/backup') {
            final content = await BackupService.instance
                .buildBackupJson(waitForLocalWrites: true);
            response.statusCode = HttpStatus.ok;
            response.headers.contentType = ContentType.json;
            response.write(content);
            await response.close();
            return;
          }
          if (request.method != 'POST' || request.uri.path != '/command') {
            response.statusCode = HttpStatus.notFound;
            await response.close();
            return;
          }
          final text = await utf8.decoder.bind(request).join();
          final decoded = jsonDecode(text);
          final command =
              decoded is Map ? Map<String, dynamic>.from(decoded) : null;
          final ok = await _applyCommand(command);
          response.statusCode = ok ? HttpStatus.ok : HttpStatus.badRequest;
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode({'ok': ok}));
        } catch (error) {
          response.statusCode = HttpStatus.internalServerError;
          response.write(jsonEncode({'ok': false, 'error': '$error'}));
        } finally {
          await response.close();
        }
      });
    } catch (error) {
      debugPrint('Scribe Room command server could not start: $error');
    }
  }

  static Future<bool> _applyCommand(Map<String, dynamic>? command) async {
    if (command == null) return false;
    final action = command['action'];
    switch (action) {
      case 'ping':
        return true;
      case 'showAll':
        Future<void>.microtask(() async {
          try {
            await windowManager.show();
            await windowManager.restore();
            await windowManager.focus();
          } catch (_) {}
          await restoreAll();
        });
        return true;
      case 'minimize':
        await windowManager.minimize();
        return true;
      case 'restore':
        await windowManager.show();
        await windowManager.restore();
        await windowManager.focus();
        return true;
      case 'bounds':
        final rect = _rectFromJson(command['bounds']);
        if (rect == null) return false;
        await windowManager.setBounds(rect);
        return true;
      case 'close':
        final currentId = session?.profile.id;
        if (currentId != null && repository != null) {
          try {
            final file = _runtimeFile(repository!, currentId);
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }
        Timer(const Duration(milliseconds: 80), () async {
          try {
            await windowManager.close();
          } catch (_) {
            exit(0);
          }
        });
        return true;
      default:
        return false;
    }
  }

  static Rect? _rectFromJson(Object? value) {
    if (value is! Map) return null;
    final left = value['left'];
    final top = value['top'];
    final width = value['width'];
    final height = value['height'];
    if (left is! num || top is! num || width is! num || height is! num) {
      return null;
    }
    if (width <= 0 || height <= 0) return null;
    return Rect.fromLTWH(
        left.toDouble(), top.toDouble(), width.toDouble(), height.toDouble());
  }

  static Map<String, dynamic> _rectToJson(Rect rect) => {
        'left': rect.left,
        'top': rect.top,
        'width': rect.width,
        'height': rect.height,
      };

  static File _runtimeFile(ScribeRoomRepository repo, String profileId) => File(
      '${repo.runtimeRoot.path}${Platform.pathSeparator}$profileId.json');

  static Future<void> _deleteRuntimeFile(String profileId) async {
    final repo = repository;
    if (repo == null) return;
    try {
      final file = _runtimeFile(repo, profileId);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static Future<_RuntimeEntry?> _readEntry(String profileId) async {
    final repo = repository;
    if (repo == null) return null;
    try {
      final file = _runtimeFile(repo, profileId);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      final entry = _RuntimeEntry.fromJson(decoded);
      if (entry == null) return null;
      return entry;
    } catch (_) {
      return null;
    }
  }

  static Future<List<_RuntimeEntry>> _runningEntries() async {
    final repo = repository;
    if (repo == null) return const [];
    final root = repo.runtimeRoot;
    if (!await root.exists()) return const [];
    final entries = <_RuntimeEntry>[];
    await for (final entity in root.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final decoded = jsonDecode(await entity.readAsString());
        final entry = _RuntimeEntry.fromJson(decoded);
        if (entry != null) entries.add(entry);
      } catch (_) {
        // A file left by a killed process is ignored and overwritten later.
      }
    }
    return entries;
  }

  static Future<bool> _sendCommand(
      String profileId, Map<String, dynamic> command) async {
    final repo = repository;
    if (repo == null) return false;
    final entry = await _readEntry(profileId);
    if (entry == null) return false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 700);
    var ok = false;
    try {
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:${entry.port}/command'),
      );
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(command));
      final response = await request.close().timeout(const Duration(seconds: 2));
      await response.drain<void>();
      ok = response.statusCode == HttpStatus.ok;
    } catch (_) {
      ok = false;
    } finally {
      client.close(force: true);
    }
    if (!ok) await _deleteRuntimeFile(profileId);
    return ok;
  }

  /// Primary window only: asks an already-running profile process for its
  /// current standard backup document. Opening its SQLite file directly would
  /// fail while that process owns the profile lock.
  static Future<String?> fetchRunningProfileBackup(String profileId) async {
    final repo = repository;
    if (repo == null) return null;
    final entry = await _readEntry(profileId);
    if (entry == null) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 700);
    try {
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:${entry.port}/backup'),
      );
      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != HttpStatus.ok || body.isEmpty) return null;
      return body;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _launchProcess(String executable, List<String> args) async {
    final override = debugProfileLauncher;
    if (override != null) {
      await override(executable, args);
      return;
    }
    // The updater's handshake is for the window it started, not its children.
    final environment = Map.of(Platform.environment)
      ..remove('SOFER_UPDATE_READY')
      ..remove('SOFER_UPDATE_ERROR');
    await Process.start(
      executable,
      args,
      mode: ProcessStartMode.detached,
      workingDirectory: Directory.current.path,
      environment: environment,
      includeParentEnvironment: false,
    );
  }

  static List<String> _childArgs(String profileId, Rect rect) => [
        '--scribe-room-profile=$profileId',
        '--scribe-room-bounds=${rect.left},${rect.top},${rect.width},${rect.height}',
      ];

  /// Primary window only: opens every profile whose auto-open switch is on,
  /// arranging them as tiles. Already-running profiles are left alone.
  static Future<void> launchAutoProfiles() async {
    if (!PlatformSupport.isWindows || !isPrimary) return;
    final repo = repository;
    if (repo == null) return;
    final config = await repo.load();
    final autoOpen = config.autoOpenProfiles;
    final tiles = await _tilesFor(autoOpen);
    for (var i = 0; i < autoOpen.length; i++) {
      final profile = autoOpen[i];
      if (profile.id == session?.profile.id) continue;
      final entry = await _readEntry(profile.id);
      if (entry != null) {
        if (await _sendCommand(profile.id, {'action': 'ping'})) continue;
      }
      final tile = i < tiles.length ? tiles[i] : null;
      if (tile == null) continue;
      await _launchProcess(Platform.resolvedExecutable, _childArgs(profile.id, tile));
    }
  }

  /// Primary window only: opens one profile manually (also works for a paused
  /// profile) and brings it to the front if it is already running.
  static Future<void> openProfile(String profileId) async {
    if (!PlatformSupport.isWindows || !isPrimary) return;
    final repo = repository;
    if (repo == null) return;
    final config = await repo.load();
    final target = config.byId(profileId);
    if (target == null) return;
    if (await _readEntry(profileId) != null) {
      if (await _sendCommand(profileId, {'action': 'restore'})) return;
    }
    final visible = [
      for (final profile in config.autoOpenProfiles)
        if (profile.id != profileId) profile,
      if (!config.autoOpenProfiles.any((p) => p.id == profileId)) target,
    ];
    final tiles = await _tilesFor(visible);
    final index = visible.indexWhere((p) => p.id == profileId);
    final tile = index >= 0 && index < tiles.length ? tiles[index] : null;
    if (tile == null) return;
    await _launchProcess(
        Platform.resolvedExecutable, _childArgs(profileId, tile));
  }

  /// Primary window only: pauses a profile and closes its open window if any.
  static Future<void> closeProfileWindow(String profileId) async {
    if (!PlatformSupport.isWindows || !isPrimary) return;
    if (profileId == session?.profile.id) return;
    await _sendCommand(profileId, {'action': 'close'});
  }

  /// Closes every other scribe's window before an update, since an open window
  /// holds the program files. Any scribe may update, so this is not limited to
  /// the primary. Returns the names whose window is still open after [timeout].
  static Future<List<String>> closeOthersForUpdate(
      {Duration timeout = const Duration(seconds: 20)}) async {
    final repo = repository;
    final current = session;
    if (repo == null || current == null) return const [];
    final waiting = [
      for (final profile in (await repo.load()).profiles)
        if (profile.id != current.profile.id) profile,
    ];
    for (final profile in waiting) {
      await _sendCommand(profile.id, {'action': 'close'});
    }
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final open = <ScribeRoomProfile>[];
      for (final profile in waiting) {
        if (await repo.isProfileOpen(profile.id)) open.add(profile);
      }
      if (open.isEmpty) return const [];
      if (DateTime.now().isAfter(deadline)) {
        return [for (final profile in open) profile.name];
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Primary window only: hides every other scribe window for this session.
  /// Hidden profiles keep running in the background; timers keep counting.
  static Future<int> minimizeOthers() async {
    if (!PlatformSupport.isWindows || !isPrimary) return 0;
    final entries = await _runningEntries();
    var hidden = 0;
    for (final entry in entries) {
      if (entry.profileId == session?.profile.id) continue;
      if (await _sendCommand(entry.profileId, {'action': 'minimize'})) {
        _hiddenByPrimary.add(entry.profileId);
        hidden++;
      }
    }
    hiddenCount.value = _hiddenByPrimary.length;
    return hidden;
  }

  /// Primary window only: restores hidden windows and opens any active profile
  /// whose window had been closed.
  static Future<void> restoreAll() async {
    if (!PlatformSupport.isWindows || !isPrimary) return;
    final entries = await _runningEntries();
    for (final entry in entries) {
      if (entry.profileId == session?.profile.id) continue;
      await _sendCommand(entry.profileId, {'action': 'restore'});
    }
    for (final profileId in _hiddenByPrimary) {
      await _sendCommand(profileId, {'action': 'restore'});
    }
    _hiddenByPrimary = <String>{};
    hiddenCount.value = 0;
    await launchAutoProfiles();
  }

  /// Primary window only: retiles every open profile. A paused profile whose
  /// window is manually open is included so it is not left underneath.
  static Future<void> arrangeTiles() async {
    if (!PlatformSupport.isWindows || !isPrimary) return;
    final repo = repository;
    if (repo == null) return;
    final config = await repo.load();
    final running = await _runningEntries();
    final ordered = <ScribeRoomProfile>[];
    for (final profile in config.profiles) {
      if (profile.id == session?.profile.id ||
          profile.autoOpen ||
          running.any((e) => e.profileId == profile.id)) {
        ordered.add(profile);
      }
    }
    final tiles = await _tilesFor(ordered);
    for (var i = 0; i < ordered.length; i++) {
      if (i >= tiles.length) break;
      final profile = ordered[i];
      final tile = tiles[i];
      if (profile.id == session?.profile.id) {
        await windowManager.setBounds(tile);
        continue;
      }
      if (running.any((e) => e.profileId == profile.id)) {
        await _sendCommand(profile.id,
            {'action': 'bounds', 'bounds': _rectToJson(tile)});
      } else if (profile.autoOpen) {
        await _launchProcess(
            Platform.resolvedExecutable, _childArgs(profile.id, tile));
      }
    }
  }

  /// Primary window only: sets its own window bounds during startup.
  static Future<void> applyPrimaryBounds(Rect tile) async {
    if (!isPrimary || !PlatformSupport.isWindows) return;
    try {
      await windowManager.setBounds(tile);
    } catch (error) {
      debugPrint('Could not place primary Scribe Room tile: $error');
    }
  }

  /// Restarts the desktop app after enabling Scribe Room mode.
  static Future<void> relaunch() async {
    if (!PlatformSupport.isWindows) return;
    try {
      await Process.start(
        Platform.resolvedExecutable,
        const [],
        mode: ProcessStartMode.detached,
        workingDirectory: Directory.current.path,
      );
    } catch (_) {
      // The settings screen still tells the scribe to reopen the app.
      return;
    }
    exit(0);
  }

  /// Test/shutdown cleanup. Not called in ordinary app exit.
  @visibleForTesting
  static Future<void> resetForTesting() async {
    try {
      await _commandServer?.close(force: true);
    } catch (_) {}
    _commandServer = null;
    try {
      if (profileStore != null && session != null && repository != null) {
        final file = _runtimeFile(repository!, session!.profile.id);
        if (await file.exists()) await file.delete();
      }
    } catch (_) {}
    await profileStore?.close();
    profileStore = null;
    StorageService.activeProfileStore = null;
    StorageService.activeProfileBackupSuffix = null;
    session = null;
    repository = null;
    startupTile = null;
    shouldExit = false;
    _hiddenByPrimary = <String>{};
    hiddenCount.value = 0;
    debugProfileLauncher = null;
    debugAvailableDisplay = null;
  }
}
