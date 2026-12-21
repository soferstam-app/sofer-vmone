import 'dart:async';
import 'dart:io';

import '../storage_service.dart';
import 'sqlite_database.dart';

/// The same profile is already open in another window/process.
class ProfileInUseException implements Exception {
  final String profileId;
  const ProfileInUseException(this.profileId);

  @override
  String toString() => 'Scribe profile "$profileId" is already open';
}

/// Keeps an exclusive OS file lock for the lifetime of this process.
///
/// The lock is released automatically if the process exits or crashes, so a
/// stale lock file never blocks a scribe after a restart. FileLock.exclusive is
/// non-blocking on Windows and fails immediately when another process owns it.
class ProfileFileLock {
  final RandomAccessFile _file;
  ProfileFileLock._(this._file);

  static Future<ProfileFileLock> acquire(File file, String profileId) async {
    await file.parent.create(recursive: true);
    final raf = await file.open(mode: FileMode.append);
    try {
      await raf.lock(FileLock.exclusive);
      return ProfileFileLock._(raf);
    } on FileSystemException {
      try {
        await raf.close();
      } catch (_) {}
      throw ProfileInUseException(profileId);
    }
  }

  Future<void> release() async {
    try {
      await _file.unlock();
    } catch (_) {}
    try {
      await _file.close();
    } catch (_) {}
  }
}

/// One scribe's private store. Values keep their existing preference keys and
/// types, so every existing StorageService method and backup format works
/// unchanged; only the physical storage is separated from every other scribe.
class SqliteProfileStore
    implements KeyValueStore, TransactionalKeyValueStore, SnapshotKeyValueStore {
  final String profileId;
  final Database _db;
  final ProfileFileLock _lock;
  final Directory directory;
  int _transactionDepth = 0;
  bool _closed = false;

  SqliteProfileStore._(this.profileId, this._db, this._lock, this.directory);

  static final Set<String> _openDirectories = <String>{};

  static String _directoryKey(Directory directory) =>
      directory.absolute.path.toLowerCase();

  static Future<SqliteProfileStore> open(
    Directory directory, {
    required String profileId,
  }) async {
    final key = _directoryKey(directory);
    if (_openDirectories.contains(key)) {
      throw ProfileInUseException(profileId);
    }
    _openDirectories.add(key);
    ProfileFileLock? lock;
    try {
      await directory.create(recursive: true);
      final lockFile =
          File('${directory.path}${Platform.pathSeparator}profile.lock');
      lock = await ProfileFileLock.acquire(lockFile, profileId);
      final dbFile =
          File('${directory.path}${Platform.pathSeparator}profile.sqlite');
      final db = sqlite3.open(dbFile.path);
      try {
        db.execute('PRAGMA journal_mode = WAL');
        db.execute('PRAGMA synchronous = FULL');
        db.execute('PRAGMA busy_timeout = 5000');
        db.execute('''
          CREATE TABLE IF NOT EXISTS preferences (
            key TEXT PRIMARY KEY NOT NULL,
            type TEXT NOT NULL,
            value TEXT NOT NULL
          )
        ''');
      } catch (_) {
        db.close();
        rethrow;
      }
      return SqliteProfileStore._(profileId, db, lock, directory);
    } catch (_) {
      await lock?.release();
      _openDirectories.remove(key);
      rethrow;
    }
  }

  void _checkOpen() {
    if (_closed) throw StateError('Profile store is closed');
  }

  List<Row> _row(String key) {
    _checkOpen();
    return _db.select(
      'SELECT type, value FROM preferences WHERE key = ?',
      [key],
    );
  }

  String? _readString(String key, String expectedType) {
    final rows = _row(key);
    if (rows.isEmpty) return null;
    final row = rows.first;
    if (row['type'] != expectedType) return null;
    return row['value'] as String?;
  }

  @override
  String? getString(String key) => _readString(key, 'string');

  @override
  bool? getBool(String key) {
    final raw = _readString(key, 'bool');
    if (raw == null) return null;
    return raw == '1';
  }

  @override
  int? getInt(String key) {
    final raw = _readString(key, 'int');
    return raw == null ? null : int.tryParse(raw);
  }

  Future<void> _write(String key, String type, String value) async {
    _checkOpen();
    final ownTransaction = _transactionDepth == 0;
    if (ownTransaction) _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute(
        'INSERT INTO preferences (key, type, value) VALUES (?, ?, ?) '
        'ON CONFLICT(key) DO UPDATE SET type = excluded.type, value = excluded.value',
        [key, type, value],
      );
      if (ownTransaction) _db.execute('COMMIT');
    } catch (_) {
      if (ownTransaction) {
        try {
          _db.execute('ROLLBACK');
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<void> setString(String key, String value) =>
      _write(key, 'string', value);

  @override
  Future<void> setBool(String key, bool value) =>
      _write(key, 'bool', value ? '1' : '0');

  @override
  Future<void> setInt(String key, int value) =>
      _write(key, 'int', value.toString());

  @override
  Future<void> remove(String key) async {
    _checkOpen();
    final ownTransaction = _transactionDepth == 0;
    if (ownTransaction) _db.execute('BEGIN IMMEDIATE');
    try {
      _db.execute('DELETE FROM preferences WHERE key = ?', [key]);
      if (ownTransaction) _db.execute('COMMIT');
    } catch (_) {
      if (ownTransaction) {
        try {
          _db.execute('ROLLBACK');
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<void> transaction(Future<void> Function(KeyValueStore) write) async {
    _checkOpen();
    if (_transactionDepth > 0) {
      await write(this);
      return;
    }
    _db.execute('BEGIN IMMEDIATE');
    _transactionDepth++;
    try {
      await write(this);
      _db.execute('COMMIT');
    } catch (_) {
      try {
        _db.execute('ROLLBACK');
      } catch (_) {}
      rethrow;
    } finally {
      _transactionDepth--;
    }
  }

  @override
  Map<String, Object?> snapshot() {
    _checkOpen();
    final out = <String, Object?>{};
    final rows = _db.select('SELECT key, type, value FROM preferences');
    for (final row in rows) {
      final key = row['key'] as String;
      final type = row['type'] as String;
      final raw = row['value'] as String;
      out[key] = switch (type) {
        'string' => raw,
        'bool' => raw == '1',
        'int' => int.tryParse(raw),
        _ => raw,
      };
    }
    return out;
  }

  /// Replaces the whole contents in one transaction (initial migration /
  /// re-enabling a previously paused single-profile room).
  Future<void> replaceAll(Map<String, Object?> values) =>
      transaction((store) async {
        final existing = snapshot().keys.toList();
        for (final key in existing) {
          await store.remove(key);
        }
        for (final entry in values.entries) {
          final value = entry.value;
          if (value is String) {
            await store.setString(entry.key, value);
          } else if (value is bool) {
            await store.setBool(entry.key, value);
          } else if (value is int) {
            await store.setInt(entry.key, value);
          }
        }
      });

  /// Closes the database and releases the OS lock.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final key = _directoryKey(directory);
    try {
      _db.close();
    } finally {
      await _lock.release();
      _openDirectories.remove(key);
    }
  }
}
