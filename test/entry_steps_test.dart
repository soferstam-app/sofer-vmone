import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sofer_vmone/entry/entry_draft.dart';
import 'package:sofer_vmone/entry/entry_sheet.dart';
import 'package:sofer_vmone/logic/hebrew_clock.dart';
import 'package:sofer_vmone/models.dart';
import 'package:sofer_vmone/storage_service.dart';
import 'package:sofer_vmone/theme/app_theme.dart';
import 'package:sofer_vmone/widgets/kod_surface.dart';

/// The entry form of the fourth look: one question to a screen.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => (FontLoader('Heebo')
        ..addFont(rootBundle.load('assets/fonts/Heebo-var.ttf')))
      .load());
  tearDown(() => StorageService.demoStore = null);

  Project project(String id, ProjectType type) => Project(
        id: id,
        name: 'פרויקט $id',
        type: type,
        price: 100,
        expenses: 0,
        targetDaily: 0,
        targetMonthly: 0,
        linesPerPage: 42,
        totalPages: type == ProjectType.sefer ? 245 : null,
        targetUnits: type == ProjectType.sefer ? null : 10,
      );
  final sefer = project('ס', ProjectType.sefer);
  final mezuza = project('מ', ProjectType.mezuza);
  final tefillin = project('ת', ProjectType.tefillin);

  late List<EntrySave> saved;
  setUp(() => saved = []);

  Future<void> open(
    WidgetTester tester,
    Project? chosen, {
    List<WorkSession> history = const [],
    bool manual = true,
    Size size = const Size(1100, 760),
    double text = 1,
    EntryDraft? draft,
    Map<String, Object> stored = const {
      'last_positions': '{"ס":{"page":47,"line":12}}'
    },
  }) async {
    StorageService.demoStore = MemoryStore({...stored});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeBuilder.build(AppTheme.kod),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            child: const Text('פתיחה'),
            onPressed: () => showEntrySheet(
              context: context,
              isManual: manual,
              projects: [sefer, mezuza, tefillin],
              history: history,
              useGregorianDates: false,
              dayStart: DayStart.midnight,
              onProjectCreated: (_) {},
              onSave: (save) async => saved.add(save),
              initialProject: chosen,
              measuredTime: const Duration(minutes: 50),
              measuredEnd: DateTime(2026, 12, 21, 12),
              initialDraft: draft,
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('פתיחה'));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String label) async {
    final target = find.text(label);
    expect(target, findsWidgets, reason: 'no "$label" on this screen');
    await tester.ensureVisible(target.last);
    await tester.pumpAndSettle();
    await tester.tap(target.last);
    await tester.pumpAndSettle();
  }

  testWidgets('a page: the start is known, so only the end is asked',
      (tester) async {
    await open(tester, sefer);
    expect(find.text('עד איזו שורה הגעת?'), findsOneWidget);
    expect(find.textContaining('שורה 12'), findsOneWidget);
    await press(tester, 'המשך');
    expect(find.text('עד איזו שורה הגעת?'), findsOneWidget,
        reason: 'no line was given yet');
    await press(tester, '30');
    await press(tester, 'המשך');
    expect(find.text('מתי כתבת?'), findsOneWidget);
    await press(tester, 'היום');
    expect(find.text('כמה זמן כתבת?'), findsOneWidget);
    await press(tester, 'שעתיים');
    await press(tester, 'המשך');
    expect(find.text('לשמור?'), findsOneWidget);
    await press(tester, 'שמור וסגור');
    final record = saved.single.sessions.single;
    expect((record.amount, record.startLine, record.endLine), (47, 12, 30));
    expect(record.duration, const Duration(hours: 2));
    expect(record.isManual, isTrue);
    expect(find.text('פתיחה'), findsOneWidget);
  });

  testWidgets('a stretch over two pages', (tester) async {
    await open(tester, sefer);
    await press(tester, '+');
    await press(tester, '5');
    await press(tester, 'המשך');
    await press(tester, 'אתמול');
    await press(tester, 'בלי זמן');
    await press(tester, 'המשך');
    await press(tester, 'שמור וסגור');
    expect([
      for (final s in saved.single.sessions) (s.amount, s.startLine, s.endLine)
    ], [
      (47, 12, 42),
      (48, 1, 5)
    ]);
    expect(saved.single.sessions.first.timeRecorded, isFalse);
  });

  testWidgets('the start is asked when nothing is known, and can be changed',
      (tester) async {
    await open(tester, sefer, stored: const {});
    expect(find.text('מאיפה התחלת?'), findsOneWidget);
    await press(tester, '3');
    await press(tester, 'המשך');
    expect(find.textContaining('שורה 3'), findsOneWidget);
    await press(tester, 'שינוי');
    await press(tester, '7');
    await press(tester, 'המשך');
    await press(tester, '9');
    await press(tester, 'המשך');
    await press(tester, 'כתיבה קודמת');
    expect(find.text('לשמור?'), findsOneWidget,
        reason: 'work with no day is not asked how long');
    await press(tester, 'שמור וסגור');
    expect(saved.single.backlogOnly, isTrue);
    expect(saved.single.sessions.single.startLine, 7);
    expect(saved.single.sessions.single.endLine, 9);
  });

  testWidgets('from the summary an answer is changed and nothing else asked',
      (tester) async {
    await open(tester, sefer);
    await press(tester, '20');
    await press(tester, 'המשך');
    await press(tester, 'כתיבה קודמת');
    await press(tester, 'מה נכתב');
    await press(tester, '22');
    await press(tester, 'המשך');
    expect(find.text('לשמור?'), findsOneWidget);
    await press(tester, 'מתי');
    await press(tester, 'היום');
    expect(find.text('כמה זמן כתבת?'), findsOneWidget,
        reason: 'a day given to work that had none still needs a length');
    await press(tester, 'המשך');
    await press(tester, 'שמור וסגור');
    expect(saved.single.sessions.single.endLine, 22);
    expect(saved.single.backlogOnly, isFalse);
  });

  WorkSession part({required int endLine, int? mezuzaIndex, int? parshiya}) =>
      WorkSession(
        id: 'part',
        projectId: parshiya == null ? 'מ' : 'ת',
        startTime: DateTime(2026, 12, 1, 9),
        endTime: DateTime(2026, 12, 1, 10),
        amount: 1,
        startLine: parshiya == null ? 0 : 1,
        endLine: endLine,
        mezuzaIndex: mezuzaIndex,
        tefillinType: parshiya == null ? null : 'head',
        parshiya: parshiya,
        pairIndex: parshiya == null ? null : 1,
        description: '',
        isManual: true,
      );

  testWidgets('a mezuza carried on, and a new one stopped part-way',
      (tester) async {
    await open(tester, mezuza,
        history: [part(endLine: 8, mezuzaIndex: 3)]);
    await press(tester, 'המשך מזוזה 3');
    expect(find.textContaining('משורה 9'), findsOneWidget);
    await press(tester, '15');
    await press(tester, 'המשך');
    await press(tester, 'כתיבה קודמת');
    await press(tester, 'שמור וסגור');
    expect(saved.single.sessions.single.mezuzaIndex, 3);
    expect(saved.single.sessions.single.endLine, 7);

    saved.clear();
    await open(tester, mezuza);
    expect(find.text('כמה מזוזות כתבת?'), findsOneWidget);
    await press(tester, '+');
    await press(tester, '+');
    await press(tester, 'המשך');
    await press(tester, 'לא, עצרתי באמצע');
    await press(tester, '11');
    await press(tester, 'המשך');
    await press(tester, 'היום');
    await press(tester, 'המשך');
    await press(tester, 'שמור וסגור');
    expect(saved.single.sessions.single.amount, 3);
    expect(saved.single.sessions.single.endLine, 11);
  });

  testWidgets('tefillin: a set, a parshiya carried on, and a new one',
      (tester) async {
    await open(tester, tefillin);
    await press(tester, 'זוג שלם');
    await press(tester, 'המשך');
    await press(tester, 'כתיבה קודמת');
    await press(tester, 'שמור וסגור');
    expect(saved.single.sessions.single.amount, 1);
    expect(saved.single.sessions.single.parshiya, isNull);

    saved.clear();
    await open(tester, tefillin, history: [part(endLine: 2, parshiya: 1)]);
    await press(tester, 'המשך קדש');
    expect(find.text('עד איזו שורה הגעת?'), findsOneWidget);
    await press(tester, 'המשך');
    await press(tester, 'כתיבה קודמת');
    await press(tester, 'הוסף עוד');
    expect(saved.single.sessions.single.startLine, 3);
    expect(saved.single.sessions.single.endLine, 4);
    // The form is ready for the parshiya after it.
    expect(find.text('נוסף. אפשר להזין עוד.'), findsOneWidget);
    expect(find.text('המשך והיה כי יביאך'), findsOneWidget);

    saved.clear();
    await open(tester, tefillin, history: [part(endLine: 2, parshiya: 1)]);
    await press(tester, 'פרשייה אחת');
    await press(tester, 'תפילין של יד');
    await press(tester, 'קדש');
    expect(find.text('באיזה זוג?'), findsOneWidget);
    await press(tester, 'המשך');
    await press(tester, '5');
    await press(tester, 'המשך');
    await press(tester, 'כתיבה קודמת');
    await press(tester, 'שמור וסגור');
    final record = saved.single.sessions.single;
    expect((record.tefillinType, record.parshiya, record.pairIndex),
        ('hand', 1, 1));
    expect(record.endLine, 5);
  });

  testWidgets('a rule broken is said at the question, not at the end',
      (tester) async {
    await open(tester, sefer);
    await tester.enterText(find.byType(TextField), '900');
    await tester.pumpAndSettle();
    await press(tester, '4');
    await press(tester, 'המשך');
    expect(find.byType(KodNote), findsOneWidget);
    expect(find.text('עד איזו שורה הגעת?'), findsOneWidget);
    expect(saved, isEmpty);
  });

  testWidgets('a measured sitting is not asked when or how long',
      (tester) async {
    await open(tester, sefer, manual: false);
    await press(tester, '14');
    await press(tester, 'המשך');
    expect(find.text('לשמור?'), findsOneWidget);
    expect(find.textContaining('נמדדו'), findsOneWidget);
    await press(tester, 'הוסף עוד');
    expect(saved.single.sessions.single.duration, const Duration(minutes: 50));
    await press(tester, '20');
    await press(tester, 'המשך');
    expect(find.textContaining('כבר נרשם'), findsOneWidget);
    await press(tester, 'שמור וסגור');
    // The same lines again, on purpose: the usual question about it.
    await press(tester, 'שמור בכל זאת');
    expect(saved.last.sessions.single.timeRecorded, isFalse);
  });

  testWidgets('back walks back, and leaving a touched form asks first',
      (tester) async {
    await open(tester, sefer);
    await press(tester, '20');
    await press(tester, 'המשך');
    await press(tester, 'חזרה');
    expect(find.text('עד איזו שורה הגעת?'), findsOneWidget);
    await press(tester, 'חזרה');
    expect(find.text('לבטל את ההזנה?'), findsOneWidget);
    await press(tester, 'המשך בהזנה');
    await press(tester, 'ביטול');
    await press(tester, 'בטל את ההזנה');
    expect(find.text('פתיחה'), findsOneWidget);

    await open(tester, sefer);
    await press(tester, 'חזרה');
    expect(find.text('פתיחה'), findsOneWidget, reason: 'nothing to lose');
  });

  testWidgets('a draft opens on what it already says', (tester) async {
    await open(tester, sefer,
        draft: EntryDraft(
          projectId: 'ס',
          entryId: 'e',
          isManual: true,
          date: DateTime(2026, 12, 20),
          pageFrom: 'ה',
          lineFrom: '2',
          lineTo: '10',
        ));
    expect(find.text('לשמור?'), findsOneWidget);
    await press(tester, 'שמור וסגור');
    expect(saved.single.sessions.single.amount, 5);
  });

  testWidgets('on an ordinary phone each question is seen whole',
      (tester) async {
    double hidden() => tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable))
            .first)
        .position
        .maxScrollExtent;
    for (final p in [sefer, mezuza, tefillin]) {
      await open(tester, p, size: const Size(375, 720));
      for (var i = 0; i < 6; i++) {
        final question = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .firstWhere((t) => t.endsWith('?'));
        expect(hidden(), 0, reason: '$question (${p.id})');
        if (question == 'לשמור?') break;
        if (p == sefer && i == 0) await press(tester, '20');
        await press(tester, 'המשך');
      }
    }
  });

  testWidgets('nothing runs over on a small phone or in large type',
      (tester) async {
    for (final (size, text) in const [
      (Size(360, 640), 1.0),
      (Size(360, 640), 1.8),
      (Size(1100, 760), 1.8),
    ]) {
      for (final p in [sefer, mezuza, tefillin]) {
        await open(tester, p, size: size, text: text, history: [
          part(endLine: 8, mezuzaIndex: 3),
          part(endLine: 2, parshiya: 1)
        ]);
        expect(tester.takeException(), isNull, reason: '${p.id} $size $text');
        if (p == sefer) await press(tester, '20');
        for (var i = 0; i < 6; i++) {
          if (find.text('לשמור?').evaluate().isNotEmpty) break;
          await press(tester, 'המשך');
          expect(tester.takeException(), isNull, reason: '${p.id} $size $text');
        }
        expect(find.text('לשמור?'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });
}
