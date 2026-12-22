// The hours of the clock in the writing journal: when an entry was written,
// when the day began and ended, and what is not known and so not said.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sofer_vmone/entry/entry_sheet.dart';
import 'package:sofer_vmone/entry/journal_inline_editor.dart';
import 'package:sofer_vmone/logic/hebrew_clock.dart';
import 'package:sofer_vmone/logic/writing_journal.dart';
import 'package:sofer_vmone/logic/writing_timeline.dart';
import 'package:sofer_vmone/models.dart';
import 'package:sofer_vmone/plan/plan_export.dart';
import 'package:sofer_vmone/storage_service.dart';
import 'package:sofer_vmone/theme/app_theme.dart';
import 'package:sofer_vmone/writing_journal_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => StorageService.demoStore = null);

  final day = DateTime(2026, 10, 15);
  final project = Project(
      id: 'p',
      name: 'ספר בדיקה',
      type: ProjectType.sefer,
      price: 420,
      expenses: 0,
      targetDaily: 0,
      targetMonthly: 0,
      totalPages: 245,
      linesPerPage: 42);
  String he({required String he, required String en, String? yi}) => he;
  DateTime at(int hour, [int minute = 0, int second = 0]) =>
      DateTime(2026, 10, 15, hour, minute, second);

  /// A sitting as the timer files it: its length on the clock, and beside it
  /// the hours it was really written in.
  WorkSession timed(String id, List<(DateTime, DateTime)> spans,
      {String entry = 'e', int page = 5}) {
    final work = spans.fold<Duration>(
        Duration.zero, (sum, s) => sum + s.$2.difference(s.$1));
    return WorkSession(
        id: id,
        entryId: entry,
        projectId: 'p',
        startTime: spans.last.$2.subtract(work),
        endTime: spans.last.$2,
        amount: page,
        startLine: 1,
        endLine: 10,
        linesPerPageAtEntry: 42,
        description: 'עמוד $page (1–10)',
        isManual: false,
        extraFields: {
          WritingTimeline.key: [
            for (final s in spans)
              WritingSpan(s.$1, s.$2, s.$2.difference(s.$1).inMilliseconds)
                  .toJson()
          ]
        });
  }

  WorkSession manual({bool known = true, String entry = 'm'}) => WorkSession(
      id: entry,
      entryId: entry,
      projectId: 'p',
      startTime: at(9, 10),
      endTime: at(11, 45),
      workingDateAtEntry: day,
      amount: 7,
      startLine: 1,
      endLine: 20,
      linesPerPageAtEntry: 42,
      description: 'עמוד 7 (1–20)',
      isManual: true,
      timeOfDayKnown: known);

  group('the hours of an entry', () {
    test('lines that follow one another are one stretch, a break is not', () {
      final hours = JournalHours.of([
        timed('a', [(at(9, 10), at(9, 30))]),
        timed('b', [(at(9, 30, 2), at(10)), (at(10, 20), at(11, 45))]),
      ]);
      expect(hours.label(he), '09:10–10:00, 10:20–11:45');
      expect(hours.day(he), 'כניסה 09:10 · יציאה 11:45 · הפסקות 0:20');
    });

    test('a length alone says nothing about when', () {
      expect(JournalHours.of([manual()]).label(he), '09:10–11:45');
      final length = JournalHours.of([manual(known: false)]);
      expect(length.isKnown, isFalse);
      expect(length.label(he), '');
      expect(length.day(he), '');
    });

    test('where some hours are missing the breaks are not guessed', () {
      final hours = JournalHours.of([
        timed('a', [(at(14), at(15))]),
        timed('c', [(at(17), at(18))]),
        manual(known: false),
      ]);
      expect(hours.breaks, isNull);
      expect(hours.day(he), 'כניסה 14:00 · יציאה 18:00');
      expect(hours.label(he), endsWith('(חלקי)'));
    });

    test('seconds between breaks and rounded-off milliseconds are not hours',
        () {
      final measured = timed('a', [
        (at(8, 40), at(8, 40, 5)),
        (at(9), at(10)),
        (at(10, 30), at(10, 30, 8)),
      ]);
      final hours = JournalHours.of([
        measured.copyWith(extraFields: {
          WritingTimeline.key: [
            ...measured.extraFields[WritingTimeline.key] as List,
            const WritingSpan(null, null, 2).toJson(),
          ]
        })
      ]);
      expect(hours.label(he), '09:00–10:00');
      expect(hours.day(he), 'כניסה 09:00 · יציאה 10:00');
    });

    test('work past midnight ends the day it belongs to', () {
      final hours = JournalHours.of([
        timed('a', [(at(23, 24), DateTime(2026, 10, 16, 0, 34))])
      ]);
      expect(hours.label(he), '23:24–00:34');
    });
  });

  test('hours stated for a day fall inside it, wherever it begins', () {
    ({DateTime start, DateTime end}) range(DayStart start, int from, int to) =>
        WritingJournalLogic.clockRange(day, start,
            fromHour: from, fromMinute: 0, toHour: to, toMinute: 0);
    const late = DayStart(boundary: DayBoundary.fixedHour, hour: 2);
    const evening = DayStart(boundary: DayBoundary.nightfall);
    expect(range(DayStart.midnight, 1, 3).start, at(1));
    expect(range(late, 1, 3).start, DateTime(2026, 10, 16, 1));
    expect(range(evening, 20, 22).start, DateTime(2026, 10, 14, 20));
    expect(range(evening, 9, 11).start, at(9));
    expect(range(DayStart.midnight, 23, 1).end, DateTime(2026, 10, 16, 1));
  });

  test('the choice is kept, and is on where nothing was chosen', () {
    expect(WritingJournalSettings.fromJson({}).showHours, isTrue);
    final off = const WritingJournalSettings(showHours: false).toJson();
    expect(WritingJournalSettings.fromJson(off).showHours, isFalse);
  });

  group('on paper', () {
    exported({bool blank = false, bool hours = true}) =>
        WritingJournalLogic.exportWeek(
            anyDayInWeek: day,
            projects: [project],
            history: [
              manual(),
              timed('a', [(at(14), at(15))])
            ],
            dayStart: DayStart.midnight,
            settings: WritingJournalSettings(showHours: hours),
            english: false,
            blank: blank);

    test('the filled week has hours and a line for each day', () async {
      final table = exported();
      for (final row in table.rows) {
        expect(row.cells, hasLength(table.headings.length));
      }
      final at = table.headings.indexOf('שעות');
      expect(table.rows.map((r) => r.cells[at]),
          containsAll(['09:10 עד 11:45', '14:00 עד 15:00']));
      final sum = table.rows.singleWhere((r) => r.strong);
      expect(sum.cells[at], 'כניסה 09:10 · יציאה 15:00 · הפסקות 2:15');
      expect(sum.cells, contains('03:35'));
      expect(table.widths, hasLength(table.headings.length));
      expect((await PlanExport.toPdf(table)).length, greaterThan(100));
    });

    test('the blank form has a place for each of the two hours', () {
      final table = exported(blank: true);
      expect(table.headings, containsAllInOrder(['משעה', 'עד שעה']));
      for (final row in table.rows) {
        expect(row.cells, hasLength(table.headings.length));
      }
      expect(exported(hours: false).headings, isNot(contains('שעות')));
    });
  });

  group('in the row', () {
    Future<List<WorkSession>> edit(WidgetTester tester, WorkSession original,
        Future<void> Function() change) async {
      late List<WorkSession> saved;
      await tester.pumpWidget(MaterialApp(
          theme: AppThemeBuilder.build(AppTheme.kod),
          home: Scaffold(
              body: Directionality(
                  textDirection: TextDirection.rtl,
                  child: SingleChildScrollView(
                      child: JournalInlineEditor(
                          day: day,
                          entry: JournalEntry([original]),
                          projects: [project],
                          history: [original],
                          onClose: () {},
                          onFullForm: (_, __) async {},
                          onAdd: (_) async {},
                          onEdit: (next) async => saved = next))))));
      await change();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('שמור שורה'));
      await tester.tap(find.text('שמור שורה'));
      await tester.pumpAndSettle();
      return saved;
    }

    Future<void> hour(
        WidgetTester tester, String key, String h, String m) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.descendant(
          of: find.byType(Dialog), matching: find.byType(TextField));
      await tester.enterText(fields.first, h);
      await tester.enterText(fields.last, m);
      await tester.tap(find.text('אישור'));
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label);

    testWidgets('a length becomes two hours', (tester) async {
      final saved = await edit(tester, manual(known: false), () async {
        await tester.tap(find.text('משעה עד שעה'));
        await tester.pumpAndSettle();
        await hour(tester, 'journal-from-hour', '8', '30');
        await hour(tester, 'journal-to-hour', '10', '15');
      });
      expect(JournalHours.of(saved).label(he), '08:30–10:15');
      expect(saved.single.duration, const Duration(minutes: 105));
      expect(saved.single.id, 'm');
    });

    testWidgets('correcting the lines leaves measured hours and breaks',
        (tester) async {
      final original = timed('a', [(at(9), at(10)), (at(11), at(11, 30, 7))]);
      final saved = await edit(
          tester, original, () => tester.enterText(field('עד שורה'), '12'));
      expect(saved.single.endLine, 12);
      expect(saved.single.duration, original.duration);
      expect(JournalHours.of(saved).label(he), '09:00–10:00, 11:00–11:30');
    });

    testWidgets('a new entry is given hours', (tester) async {
      EntrySave? saved;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: JournalInlineEditor(
                      day: day,
                      projects: [project],
                      history: const [],
                      onClose: () {},
                      onFullForm: (_, __) async {},
                      onAdd: (s) async => saved = s,
                      onEdit: (_) async {})))));
      await tester.enterText(field('מעמוד'), '1');
      await tester.enterText(field('עד עמוד'), '2');
      await tester.tap(find.text('כולל זמן כתיבה'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('משעה עד שעה'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('שמור שורה'));
      await tester.tap(find.text('שמור שורה'));
      await tester.pumpAndSettle();
      expect(saved!.sessions, hasLength(2));
      expect(JournalHours.of(saved!.sessions).label(he), '09:00–10:00');
    });
  });

  for (final theme in AppTheme.values) {
    for (final size in const [Size(1180, 1600), Size(375, 1600)]) {
      testWidgets('the journal shows the hours, ${theme.name} $size',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final today = DateTime.now();
        DateTime on(int h) => DateTime(today.year, today.month, today.day, h);
        Future<void> show(bool hours) async {
          StorageService.demoStore = MemoryStore({
            'writing_journal':
                jsonEncode(WritingJournalSettings(showHours: hours).toJson())
          });
          await tester.pumpWidget(MaterialApp(
              key: UniqueKey(),
              theme: AppThemeBuilder.build(theme),
              home: Directionality(
                  textDirection: TextDirection.rtl,
                  child: WritingJournalScreen(projects: [
                    project
                  ], history: [
                    timed('a', [(on(1), on(2)), (on(3), on(4))])
                  ], onProjectCreated: (_) async {}, onSave: (_) async {}))));
          await tester.pumpAndSettle();
        }

        await show(true);
        expect(find.textContaining('01:00–02:00'), findsOneWidget);
        expect(find.textContaining('כניסה 01:00'), findsOneWidget);
        expect(find.textContaining('הפסקות 1:00'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await show(false);
        expect(find.textContaining('01:00–02:00'), findsNothing);
        expect(find.textContaining('כניסה'), findsNothing);
      });
    }
  }
}
