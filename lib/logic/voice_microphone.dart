import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

import '../platform_support.dart';
import 'voice_commands.dart';

class VoiceMicrophone {
  static bool get supported =>
      PlatformSupport.isAndroid || PlatformSupport.isWindows;

  AudioRecorder? _recorder;

  Future<bool> hasPermission({required bool request}) =>
      (_recorder ??= AudioRecorder()).hasPermission(request: request);

  Future<List<InputDevice>> listInputDevices() =>
      (_recorder ??= AudioRecorder()).listInputDevices();

  Future<Stream<Uint8List>> open({String? deviceId}) =>
      (_recorder ??= AudioRecorder()).startStream(RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: voiceSampleRate,
        numChannels: 1,
        device: deviceId == null ? null : InputDevice(id: deviceId, label: ''),
        audioInterruption: AudioInterruptionMode.none,
        androidConfig: const AndroidRecordConfig(manageBluetooth: false),
      ));

  Future<void> close() async {
    final recorder = _recorder;
    _recorder = null;
    await recorder?.dispose();
  }
}

// Audio templates are kept separately from the account and backup stores.
class VoiceProfileStore {
  static const _key = 'offline_voice_command_profile';
  static const _inputDeviceKey = 'offline_voice_command_windows_mic';
  final _preferences = SharedPreferencesAsync(
    options: PlatformSupport.isAndroid
        ? const SharedPreferencesAsyncAndroidOptions(
            backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
            originalSharedPreferencesOptions:
                AndroidSharedPreferencesStoreOptions(
                    fileName: 'voice_commands'),
          )
        : const SharedPreferencesOptions(),
  );

  Future<VoiceCommandProfile> load() async =>
      VoiceCommandProfile.decode(await _preferences.getString(_key));

  Future<void> save(VoiceCommandProfile profile) =>
      _preferences.setString(_key, profile.encode());

  Future<String?> loadInputDevice() => _preferences.getString(_inputDeviceKey);

  static const _logKey = 'offline_voice_command_log';

  Future<List<VoiceLogEntry>> loadLog() async =>
      VoiceLogEntry.decodeAll(await _preferences.getString(_logKey));

  Future<void> saveLog(List<VoiceLogEntry> entries) =>
      _preferences.setString(_logKey, VoiceLogEntry.encodeAll(entries));

  Future<void> clearLog() => _preferences.remove(_logKey);

  Future<void> saveInputDevice(String? id) => id == null
      ? _preferences.remove(_inputDeviceKey)
      : _preferences.setString(_inputDeviceKey, id);
}

/// One line of the recognition log in the voice command settings.
///
/// What was heard and what became of it — never the audio and never the words
/// around it. It lets the writer check that a command was taken, and lets a
/// report of a missed command be traced.
@immutable
class VoiceLogEntry {
  const VoiceLogEntry({
    required this.at,
    required this.kind,
    this.command,
    this.fromModel = false,
  });

  /// How many lines are kept, oldest dropped first.
  static const limit = 50;

  final DateTime at;

  /// A `VoiceOutcome` name, or one of [nearMiss], [microphoneFailed] and
  /// [microphoneBack]. Unknown kinds from a newer version are shown as such
  /// rather than dropped.
  final String kind;
  final VoiceCommand? command;
  final bool fromModel;

  static const nearMiss = 'nearMiss';
  static const microphoneFailed = 'microphoneFailed';
  static const microphoneBack = 'microphoneBack';

  Map<String, dynamic> toJson() => {
        'at': at.toIso8601String(),
        'kind': kind,
        if (command != null) 'command': command!.name,
        if (fromModel) 'model': true,
      };

  static VoiceLogEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final at = DateTime.tryParse('${json['at']}');
    final kind = json['kind'];
    if (at == null || kind is! String) return null;
    final name = json['command'];
    return VoiceLogEntry(
      at: at,
      kind: kind,
      command: VoiceCommand.values.where((c) => c.name == name).firstOrNull,
      fromModel: json['model'] == true,
    );
  }

  static String encodeAll(List<VoiceLogEntry> entries) =>
      jsonEncode([for (final entry in entries) entry.toJson()]);

  static List<VoiceLogEntry> decodeAll(String? raw) {
    if (raw == null) return [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return [];
      return [
        for (final item in data)
          if (fromJson(item) case final entry?) entry,
      ];
    } on FormatException {
      return [];
    }
  }
}

/// Appends to the recognition log without making anyone wait for it.
class VoiceLog {
  VoiceLog({VoiceProfileStore? store}) : _store = store ?? VoiceProfileStore();

  final VoiceProfileStore _store;
  Future<void> _writes = Future<void>.value();

  void add(VoiceLogEntry entry) {
    _writes = _writes.then((_) async {
      // Read each time: the settings screen may have cleared the log.
      final entries = await _store.loadLog();
      entries.add(entry);
      if (entries.length > VoiceLogEntry.limit) {
        entries.removeRange(0, entries.length - VoiceLogEntry.limit);
      }
      await _store.saveLog(entries);
    }).catchError((Object error) {
      // A log is a convenience. It must never get in the way of a command.
      debugPrint('Voice log not saved: $error');
    });
  }

  /// Waits for entries already added to be written.
  Future<void> flush() => _writes;
}
