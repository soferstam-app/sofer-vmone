import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sofer_vmone/home/voice_command_listener.dart';
import 'package:sofer_vmone/home/voice_feedback.dart';
import 'package:sofer_vmone/l10n/app_localizations.dart';
import 'package:sofer_vmone/logic/voice_commands.dart';
import 'package:sofer_vmone/logic/voice_cues.dart';
import 'package:sofer_vmone/logic/voice_microphone.dart';
import 'package:sofer_vmone/logic/voice_recognition.dart';
import 'package:sofer_vmone/settings/voice_commands_screen.dart';

class _TestMicrophone extends VoiceMicrophone {
  StreamController<Uint8List>? _audio;
  StreamController<Uint8List> get audio => _audio!;
  final permission = Completer<bool>();
  final opened = <String?>[];
  int get starts => opened.length;
  int closes = 0;

  List<InputDevice> devices = const [
    InputDevice(id: 'built-in', label: 'Microphone Array'),
    InputDevice(id: 'bluetooth', label: 'Bluetooth headset'),
  ];

  @override
  Future<List<InputDevice>> listInputDevices() async => devices;

  @override
  Future<bool> hasPermission({required bool request}) => permission.future;

  @override
  Future<Stream<Uint8List>> open({String? deviceId}) async {
    opened.add(deviceId);
    if (deviceId != null && !devices.any((device) => device.id == deviceId)) {
      throw StateError('Microphone is disconnected');
    }
    _audio = StreamController<Uint8List>(onCancel: () async {});
    return audio.stream;
  }

  @override
  Future<void> close() async {
    closes++;
    final controller = _audio;
    _audio = null;
    if (controller != null) unawaited(controller.close());
  }
}

// Synthetic sounds exercise the signal pipeline without recording real voices.
Int16List phrase(List<int> pitches,
    {double speed = 1,
    int gain = 6500,
    int backgroundNoise = 0,
    int seed = 0}) {
  final noise = math.Random(seed);
  final partSize = (voiceSampleRate * .18 / speed).round();
  return Int16List.fromList([
    for (final pitch in pitches)
      for (var i = 0; i < partSize; i++)
        (gain *
                    math.sin(2 * math.pi * pitch * i / voiceSampleRate) *
                    math.sin(math.pi * i / partSize))
                .round() +
            noise.nextInt(backgroundNoise * 2 + 1) -
            backgroundNoise,
  ]);
}

Uint8List pcmBytes(Int16List samples, {int silence = 0}) {
  final bytes = ByteData((samples.length + silence) * 2);
  for (var i = 0; i < samples.length; i++) {
    bytes.setInt16(i * 2, samples[i], Endian.little);
  }
  return bytes.buffer.asUint8List();
}

void main() {
  test('Hebrew model requires a complete command', () {
    expect(voiceCommandFromTranscript(' סִיַּמְתִּי  שׁוּרָה. '),
        VoiceCommand.line);
    expect(voiceCommandFromTranscript('התחל כתיבה'), VoiceCommand.start);
    expect(voiceCommandFromTranscript('סיום שורה'), VoiceCommand.line);
    expect(voiceCommandFromTranscript('סיימתי את השורה'), VoiceCommand.line);
    expect(voiceCommandFromTranscript('צא להפסקה!'), VoiceCommand.takeBreak);
    for (final speech in [
      '',
      'עוד לא סיימתי שורה',
      'סיימתי שורה אחת',
      'שורה',
      'הוא אמר צא להפסקה',
    ]) {
      expect(voiceCommandFromTranscript(speech), isNull, reason: speech);
    }
  });
  const pitches = {
    VoiceCommand.start: [400, 690, 900, 1200, 510],
    VoiceCommand.line: [900, 340, 460, 690, 1400],
    VoiceCommand.takeBreak: [1200, 1020, 510, 470, 450],
    VoiceCommand.resume: [700, 1150, 380, 900, 560],
    VoiceCommand.undo: [300, 1500, 820, 610, 1300],
  };

  void useMemoryPreferences() {
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
  }

  testWidgets('Windows records with the selected microphone while inactive',
      (tester) async {
    useMemoryPreferences();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(() => tester.binding
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    final microphone = _TestMicrophone();
    await tester.pumpWidget(
        MaterialApp(home: VoiceCommandsScreen(microphone: microphone)));
    await tester.pumpAndSettle();
    final picker = find.byType(DropdownButton<String>);
    expect(tester.widget<DropdownButton<String>>(picker).value, '');
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Microphone Array').last);
    await tester.pumpAndSettle();
    expect(await VoiceProfileStore().loadInputDevice(), 'built-in');

    await tester.tap(find.byIcon(Icons.mic_none).first);
    await tester.pump();
    expect(find.text('פותח את המיקרופון…'), findsOneWidget);
    microphone.permission.complete(true);
    await tester.pump();
    expect(microphone.opened, ['built-in']);
    expect(find.text('מחכה לשמע מהמיקרופון…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pump();
    expect(find.textContaining('לא התקבל שמע מהמיקרופון'), findsOneWidget);
    expect(microphone.closes, 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('Windows keeps the saved input after disconnecting it',
      (tester) async {
    useMemoryPreferences();
    final store = VoiceProfileStore();
    await store.saveInputDevice('usb');
    final microphone = _TestMicrophone();
    await tester.pumpWidget(
        MaterialApp(home: VoiceCommandsScreen(microphone: microphone)));
    await tester.pumpAndSettle();
    final picker = find.byType(DropdownButton<String>);
    expect(tester.widget<DropdownButton<String>>(picker).value, 'usb');
    expect(find.text('המיקרופון שנבחר לא נמצא ברשימה'), findsOneWidget);

    microphone.devices = [
      ...microphone.devices,
      const InputDevice(id: 'usb', label: 'USB microphone'),
    ];
    await tester.tap(find.byTooltip('רענן רשימת מיקרופונים'));
    await tester.pumpAndSettle();
    expect(find.text('USB microphone'), findsOneWidget);
    expect(await store.loadInputDevice(), 'usb');

    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ברירת המחדל של Windows').last);
    await tester.pumpAndSettle();
    expect(await store.loadInputDevice(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  for (final (language, title, direction) in [
    (AppLanguage.hebrew, 'מיקרופון לפקודות קוליות', TextDirection.rtl),
    (AppLanguage.english, 'Voice command microphone', TextDirection.ltr),
    (AppLanguage.yiddish, 'מיקראָפאָן פֿאַר קול־באַפֿעלן', TextDirection.rtl),
  ]) {
    testWidgets('Windows microphone picker respects ${language.name}',
        (tester) async {
      useMemoryPreferences();
      await tester.pumpWidget(MaterialApp(
        locale: language.frameworkLocale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegateFor(language),
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: VoiceCommandsScreen(microphone: _TestMicrophone()),
      ));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      final picker = find.byType(DropdownButton<String>);
      expect(Directionality.of(tester.element(picker)), direction);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('Bluetooth headset'), findsOneWidget);
    }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
  }

  testWidgets('Windows timer switches microphones without a fallback',
      (tester) async {
    final microphone = _TestMicrophone()..permission.complete(true);
    final profile = VoiceCommandProfile({
      for (final command in VoiceCommand.values)
        command: List.filled(
          VoiceCommandProfile.samplesPerCommand,
          extractVoiceTemplate(phrase(pitches[command]!)),
        ),
    }).withEnabled(true);
    var errors = 0;

    Future<void> showTimer(String? deviceId, VoiceTimerMode? mode) async {
      await tester.pumpWidget(VoiceCommandListener(
        profile: profile,
        mode: mode,
        projectId: 'project',
        inputDeviceId: deviceId,
        microphone: microphone,
        onCommand: (_) async {},
        onMicrophoneError: () => errors++,
        child: const SizedBox(),
      ));
      await tester.pumpAndSettle();
    }

    await showTimer('built-in', VoiceTimerMode.idle);
    expect(microphone.opened, ['built-in']);
    await showTimer('usb', VoiceTimerMode.idle);
    expect(microphone.opened, ['built-in', 'usb']);
    expect(errors, 1);
    await showTimer('built-in', VoiceTimerMode.idle);
    expect(microphone.opened, ['built-in', 'usb', 'built-in']);
    expect(microphone.audio.hasListener, isTrue);
    await showTimer('built-in', null);
    expect(microphone._audio, isNull);
    expect(errors, 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('Android waits for foreground after granting permission',
      (tester) async {
    useMemoryPreferences();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final microphone = _TestMicrophone();
    await tester.pumpWidget(
        MaterialApp(home: VoiceCommandsScreen(microphone: microphone)));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButton<String>), findsNothing);
    await tester.tap(find.byIcon(Icons.mic_none).first);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    microphone.permission.complete(true);
    await tester.pump();
    expect(microphone.starts, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(microphone.opened, [null]);
    microphone.audio.add(Uint8List(640));
    await tester.pump();
    expect(find.text('מקשיב… אמרו ״התחל כתיבה״.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pump();
    expect(find.text('לא נקלט משפט קצר. נסו שוב.'), findsOneWidget);
    expect(microphone.closes, 1);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('resetting one command preserves every other recording',
      (tester) async {
    useMemoryPreferences();
    final store = VoiceProfileStore();
    final initial = VoiceCommandProfile({
      for (final entry in pitches.entries)
        entry.key: [
          for (final speed in [0.94, 1.0, 1.06])
            extractVoiceTemplate(phrase(entry.value, speed: speed)),
        ],
    }).withEnabled(true);
    await store.save(initial);
    await tester.pumpWidget(const MaterialApp(home: VoiceCommandsScreen()));
    await tester.pumpAndSettle();
    final reset = find.byTooltip('אפס דוגמאות של סיימתי שורה');
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ביטול'));
    await tester.pumpAndSettle();
    expect((await store.load()).encode(), initial.encode());

    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'אפס דוגמאות'));
    await tester.pumpAndSettle();
    final saved = await store.load();
    expect(saved.samples[VoiceCommand.line], isEmpty);
    expect(
        saved.samples[VoiceCommand.start], initial.samples[VoiceCommand.start]);
    expect(
      saved.samples[VoiceCommand.takeBreak],
      initial.samples[VoiceCommand.takeBreak],
    );
    expect(saved.enabled, isFalse);
    expect(find.text('0 מתוך 3'), findsOneWidget);
    expect(find.text('3 מתוך 3'), findsNWidgets(2));
  });

  test('local profile matches unseen variants and rejects other sounds', () {
    final profile = VoiceCommandProfile({
      for (final entry in pitches.entries)
        entry.key: [
          for (final speed in [0.9, 1.0, 1.1])
            extractVoiceTemplate(phrase(entry.value, speed: speed)),
        ],
    }).withEnabled(true);
    final restored = VoiceCommandProfile.decode(profile.encode());
    expect(restored.enabled, isTrue);
    for (final entry in pitches.entries) {
      expect(
        matchVoiceCommand(
            (restored, phrase(entry.value, speed: 1.03, gain: 4700))),
        entry.key,
      );
    }
    expect(matchVoiceCommand((restored, phrase([250, 530, 140, 900, 680]))),
        isNull);
    expect(matchVoiceCommand((restored, Int16List(voiceSampleRate))), isNull);
    expect(VoiceCommandProfile.decode('broken').enabled, isFalse);
    expect(const VoiceCommandProfile({}).withEnabled(true).enabled, isFalse);
  });

  test('microphone frames reject noise bursts and long reading', () {
    final segmenter = VoiceSegments();
    final pcm = phrase(pitches[VoiceCommand.line]!);
    final bytes = pcmBytes(pcm, silence: voiceSampleRate ~/ 2);
    // Audio packets need not respect frame or sample boundaries.
    expect(segmenter.add(Uint8List.sublistView(bytes, 0, 1771)), isEmpty);
    final captured = segmenter.add(Uint8List.sublistView(bytes, 1771)).single;
    expect(captured.length / voiceSampleRate, closeTo(0.9, 0.12));
    final reading = Int16List.fromList([
      for (var i = 0; i < voiceSampleRate * 5; i++) i.isEven ? 3000 : -3000,
      ...pcm,
    ]);
    expect(segmenter.add(pcmBytes(reading, silence: voiceSampleRate ~/ 2)),
        isEmpty);
    expect(
        segmenter.add(pcmBytes(Int16List(640)..fillRange(0, 640, 2000),
            silence: voiceSampleRate ~/ 2)),
        isEmpty);
    expect(segmenter.add(bytes), hasLength(1));
  });

  test('keeps a quiet onset and a normal pause between words', () {
    final quietOnset = Int16List(1600)..fillRange(0, 1600, 120);
    final line = pitches[VoiceCommand.line]!;
    final spoken = Int16List.fromList([
      ...quietOnset,
      ...phrase(line.sublist(0, 2)),
      ...Int16List(voiceSampleRate * 32 ~/ 100),
      ...phrase(line.sublist(2)),
    ]);
    final utterance = VoiceSegments()
        .add(pcmBytes(spoken, silence: voiceSampleRate ~/ 2))
        .single;
    expect(utterance.take(quietOnset.length), orderedEquals(quietOnset));
    expect(utterance.length, greaterThanOrEqualTo(spoken.length));
    final profile = VoiceCommandProfile({
      for (final entry in pitches.entries)
        entry.key: [
          for (final speed in [0.94, 1.0, 1.06])
            extractVoiceTemplate(phrase(entry.value, speed: speed)),
        ],
    });
    expect(matchVoiceCommand((profile, utterance)), VoiceCommand.line);
  });

  test('voice repeats keep the original 30-second deadline', () async {
    final guard = VoiceCommandRepeatGuard();
    final first = Completer<bool>();
    final appliedAt = <int>[];
    Future<bool> recognize(int second,
            {String project = 'a',
            VoiceCommand command = VoiceCommand.line,
            Completer<bool>? save}) =>
        guard.run(
          command,
          projectId: project,
          heardAt: Duration(seconds: second),
          apply: () async {
            appliedAt.add(second);
            return save == null || await save.future;
          },
        );

    final saving = recognize(0, save: first);
    expect(appliedAt, [0]);
    expect(await recognize(1), isFalse);
    first.complete(true);
    expect(await saving, isTrue);
    expect(await recognize(5), isFalse);
    expect(await recognize(9, command: VoiceCommand.takeBreak), isTrue);
    expect(await recognize(12, project: 'b'), isTrue);
    expect(await recognize(29), isFalse);
    expect(await recognize(30), isTrue);
    expect(appliedAt, [0, 9, 12, 30]);
  });

  test('a voice action whose save failed can be retried immediately', () async {
    final guard = VoiceCommandRepeatGuard();
    Future<bool> recognize(int second, bool saved) => guard.run(
          VoiceCommand.line,
          projectId: 'a',
          heardAt: Duration(seconds: second),
          apply: () async => saved,
        );
    expect(await recognize(0, false), isFalse);
    expect(await recognize(1, true), isTrue);
    expect(await recognize(2, true), isFalse);
  });

  test('calibration accepts a clear phrase after noisier enrollment', () {
    final profile = VoiceCommandProfile({
      for (final entry in pitches.entries)
        entry.key: [
          for (final (index, speed) in [0.92, 1.0, 1.08].indexed)
            extractVoiceTemplate(phrase(
              entry.value,
              speed: speed,
              backgroundNoise: 120 + index * 15,
              seed: index,
            )),
        ],
    });
    for (final entry in pitches.entries) {
      final spoken =
          phrase(entry.value, speed: 1.04, backgroundNoise: 15, seed: 13);
      expect(matchVoiceCommand((profile, spoken)), entry.key);
    }
    final unrelated = phrase([250, 530, 140, 900, 680], backgroundNoise: 15);
    expect(matchVoiceCommand((profile, unrelated)), isNull);
  });

  test('replacing one recording preserves the closest pair', () {
    final line = pitches[VoiceCommand.line]!;
    final samples = [
      extractVoiceTemplate(phrase(line, speed: .97)),
      extractVoiceTemplate(phrase(pitches[VoiceCommand.takeBreak]!)),
      extractVoiceTemplate(phrase(line, speed: 1.03)),
    ];
    expect(voiceExampleToReplace(samples), 1);
  });

  test('timer mode only permits applicable commands', () {
    for (final mode in VoiceTimerMode.values) {
      final enabled = VoiceCommand.values.where(mode.allows);
      expect(
          enabled,
          switch (mode) {
            VoiceTimerMode.idle => [VoiceCommand.start, VoiceCommand.undo],
            VoiceTimerMode.paused => [
                VoiceCommand.start,
                VoiceCommand.resume,
                VoiceCommand.undo,
              ],
            VoiceTimerMode.writing => [
                VoiceCommand.line,
                VoiceCommand.takeBreak,
                VoiceCommand.undo,
              ],
            VoiceTimerMode.writingByWord => [
                VoiceCommand.takeBreak,
                VoiceCommand.undo,
              ],
          });
    }
  });

  VoiceCommandProfile fullProfile() => VoiceCommandProfile({
        for (final entry in pitches.entries)
          entry.key: [
            for (final speed in [0.94, 1.0, 1.06])
              extractVoiceTemplate(phrase(entry.value, speed: speed)),
          ],
      }).withEnabled(true);

  /// Recognition runs in another isolate. Let real time pass for it, then
  /// let the test's own clock deliver what it sent back.
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 150 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }

  test('an upgrade keeps commands on without the new phrases', () {
    final core = VoiceCommandProfile({
      for (final command in VoiceCommand.core)
        command: [
          for (final speed in [0.94, 1.0, 1.06])
            extractVoiceTemplate(phrase(pitches[command]!, speed: speed)),
        ],
    }).withEnabled(true);
    expect(core.enabled, isTrue);
    final saved = jsonDecode(core.encode()) as Map<String, dynamic>;
    // What an earlier version wrote: no keys for the newer commands.
    expect(saved.keys.toSet(), {'version', 'enabled', 'start', 'line', 'takeBreak'});
    final restored = VoiceCommandProfile.decode(core.encode());
    expect(restored.enabled, isTrue);
    expect(restored.isComplete(VoiceCommand.undo), isFalse);

    // An optional command with only some of its recordings is never matched.
    final partial = VoiceCommandProfile({
      ...core.samples,
      VoiceCommand.undo: [
        extractVoiceTemplate(phrase(pitches[VoiceCommand.undo]!)),
      ],
    }, enabled: true);
    expect(partial.enabled, isTrue);
    expect(
        matchVoiceCommand(
            (partial, phrase(pitches[VoiceCommand.undo]!, speed: 1.02))),
        isNull);
    expect(
        matchVoiceCommand(
            (partial, phrase(pitches[VoiceCommand.line]!, speed: 1.03))),
        VoiceCommand.line);
  });

  test('two phrases that lead back to writing do not cancel each other', () {
    final start = pitches[VoiceCommand.start]!;
    final profile = VoiceCommandProfile({
      for (final entry in pitches.entries)
        entry.key: [
          for (final speed in [0.94, 1.0, 1.06])
            extractVoiceTemplate(phrase(
              entry.key == VoiceCommand.resume ? start : entry.value,
              speed: entry.key == VoiceCommand.resume ? speed * 1.05 : speed,
            )),
        ],
    });
    expect(matchVoiceCommand((profile, phrase(start, speed: 1.02))),
        anyOf(VoiceCommand.start, VoiceCommand.resume));
    final unrelated = matchVoiceCommandDetailed(
        (profile, phrase([250, 530, 140, 900, 680])));
    expect(unrelated.command, isNull);
    expect(unrelated.near, isNull);
  });

  test('the model takes the new phrases and asks again about partial ones', () {
    expect(voiceCommandFromTranscript('חזור לכתיבה'), VoiceCommand.resume);
    expect(voiceCommandFromTranscript('בטל פעולה.'), VoiceCommand.undo);
    expect(voiceCommandFromTranscript('ביטול פעולה'), VoiceCommand.undo);
    expect(voiceCommandFromTranscript('בטל'), isNull);
    expect(voiceNearMissFromTranscript('סיימתי שורה אחת'), VoiceCommand.line);
    expect(
        voiceNearMissFromTranscript('עוד לא סיימתי שורה'), VoiceCommand.line);
    expect(voiceNearMissFromTranscript('בטל'), isNull);
    expect(voiceNearMissFromTranscript('ויאמר משה'), isNull);
  });

  test('an undone action can be said again at once', () async {
    final guard = VoiceCommandRepeatGuard();
    Future<bool> line(int second) => guard.run(
          VoiceCommand.line,
          projectId: 'a',
          heardAt: Duration(seconds: second),
          apply: () async => true,
        );
    expect(await line(0), isTrue);
    expect(
        guard.isRepeat(VoiceCommand.line,
            projectId: 'a', heardAt: const Duration(seconds: 3)),
        isTrue);
    guard.forget(VoiceCommand.line, projectId: 'a');
    expect(
        guard.isRepeat(VoiceCommand.line,
            projectId: 'a', heardAt: const Duration(seconds: 4)),
        isFalse);
    expect(await line(4), isTrue);
  });

  test('every refused command says why, in three languages', () {
    for (final mode in VoiceTimerMode.values) {
      for (final command in VoiceCommand.values) {
        if (mode.allows(command)) continue;
        expect(voiceRefusal(command, mode), isNot(VoiceOutcome.failed),
            reason: '$command in $mode');
      }
    }
    expect(voiceRefusal(VoiceCommand.line, VoiceTimerMode.paused),
        VoiceOutcome.onBreak);
    expect(voiceRefusal(VoiceCommand.line, VoiceTimerMode.writingByWord),
        VoiceOutcome.byWord);
    expect(voiceRefusal(VoiceCommand.resume, VoiceTimerMode.idle),
        VoiceOutcome.notOnBreak);
    const languages = [
      AppLocalizations(Locale('he')),
      AppLocalizations(Locale('en')),
      AppLocalizations(Locale('yi')),
    ];
    for (final outcome in VoiceOutcome.values) {
      for (final command in VoiceCommand.values) {
        final texts = [
          for (final l10n in languages)
            voiceOutcomeMessage(l10n, command, outcome,
                undone: VoiceCommand.line),
        ];
        expect(texts.every((text) => text.trim().isNotEmpty), isTrue);
        expect(texts.toSet(), hasLength(3), reason: '$command $outcome');
      }
    }
  });

  test('each answer has its own sound and none of them is loud', () {
    final sounds = {
      for (final cue in VoiceCue.values) cue: buildVoiceCueWav(cue)
    };
    for (final MapEntry(key: cue, value: wav) in sounds.entries) {
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      final data = ByteData.sublistView(wav);
      expect(data.getUint32(40, Endian.little), wav.length - 44);
      var peak = 0;
      for (var i = 44; i < wav.length; i += 2) {
        peak = math.max(peak, data.getInt16(i, Endian.little).abs());
      }
      expect(peak, lessThan(32767 * 0.6), reason: '$cue');
      expect(peak, greaterThan(32767 * 0.2), reason: '$cue');
    }
    expect({for (final wav in sounds.values) Object.hashAll(wav)},
        hasLength(VoiceCue.values.length));
    expect(voiceCueFor(VoiceCommand.line, VoiceOutcome.applied), VoiceCue.line);
    expect(voiceCueFor(VoiceCommand.resume, VoiceOutcome.applied),
        VoiceCue.writing);
    expect(voiceCueFor(VoiceCommand.undo, VoiceOutcome.applied), VoiceCue.undo);
    expect(voiceCueFor(VoiceCommand.line, VoiceOutcome.onBreak),
        VoiceCue.refused);
  });

  test('the recognition log keeps the last 50 lines', () async {
    useMemoryPreferences();
    final log = VoiceLog();
    for (var i = 0; i < 55; i++) {
      log.add(VoiceLogEntry(
        at: DateTime(2026, 12, 7, 10, 0, i),
        kind: VoiceOutcome.applied.name,
        command: VoiceCommand.line,
        fromModel: i.isEven,
      ));
    }
    await log.flush();
    final saved = await VoiceProfileStore().loadLog();
    expect(saved, hasLength(VoiceLogEntry.limit));
    expect(saved.first.at.second, 5);
    expect(saved.first.command, VoiceCommand.line);
    expect(saved.last.fromModel, isTrue);
    // A newer version's entry is kept and shown, not dropped.
    final future = VoiceLogEntry.decodeAll(
        '[{"at":"2026-12-07T10:00:00","kind":"sung","command":"sing"}]');
    expect(future.single.command, isNull);
    expect(
        voiceLogMessage(const AppLocalizations(Locale('he')), future.single),
        'אירוע לא מוכר');
    expect(VoiceLogEntry.decodeAll('not json'), isEmpty);
    await VoiceProfileStore().clearLog();
    expect(await VoiceProfileStore().loadLog(), isEmpty);
  });

  testWidgets('a phrase heard during recognition waits instead of being lost',
      (tester) async {
    final microphone = _TestMicrophone()..permission.complete(true);
    final status = ValueNotifier(VoiceListenStatus.off);
    addTearDown(status.dispose);
    final heard = <VoiceCommand>[];
    final firstDone = Completer<void>();
    await tester.pumpWidget(VoiceCommandListener(
      profile: fullProfile(),
      mode: VoiceTimerMode.writing,
      projectId: 'project',
      microphone: microphone,
      status: status,
      onCommand: (command) async {
        heard.add(command);
        if (heard.length == 1) await firstDone.future;
      },
      onMicrophoneError: () {},
      child: const SizedBox(),
    ));
    await tester.pump();
    expect(status.value, VoiceListenStatus.listening);

    microphone.audio.add(pcmBytes(phrase(pitches[VoiceCommand.line]!),
        silence: voiceSampleRate ~/ 2));
    await tester.pump();
    await settle(tester, () => heard.isNotEmpty);
    expect(heard, [VoiceCommand.line]);
    // Said while the first command is still being carried out.
    microphone.audio.add(pcmBytes(phrase(pitches[VoiceCommand.takeBreak]!),
        silence: voiceSampleRate ~/ 2));
    await tester.pump();
    await settle(tester, () => false);
    expect(heard, [VoiceCommand.line]);
    firstDone.complete();
    await settle(tester, () => heard.length == 2);
    expect(heard, [VoiceCommand.line, VoiceCommand.takeBreak]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed microphone is tried again and reported once',
      (tester) async {
    final microphone = _TestMicrophone()..permission.complete(true);
    microphone.devices = const [];
    final status = ValueNotifier(VoiceListenStatus.off);
    addTearDown(status.dispose);
    var errors = 0;
    var recovered = 0;
    await tester.pumpWidget(VoiceCommandListener(
      profile: fullProfile(),
      mode: VoiceTimerMode.idle,
      projectId: 'project',
      inputDeviceId: 'usb',
      microphone: microphone,
      status: status,
      onCommand: (_) async {},
      onMicrophoneError: () => errors++,
      onMicrophoneRecovered: () => recovered++,
      child: const SizedBox(),
    ));
    await tester.pump();
    expect(microphone.opened, ['usb']);
    expect(errors, 1);
    expect(status.value, VoiceListenStatus.unavailable);

    await tester.pump(const Duration(seconds: 2));
    expect(microphone.opened, ['usb', 'usb']);
    expect(errors, 1);

    microphone.devices = const [InputDevice(id: 'usb', label: 'USB')];
    await tester.pump(const Duration(seconds: 5));
    expect(microphone.opened, ['usb', 'usb', 'usb']);
    expect(status.value, VoiceListenStatus.listening);
    microphone.audio.add(Uint8List(640));
    await tester.pump();
    expect(recovered, 1);
    expect(errors, 1);
    await tester.pumpWidget(const SizedBox());
    expect(microphone._audio, isNull);
  });

  for (final (language, label, direction) in [
    (AppLanguage.hebrew, 'מקשיב', TextDirection.rtl),
    (AppLanguage.english, 'Listening', TextDirection.ltr),
    (AppLanguage.yiddish, 'הערט זיך צו', TextDirection.rtl),
  ]) {
    testWidgets('the listening indicator and answer read in ${language.name}',
        (tester) async {
      final status = ValueNotifier(VoiceListenStatus.listening);
      addTearDown(status.dispose);
      var opened = 0;
      late AppLocalizations l10n;
      await tester.pumpWidget(MaterialApp(
        locale: language.frameworkLocale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegateFor(language),
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(builder: (context) {
          l10n = context.l10n;
          return Scaffold(
            appBar: AppBar(actions: [
              VoiceStatusButton(
                status: status,
                compact: false,
                onPressed: () => opened++,
              ),
            ]),
            body: VoiceAnswerBanner(answer: (
              text: voiceOutcomeMessage(
                  l10n, VoiceCommand.line, VoiceOutcome.applied),
              tone: VoiceAnswerTone.done,
            )),
          );
        }),
      ));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(Directionality.of(tester.element(find.text(label))), direction);
      expect(
          find.text(voiceOutcomeMessage(
              l10n, VoiceCommand.line, VoiceOutcome.applied)),
          findsOneWidget);
      await tester.tap(find.text(label));
      expect(opened, 1);
      status.value = VoiceListenStatus.unavailable;
      await tester.pump();
      expect(find.byIcon(Icons.mic_off), findsOneWidget);
    });
  }
}
