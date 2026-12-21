import 'dart:async';
import 'dart:io';

import 'room_models.dart';
import 'sqlite_profile_store.dart';

class ScribeRoomException implements Exception {
  final String message;
  const ScribeRoomException(this.message);
  @override
  String toString() => message;
}

class ScribeRoomAlreadyEnabledException extends ScribeRoomException {
  const ScribeRoomAlreadyEnabledException() : super('Scribe Room is already enabled');
}

class ScribeRoomPermissionException extends ScribeRoomException {
  const ScribeRoomPermissionException()
      : super('Only the primary scribe can manage the Scribe Room');
}

/// Files of the room: one small management document and one private SQLite
/// database directory per scribe. This class has no UI or process side effects,
/// so all migration and isolation rules can be exercised directly in tests.
class ScribeRoomRepository {
  final Directory root;

  ScribeRoomRepository(this.root);

  static const String configFileName = 'scribe_room.json';
  static const String profilesDirectoryName = 'profiles';
  static const String runtimeDirectoryName = 'runtime';

  File get configFile => File('${root.path}${Platform.pathSeparator}$configFileName');
  File get _configBackup =>
      File('${root.path}${Platform.pathSeparator}$configFileName.bak');
  File get _configTemporary =>
      File('${root.path}${Platform.pathSeparator}$configFileName.tmp');

  Directory get profilesRoot =>
      Directory('${root.path}${Platform.pathSeparator}$profilesDirectoryName');

  Directory get runtimeRoot =>
      Directory('${root.path}${Platform.pathSeparator}$runtimeDirectoryName');

  Directory profileDirectory(String profileId) => Directory(
      '${profilesRoot.path}${Platform.pathSeparator}$profileId');

  static int _sequence = 0;

  String _newProfileId() {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return 'scribe_${stamp}_${_sequence.toRadixString(36)}';
  }

  /// Reads the room document. A missing file means ordinary single-scribe mode.
  /// A torn primary is recovered from the last complete copy when available.
  Future<ScribeRoomConfig> load() async {
    final file = configFile;
    if (!await file.exists()) {
      if (await _configTemporary.exists()) {
        try {
          return ScribeRoomConfig.decode(await _configTemporary.readAsString());
        } catch (_) {}
      }
      if (await _configBackup.exists()) {
        try {
          return ScribeRoomConfig.decode(await _configBackup.readAsString());
        } catch (_) {}
      }
      return ScribeRoomConfig.disabled;
    }
    try {
      return ScribeRoomConfig.decode(await file.readAsString());
    } catch (_) {
      if (await _configBackup.exists()) {
        try {
          return ScribeRoomConfig.decode(await _configBackup.readAsString());
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> save(ScribeRoomConfig config) async {
    final normalized = config.normalized();
    await root.create(recursive: true);
    final content = normalized.encode();
    final temporary = _configTemporary;
    await temporary.writeAsString(content, flush: true);
    final verified = await temporary.readAsString();
    if (verified != content) {
      throw const FileSystemException('Room configuration verification failed');
    }
    if (await configFile.exists()) {
      await configFile.copy(_configBackup.path);
    }
    if (await configFile.exists()) {
      await configFile.delete();
    }
    await temporary.rename(configFile.path);
  }

  Future<SqliteProfileStore> openProfile(String profileId) =>
      SqliteProfileStore.open(profileDirectory(profileId),
          profileId: profileId);

  /// Whether a window holds this profile. The lock is the evidence: it goes
  /// with the process, even after a crash.
  Future<bool> isProfileOpen(String profileId) async {
    final file = File('${profileDirectory(profileId).path}'
        '${Platform.pathSeparator}profile.lock');
    if (!await file.exists()) return false;
    try {
      await (await ProfileFileLock.acquire(file, profileId)).release();
      return false;
    } on ProfileInUseException {
      return true;
    }
  }

  String _cleanName(String value) {
    final name = value.trim();
    if (name.isEmpty) {
      throw const ScribeRoomException('Scribe name cannot be empty');
    }
    if (name.length > 40) {
      throw const ScribeRoomException('Scribe name is too long');
    }
    return name;
  }

  void _ensureUniqueName(
      Iterable<ScribeRoomProfile> profiles, String name, {String? exceptId}) {
    final folded = name.trim().toLowerCase();
    for (final profile in profiles) {
      if (profile.id == exceptId) continue;
      if (profile.name.trim().toLowerCase() == folded) {
        throw ScribeRoomException('A scribe named "$name" already exists');
      }
    }
  }

  Future<Map<String, Object?>> _primarySeed(
      Map<String, Object?> legacySnapshot, String primaryName) async {
    final seed = <String, Object?>{};
    for (final entry in legacySnapshot.entries) {
      final value = entry.value;
      if (value is String || value is bool || value is int) {
        seed[entry.key] = value;
      }
    }
    final existingName = seed['sofer_name'];
    if (existingName is! String || existingName.trim().isEmpty) {
      seed['sofer_name'] = primaryName;
    }
    return seed;
  }

  Future<void> _seedAdditionalProfile(
    SqliteProfileStore store,
    String name, {
    required Map<String, Object?> legacySnapshot,
  }) async {
    final language = legacySnapshot['app_language'];
    final theme = legacySnapshot['app_theme'];
    await store.transaction((prefs) async {
      await prefs.setString('sofer_name', name);
      await prefs.setString(
          'app_language',
          language == 'he' || language == 'en' || language == 'yi'
              ? language as String
              : 'he');
      if (theme is String && const {'modern', 'klaf', 'layla'}.contains(theme)) {
        await prefs.setString('app_theme', theme);
      }
      // The room setup already introduced the app and the scribe; the new
      // profile must open straight into its own empty workspace.
      await prefs.setBool('onboarding_seen', true);
    });
  }

  /// Enables Scribe Room mode. The complete legacy preference snapshot becomes
  /// the primary profile without deleting the old preferences file, which stays
  /// as the rollback copy for version 0.7.4.
  Future<ScribeRoomConfig> enableRoom({
    required String primaryName,
    required List<String> additionalNames,
    required Map<String, Object?> legacySnapshot,
  }) async {
    final cleanPrimary = _cleanName(primaryName);
    final cleanAdditional = <String>[];
    for (final raw in additionalNames) {
      final name = _cleanName(raw);
      if (name.toLowerCase() == cleanPrimary.toLowerCase()) {
        throw const ScribeRoomException('Primary scribe was repeated');
      }
      if (cleanAdditional.any((n) => n.toLowerCase() == name.toLowerCase())) {
        throw ScribeRoomException('Scribe "$name" was repeated');
      }
      cleanAdditional.add(name);
    }

    final existing = await load();
    if (existing.enabled) throw const ScribeRoomAlreadyEnabledException();

    final createdDirectories = <Directory>[];
    try {
      String primaryId;
      final profiles = <ScribeRoomProfile>[];
      final existingPrimary = existing.primary;
      if (existingPrimary != null) {
        primaryId = existingPrimary.id;
        profiles.addAll([
          for (final profile in existing.profiles)
            profile.id == primaryId
                ? profile.copyWith(name: cleanPrimary, autoOpen: true)
                : profile,
        ]);
      } else {
        primaryId = _newProfileId();
        profiles.add(ScribeRoomProfile(
          id: primaryId,
          name: cleanPrimary,
          autoOpen: true,
          createdAt: DateTime.now(),
        ));
      }

      final primaryDir = profileDirectory(primaryId);
      final primaryExisted = await primaryDir.exists();
      if (!primaryExisted) createdDirectories.add(primaryDir);
      final primaryStore = await openProfile(primaryId);
      try {
        final seed = await _primarySeed(legacySnapshot, cleanPrimary);
        await primaryStore.replaceAll(seed);
        final written = primaryStore.snapshot();
        for (final entry in seed.entries) {
          if (written[entry.key] != entry.value) {
            throw const ScribeRoomException(
                'Migrated primary data did not verify');
          }
        }
      } finally {
        await primaryStore.close();
      }

      final existingNames = {
        for (final profile in profiles) profile.name.trim().toLowerCase()
      };
      for (final name in cleanAdditional) {
        if (existingNames.contains(name.toLowerCase())) continue;
        final id = _newProfileId();
        final dir = profileDirectory(id);
        createdDirectories.add(dir);
        final store = await openProfile(id);
        try {
          await _seedAdditionalProfile(store, name,
              legacySnapshot: legacySnapshot);
        } finally {
          await store.close();
        }
        profiles.add(ScribeRoomProfile(
          id: id,
          name: name,
          autoOpen: true,
          createdAt: DateTime.now(),
        ));
        existingNames.add(name.toLowerCase());
      }

      final config = ScribeRoomConfig(
        enabled: true,
        primaryId: primaryId,
        profiles: profiles,
      ).normalized();
      await save(config);
      return config;
    } catch (_) {
      // A failed migration must not leave a half-enabled room or stray profile
      // directories that could confuse the next attempt.
      for (final dir in createdDirectories.reversed) {
        try {
          if (await dir.exists()) await dir.delete(recursive: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Runs [action] on a profile's store. [openStore] is the one this window
  /// already holds: its lock would refuse a second opening of the same profile.
  Future<T> _withStore<T>(String profileId, SqliteProfileStore? openStore,
      Future<T> Function(SqliteProfileStore store) action) async {
    if (openStore != null && openStore.profileId == profileId) {
      return action(openStore);
    }
    final store = await openProfile(profileId);
    try {
      return await action(store);
    } finally {
      await store.close();
    }
  }

  Future<ScribeRoomConfig> addProfile(String name,
      {required bool asPrimary, SqliteProfileStore? openStore}) async {
    if (!asPrimary) throw const ScribeRoomPermissionException();
    final config = await load();
    if (!config.enabled) {
      throw const ScribeRoomException('Scribe Room is not enabled');
    }
    final clean = _cleanName(name);
    _ensureUniqueName(config.profiles, clean);
    final id = _newProfileId();
    final dir = profileDirectory(id);
    final primary = config.primary;
    final legacy = <String, Object?>{};
    if (primary != null) {
      // Before the new directory exists, so a failure leaves nothing behind.
      await _withStore(primary.id, openStore, (primaryStore) async {
        final language = primaryStore.getString('app_language');
        final theme = primaryStore.getString('app_theme');
        if (language != null) legacy['app_language'] = language;
        if (theme != null) legacy['app_theme'] = theme;
      });
    }
    final updated = config.copyWith(profiles: [
      ...config.profiles,
      ScribeRoomProfile(
        id: id,
        name: clean,
        autoOpen: true,
        createdAt: DateTime.now(),
      ),
    ]).normalized();
    try {
      await _withStore(id, null,
          (store) => _seedAdditionalProfile(store, clean, legacySnapshot: legacy));
      await save(updated);
    } catch (_) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
    return updated;
  }

  Future<ScribeRoomConfig> renameProfile(String id, String name,
      {required bool asPrimary, SqliteProfileStore? openStore}) async {
    if (!asPrimary) throw const ScribeRoomPermissionException();
    final config = await load();
    if (!config.enabled) {
      throw const ScribeRoomException('Scribe Room is not enabled');
    }
    final target = config.byId(id);
    if (target == null) throw const ScribeRoomException('Scribe not found');
    final clean = _cleanName(name);
    _ensureUniqueName(config.profiles, clean, exceptId: id);
    final updated = config.copyWith(profiles: [
      for (final profile in config.profiles)
        profile.id == id ? profile.copyWith(name: clean) : profile,
    ]).normalized();
    await save(updated);
    // Keep the personal display name in step only when it was the room name;
    // a custom signature name the scribe chose for himself is not overwritten.
    try {
      await _withStore(id, openStore, (store) async {
        final personal = store.getString('sofer_name');
        if (personal == null ||
            personal.trim().isEmpty ||
            personal.trim() == target.name) {
          await store.setString('sofer_name', clean);
        }
      });
    } catch (_) {
      // The room name is already durable; a locked profile is updated when it
      // next opens by the settings screen's name change path.
    }
    return updated;
  }

  Future<ScribeRoomConfig> setAutoOpen(String id, bool autoOpen,
      {required bool asPrimary}) async {
    if (!asPrimary) throw const ScribeRoomPermissionException();
    final config = await load();
    if (!config.enabled) {
      throw const ScribeRoomException('Scribe Room is not enabled');
    }
    final target = config.byId(id);
    if (target == null) throw const ScribeRoomException('Scribe not found');
    if (config.isPrimary(id) && !autoOpen) {
      throw const ScribeRoomException('The primary scribe cannot be paused');
    }
    final updated = config.copyWith(profiles: [
      for (final profile in config.profiles)
        profile.id == id ? profile.copyWith(autoOpen: autoOpen) : profile,
    ]).normalized();
    await save(updated);
    return updated;
  }
}
