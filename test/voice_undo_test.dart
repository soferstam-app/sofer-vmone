import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sofer_vmone/home_screen.dart';
import 'package:sofer_vmone/home/voice_feedback.dart';
import 'package:sofer_vmone/room/room_models.dart';
import 'package:sofer_vmone/room/scribe_room_runtime.dart';
import 'package:sofer_vmone/logic/voice_commands.dart';
import 'package:sofer_vmone/logic/voice_microphone.dart';
import 'package:sofer_vmone/models.dart';
import 'package:sofer_vmone/storage_service.dart';
import 'package:sofer_vmone/theme/app_theme.dart';

/// Voice commands said to the real timer screen, from synthetic sounds through
/// recognition to what is stored, and back again with "בטל פעולה".
class _Microphone extends VoiceMicrophone {
  StreamController<Uint8List>? audio;

  @override
  Future<bool> hasPermission({required bool request}) async => true;

  @override
  Future<Stream<Uint8List>> open({String? deviceId}) async {
    audio = StreamController<Uint8List>();
    return audio!.stream;
  }

  @override
  Future<void> close() async {
    final controller = audio;
    audio = null;
    if (controller != null) unawaited(controller.close());
  }
}

const _pitches = {
  VoiceCommand.start: [400, 690, 900, 1200, 510],
  VoiceCommand.line: [900, 340, 460, 690, 1400],
  VoiceCommand.takeBreak: [1200, 1020, 510, 470, 450],
  VoiceCommand.resume: [700, 1150, 380, 900, 560],
  VoiceCommand.undo: [300, 1500, 820, 610, 1300],
};

Int16List _phrase(List<int> pitches, {double speed = 1}) {
  final partSize = (voiceSampleRate * .18 / speed).round();
  return Int16List.fromList([
    for (final pitch in pitches)
      for (var i = 0; i < partSize; i++)
        (6500 *
                math.sin(2 * math.pi * pitch * i / voiceSampleRate) *
                math.sin(math.pi * i / partSize))
            .round(),
  ]);
}

Uint8List _withSilence(Int16List samples) {
  final bytes = ByteData((samples.length + voiceSampleRate ~/ 2) * 2);
  for (var i = 0; i < samples.length; i++) {
    bytes.setInt16(i * 2, samples[i], Endian.little);
  }
  return bytes.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final project = Project(
    id: 'sefer',
    name: 'ספר תורה',
    type: ProjectType.sefer,
    price: 420,
    expenses: 0,
    targetDaily: 0,
    targetMonthly: 0,
    linesPerPage: 42,
    totalPages: 245,
  );

  Map<String, Object> initial({required bool smart, bool running = true}) => {
        'projects': jsonEncode([project.toJson()]),
        'history': jsonEncode([]),
        'smart_workflow_enabled': smart,
        'last_project': project.id,
        if (running)
          'timer_state': jsonEncode({
            'isPaused': false,
            'sessionStartTime': DateTime.now().toIso8601String(),
            'accumulatedElapsedSeconds': 6 * 60,
            'accumulatedBreakSeconds': 0,
            'lastLapElapsedSeconds': 5 * 60,
            'previousLineDurationSeconds': 5 * 60,
            'isSmart': smart,
            'projectId': project.id,
            'smartCurrentPage': 7,
            'smartCurrentLine': 12,
            'smartStartPage': 7,
            'smartStartLine': 12,
            'smartRecordedElapsedSeconds': smart ? 5 * 60 : 0,
            'smartSavedAny': smart,
            'smartSavedLines': smart ? 1 : 0,
            'smartEntryId': 'smart-entry',
          }),
      };

  late _Microphone microphone;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    await VoiceProfileStore().save(VoiceCommandProfile({
      for (final entry in _pitches.entries)
        entry.key: [
          for (final speed in [0.94, 1.0, 1.06])
            extractVoiceTemplate(_phrase(entry.value, speed: speed)),
        ],
    }).withEnabled(true));
    microphone = _Microphone();
  });
  tearDown(() => StorageService.demoStore = null);

  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeBuilder.build(AppTheme.modern)
          .copyWith(splashFactory: NoSplash.splashFactory),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: SoferHome(voiceMicrophone: microphone),
      ),
    ));
    await settle(tester, () => microphone.audio != null);
    expect(microphone.audio, isNotNull, reason: 'the timer opens the microphone');
  }

  Future<void> say(WidgetTester tester, VoiceCommand command,
      {required String answer}) async {
    microphone.audio!.add(_withSilence(_phrase(_pitches[command]!, speed: 1.02)));
    await settle(tester, () => find.text(answer).evaluate().isNotEmpty);
    expect(find.text(answer), findsOneWidget);
    // The answer is not taken for the next phrase.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 950)));
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('a Scribe Room window never opens the microphone',
      (tester) async {
    StorageService.demoStore = MemoryStore(initial(smart: false));
    ScribeRoomRuntime.session = ScribeRoomSession(
      profile: ScribeRoomProfile(
          id: 'p1', name: 'דוד', createdAt: DateTime(2026, 12, 22)),
      isPrimary: true,
    );
    addTearDown(() => ScribeRoomRuntime.session = null);
    tester.view.physicalSize = const Size(1000, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeBuilder.build(AppTheme.modern)
          .copyWith(splashFactory: NoSplash.splashFactory),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: SoferHome(voiceMicrophone: microphone),
      ),
    ));
    var turns = 0;
    await settle(tester, () => ++turns > 40);
    expect(find.byKey(const ValueKey('scribe-room-profile-name')),
        findsOneWidget);
    expect(microphone.audio, isNull);
    expect(find.byType(VoiceStatusButton), findsNothing);
    await finish(tester);
  });

  testWidgets('a line said by mistake in plain mode is taken back',
      (tester) async {
    StorageService.demoStore = MemoryStore(initial(smart: false));
    await pumpHome(tester);
    await say(tester, VoiceCommand.line, answer: 'השורה נרשמה');
    var state = await StorageService().getTimerState();
    expect(state['lastLapElapsedMs'], greaterThanOrEqualTo(6 * 60 * 1000));

    await say(tester, VoiceCommand.undo, answer: 'בוטל: סימון השורה');
    state = await StorageService().getTimerState();
    expect(state['lastLapElapsedMs'], 5 * 60 * 1000);
    expect(state['previousLineDurationMs'], 5 * 60 * 1000);

    // Nothing is left to undo, and the line can be said again at once.
    await say(tester, VoiceCommand.undo,
        answer: 'אין פעולה קולית מהדקה האחרונה לביטול.');
    await say(tester, VoiceCommand.line, answer: 'השורה נרשמה');
    await finish(tester);
  });

  testWidgets('a line said by mistake in smart mode leaves no record',
      (tester) async {
    StorageService.demoStore = MemoryStore(initial(smart: true));
    await pumpHome(tester);
    await say(tester, VoiceCommand.line, answer: 'השורה נרשמה');
    expect(await StorageService().loadHistory(), hasLength(1));
    expect((await StorageService().getTimerState())['smartCurrentLine'], 13);

    await say(tester, VoiceCommand.undo, answer: 'בוטל: סימון השורה');
    // Taken back the way every record is deleted: it stays as a tombstone.
    final saved = await StorageService().loadHistory();
    expect(saved.where((session) => !session.isDeleted), isEmpty);
    expect(saved.single.isDeleted, isTrue);
    final state = await StorageService().getTimerState();
    expect(state['smartCurrentLine'], 12);
    expect(state['smartStartLine'], 12);
    expect(state['smartRecordedElapsedMs'], 5 * 60 * 1000);
    expect(state['lastLapElapsedMs'], 5 * 60 * 1000);
    await finish(tester);
  });

  testWidgets('an undone break counts as writing time', (tester) async {
    StorageService.demoStore = MemoryStore(initial(smart: false));
    await pumpHome(tester);
    await say(tester, VoiceCommand.takeBreak, answer: 'יצאתם להפסקה');
    expect((await StorageService().getTimerState())['isPaused'], isTrue);
    await say(tester, VoiceCommand.line,
        answer: 'לא בוצע: אתם בהפסקה. אמרו קודם ״חזור לכתיבה״.');

    await say(tester, VoiceCommand.undo, answer: 'בוטל: היציאה להפסקה');
    final state = await StorageService().getTimerState();
    expect(state['isPaused'], isFalse);
    expect(state['accumulatedBreakMs'], 0);
    expect(state['accumulatedElapsedMs'], greaterThanOrEqualTo(6 * 60 * 1000));
    await finish(tester);
  });

  testWidgets('a start said by mistake leaves no sitting behind',
      (tester) async {
    StorageService.demoStore = MemoryStore(initial(smart: false, running: false));
    await pumpHome(tester);
    await say(tester, VoiceCommand.line,
        answer: 'לא בוצע: הכתיבה עוד לא התחילה.');
    await say(tester, VoiceCommand.start, answer: 'הכתיבה התחילה');
    expect(await StorageService().getTimerState(), isNotEmpty);

    await say(tester, VoiceCommand.undo, answer: 'בוטל: התחלת הכתיבה');
    expect(await StorageService().getTimerState(), isEmpty);
    expect(await StorageService().loadHistory(), isEmpty);
    await finish(tester);
  });

  testWidgets('undo follows the last voice action and stops at a button',
      (tester) async {
    StorageService.demoStore = MemoryStore(initial(smart: false));
    await pumpHome(tester);
    await say(tester, VoiceCommand.takeBreak, answer: 'יצאתם להפסקה');
    await say(tester, VoiceCommand.resume, answer: 'חזרתם לכתיבה');
    await say(tester, VoiceCommand.undo, answer: 'בוטל: החזרה לכתיבה');
    expect((await StorageService().getTimerState())['isPaused'], isTrue);

    Future<void> resumeByHand() async {
      await tester.runAsync(() async {
        await tester.tap(find.text('המשך'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(tester, () => false);
    }

    await resumeByHand();
    expect((await StorageService().getTimerState())['isPaused'], isFalse);
    await say(tester, VoiceCommand.takeBreak, answer: 'יצאתם להפסקה');
    // Back to writing by hand: that break is no longer the voice's to undo.
    await resumeByHand();
    await say(tester, VoiceCommand.undo,
        answer: 'אין פעולה קולית מהדקה האחרונה לביטול.');
    expect((await StorageService().getTimerState())['isPaused'], isFalse);
    await finish(tester);
  });
}
