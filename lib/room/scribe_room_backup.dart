import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../backup_service.dart';
import '../version.dart';
import 'scribe_room_repository.dart';
import 'scribe_room_runtime.dart';
import 'sqlite_profile_store.dart';

/// Whole-room backup: one ZIP containing the room configuration plus one
/// ordinary Sofer v'Mone backup document per scribe. Each per-scribe document
/// keeps format version 1, so it can also be extracted and restored by 0.7.4.
class ScribeRoomBackup {
  const ScribeRoomBackup._();

  static Future<Uint8List> exportZip(ScribeRoomRepository repository) async {
    final config = await repository.load();
    if (!config.enabled) {
      throw const ScribeRoomException('Scribe Room is not enabled');
    }
    final archive = Archive();
    final manifestProfiles = <Map<String, dynamic>>[];
    for (final profile in config.profiles) {
      String backup;
      SqliteProfileStore? store;
      try {
        store = await repository.openProfile(profile.id);
        final snapshot = store.snapshot();
        backup = BackupService.instance
            .buildBackupJsonFromData(_exportData(snapshot));
      } on ProfileInUseException {
        final running =
            await ScribeRoomRuntime.fetchRunningProfileBackup(profile.id);
        if (running == null || running.isEmpty) {
          throw ScribeRoomException(
              'Could not read the open profile ${profile.name}');
        }
        backup = running;
      } finally {
        await store?.close();
      }
      final bytes = utf8.encode(backup);
      final fileName = 'profile-${profile.id}.json';
      archive.addFile(ArchiveFile(fileName, bytes.length, bytes));
      manifestProfiles.add({
        'id': profile.id,
        'name': profile.name,
        'primary': profile.id == config.primaryId,
        'autoOpen': profile.autoOpen,
        'file': fileName,
      });
    }
    final roomBytes = utf8.encode(config.encode());
    archive.addFile(
        ArchiveFile('scribe_room.json', roomBytes.length, roomBytes));
    final manifest = utf8.encode(const JsonEncoder.withIndent('  ').convert({
      'app': BackupService.appId,
      'kind': 'scribe-room-backup',
      'schemaVersion': 1,
      'backupFormatVersion': BackupService.formatVersion,
      'appVersion': appVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'primaryId': config.primaryId,
      'profiles': manifestProfiles,
    }));
    archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
    final zip = ZipEncoder().encode(archive);
    if (zip == null) {
      throw const ScribeRoomException('Could not build the room backup');
    }
    return Uint8List.fromList(zip);
  }

  static Map<String, dynamic> _exportData(Map<String, Object?> snapshot) {
    List<dynamic> decodeList(String key) {
      final raw = snapshot[key];
      if (raw == null) return const [];
      if (raw is! String) {
        throw FormatException('Cannot export damaged storage: $key');
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) return decoded;
      } catch (_) {}
      throw FormatException('Cannot export damaged storage: $key');
    }

    Map<String, dynamic> decodeMap(String key) {
      final raw = snapshot[key];
      if (raw == null) return const {};
      if (raw is! String) {
        throw FormatException('Cannot export damaged storage: $key');
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
      throw FormatException('Cannot export damaged storage: $key');
    }

    String? stringOf(String key) {
      final value = snapshot[key];
      return value is String ? value : null;
    }

    bool? boolOf(String key) {
      final value = snapshot[key];
      return value is bool ? value : null;
    }

    int? intOf(String key) {
      final value = snapshot[key];
      return value is int ? value : null;
    }

    final projects = decodeList('projects');
    return {
      'projects': projects,
      'history': decodeList('history'),
      'expenses': decodeList('expenses'),
      'proofreads': decodeList('proofreads'),
      'payments': decodeList('payments'),
      'orders': decodeList('orders'),
      'lastPositions': decodeMap('last_positions'),
      'migrationRecovery': {
        'schemaVersion': 1,
        'requiresReview': true,
        'timerStateRaw': stringOf('timer_state'),
        'pendingEntryRaw': stringOf('pending_entry'),
        'nextWritingConditions': {
          for (final raw in projects)
            if (raw is Map &&
                raw['id'] is String &&
                snapshot['next_writing_conditions_${raw['id']}'] != null)
              '${raw['id']}':
                  snapshot['next_writing_conditions_${raw['id']}'],
        },
      },
      'settings': {
        'notification_enabled': boolOf('notification_enabled'),
        'notification_time': stringOf('notification_time'),
        'smart_workflow_enabled': boolOf('smart_workflow_enabled'),
        'day_rollover_hour': intOf('day_rollover_hour'),
        'friday_motzei_half_day': boolOf('friday_motzei_half_day'),
        'use_gregorian_dates': boolOf('use_gregorian_dates'),
        'sofer_name': stringOf('sofer_name'),
        'work_calendar_rules': stringOf('work_calendar_rules'),
        'day_start': stringOf('day_start'),
        'app_theme': stringOf('app_theme'),
        'app_language': stringOf('app_language'),
        'auto_night_theme': boolOf('auto_night_theme'),
        'currency': stringOf('currency'),
        'auto_backup_folder': stringOf('auto_backup_folder'),
        'smart_reminder': boolOf('smart_reminder'),
        'home_additions': stringOf('home_additions'),
        'writing_journal': stringOf('writing_journal'),
        'interface_text_scale_percent': intOf('interface_text_scale_percent'),
        'ask_break_length': boolOf('ask_break_length'),
        'break_chime': boolOf('break_chime'),
        'keyboard_shortcuts': stringOf('keyboard_shortcuts'),
      },
    };
  }
}
