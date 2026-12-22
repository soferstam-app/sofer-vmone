import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sofer_vmone/home/blocks_home_body.dart';
import 'package:sofer_vmone/home/ruled_home_body.dart';
import 'package:sofer_vmone/models.dart';
import 'package:sofer_vmone/theme/app_theme.dart';
import 'package:sofer_vmone/widgets/kod_surface.dart';
import 'package:sofer_vmone/widgets/sofer_widgets.dart';

void main() {
  Project project(String id, String name, [ProjectType type = ProjectType.sefer]) =>
      Project(
        id: id,
        name: name,
        type: type,
        price: 100,
        expenses: 0,
        targetDaily: 1,
        targetMonthly: 20,
        linesPerPage: 42,
      );
  // The real lettering: the stand-in is far wider, and says nothing about
  // what fits.
  setUpAll(() => (FontLoader('Heebo')
        ..addFont(rootBundle.load('assets/fonts/Heebo-var.ttf')))
      .load());

  final sefer = project('a', 'ספר תורה');
  final mezuza = project('b', 'מזוזות', ProjectType.mezuza);

  HomeSnapshot snapshot({
    Project? selected,
    bool none = false,
    bool active = false,
    bool paused = false,
    bool reading = false,
    bool saving = false,
  }) =>
      HomeSnapshot(
        project: none ? null : selected ?? sefer,
        projects: [sefer, mezuza],
        hebrewDate: 'י״ב טבת',
        isRunning: active && !paused,
        isPaused: paused,
        isReadingCorrection: reading,
        showReadingCorrection: reading,
        isSavingLine: saving,
        elapsed: '01:12:00',
        sinceLastLap: '00:04:36',
        breakElapsed: paused ? '00:05:00' : '',
        breakRemaining: paused ? '-00:01:00' : '',
        breakOverrun: paused,
        currentLine: 12,
        pageLabel: 'עמוד מ״ז',
        positionUnit: 'שורה',
        unitLines: 42,
        todayOutput: '11 שורות',
        hourlyRate: '₪120',
        doneOfTotal: '46 מתוך 245 עמודים',
        progress: .19,
        completion: 'יום שני, ט״ו שבט',
        completionDetail: 'בעוד 40 ימים',
        writingTargetStatus: active ? 'יעד הכתיבה' : null,
      );

  late List<String> done;
  late HomeActions actions;
  setUp(() {
    done = [];
    actions = HomeActions(
      onStart: () => done.add('start'),
      onStop: () => done.add('stop'),
      onBreak: () => done.add('break'),
      onManualEntry: () => done.add('manual'),
      onNextLine: () => done.add('line'),
      onLap: () => done.add('lap'),
      onEditPosition: () => done.add('position'),
      onSkipMezuza: () => done.add('skip'),
      onProjectChanged: (p) => done.add('project ${p?.id}'),
      onResume: () => done.add('resume'),
      onReadingCorrection: () => done.add('reading'),
    );
  });

  Future<void> show(WidgetTester tester, HomeSnapshot s,
      {bool smart = true,
      Size size = const Size(1100, 750),
      double text = 1,
      bool onlyClosed = false,
      KodNoteText? note}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeBuilder.build(AppTheme.kod),
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(text)),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: BlocksHomeBody(
              snapshot: s,
              actions: actions,
              isSmart: smart,
              onManageProjects: () => done.add('projects'),
              onlyClosed: onlyClosed,
              note: note,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(1100, 750), Size(375, 720)]) {
    testWidgets('every state offers its actions at ${size.width}',
        (tester) async {
      await show(tester, snapshot(), size: size);
      await press(tester, 'תחילת כתיבה');
      await press(tester, 'הזנה ידנית');
      await press(tester, 'שינוי מיקום');
      expect(done, ['start', 'manual', 'position']);

      done.clear();
      await show(tester, snapshot(active: true), size: size);
      await press(tester, 'סיימתי שורה');
      await press(tester, 'הפסקה');
      await press(tester, 'סיים');
      expect(done, ['line', 'break', 'stop']);

      done.clear();
      await show(tester, snapshot(active: true), size: size, smart: false);
      await press(tester, 'איפוס זמן שורה');
      expect(done, ['lap']);

      done.clear();
      await show(tester, snapshot(active: true, paused: true), size: size);
      await press(tester, 'המשך');
      await press(tester, 'סיים');
      expect(done, ['resume', 'stop']);

      done.clear();
      await show(tester, snapshot(active: true, reading: true), size: size);
      await press(tester, 'חזרה לכתיבה');
      await press(tester, 'הפסקה');
      expect(done, ['reading', 'break']);

      done.clear();
      await show(tester, snapshot(active: true, selected: mezuza), size: size);
      await press(tester, 'עבור למזוזה הבאה');
      expect(done, ['skip']);
    });
  }

  testWidgets('the next step never moves', (tester) async {
    Future<Rect> place(HomeSnapshot s, String label) async {
      await show(tester, s);
      return tester.getRect(find
          .ancestor(of: find.text(label), matching: find.byType(InkWell))
          .first);
    }

    final start = await place(snapshot(), 'תחילת כתיבה');
    final line = await place(snapshot(active: true), 'סיימתי שורה');
    final resume = await place(snapshot(active: true, paused: true), 'המשך');
    for (final rect in [line, resume]) {
      expect(rect.topRight, start.topRight);
      expect(rect.bottom, start.bottom);
    }
  });

  testWidgets('a button goes down under the finger and comes back',
      (tester) async {
    await show(tester, snapshot(active: true));
    final label = find.text('סיימתי שורה');
    final up = tester.getCenter(label);
    final finger = await tester.startGesture(up);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getCenter(label).dy, greaterThan(up.dy + 5));
    expect(done, isEmpty);
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(label), up);
    expect(done, ['line']);
  });

  testWidgets('the ring follows the page', (tester) async {
    await show(tester, snapshot(active: true));
    final ring = tester.widget<KodRing>(find.byType(KodRing));
    expect(ring.value, closeTo(11 / 42, .0001));
    expect(find.text('מתוך 42'), findsOneWidget);
  });

  testWidgets('a line being saved cannot be filed twice, but can be stopped',
      (tester) async {
    await show(tester, snapshot(active: true, saving: true));
    await press(tester, 'סיימתי שורה');
    await press(tester, 'הפסקה');
    await press(tester, 'סיים');
    expect(done, ['stop']);
  });

  testWidgets('with no project the button is how one is chosen',
      (tester) async {
    await show(tester, snapshot(none: true));
    expect(find.text('תחילת כתיבה'), findsNothing);
    await press(tester, 'בחירת פרויקט');
    await press(tester, 'מזוזות');
    expect(done, ['project b']);
  });

  testWidgets('nothing to write leads to the projects', (tester) async {
    const empty = HomeSnapshot(
      project: null,
      projects: [],
      hebrewDate: 'י״ב טבת',
      isRunning: false,
      isPaused: false,
      elapsed: '00:00:00',
      currentLine: 1,
      pageLabel: '',
      positionUnit: 'שורה',
      todayOutput: '—',
    );
    await show(tester, empty);
    await press(tester, 'פתיחת פרויקט ראשון');
    await show(tester, empty, onlyClosed: true);
    await press(tester, 'ניהול פרויקטים');
    expect(done, ['projects', 'projects']);
  });

  testWidgets('no figure is left out', (tester) async {
    for (final active in [false, true]) {
      await show(tester, snapshot(active: active));
      for (final figure in [
        '11 שורות',
        '₪120',
        '46 מתוך 245 עמודים',
        'יום שני, ט״ו שבט',
        'י״ב טבת'
      ]) {
        expect(find.textContaining(figure, findRichText: true), findsWidgets,
            reason: '$figure, active: $active');
      }
    }
  });

  testWidgets('large text and small windows do not overflow', (tester) async {
    for (final size in const [Size(320, 520), Size(700, 420), Size(1100, 750)]) {
      for (final s in [
        snapshot(),
        snapshot(none: true),
        snapshot(active: true, selected: mezuza),
        snapshot(active: true, paused: true),
      ]) {
        await show(tester, s, size: size, text: 2);
        expect(tester.takeException(), isNull, reason: '$size');
      }
    }
  });

  testWidgets('a message has its own place and covers nothing',
      (tester) async {
    for (final size in const [Size(1100, 750), Size(375, 720)]) {
      for (final words in ['סיימתי שורה!', 'השמירה נכשלה, יש לנסות שוב. ' * 4]) {
        await show(tester, snapshot(active: true),
            size: size, note: (text: words, tone: KodNoteTone.error));
        final note = tester.getRect(find.byType(KodNote));
        for (final button in ['סיימתי שורה', 'הפסקה', 'סיים']) {
          final face = tester.getRect(find
              .ancestor(of: find.text(button), matching: find.byType(KodButton))
              .first);
          expect(note.overlaps(face), isFalse, reason: '$button at $size');
        }
        final view = tester.getRect(find.byType(SingleChildScrollView).first);
        expect(note.overlaps(view), isFalse, reason: 'the reading at $size');
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('a phone shows every figure without scrolling', (tester) async {
    for (final size in const [Size(360, 583), Size(375, 663), Size(412, 830)]) {
      await show(tester, snapshot(active: true), size: size);
      final place = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(place.maxScrollExtent, 0, reason: '$size');
    }
  });

  testWidgets('the look can be changed while a dialog is open',
      (tester) async {
    Widget app(AppTheme theme) => MaterialApp(
          theme: AppThemeBuilder.build(theme),
          home: Scaffold(
            body: AlertDialog(actions: [
              TextButton(onPressed: () {}, child: const Text('א')),
              FilledButton(onPressed: () {}, child: const Text('ב')),
              OutlinedButton(onPressed: () {}, child: const Text('ג')),
              ElevatedButton(onPressed: () {}, child: const Text('ד')),
            ]),
          ),
        );
    for (final theme in [...AppTheme.values, ...AppTheme.values.reversed]) {
      await tester.pumpWidget(app(theme));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: theme.name);
    }
  });

  testWidgets('the ruled progress bar is drawn', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeBuilder.build(AppTheme.klaf),
      home: const Center(child: SoferProgress(.5)),
    ));
    final bars = find.descendant(
        of: find.byType(SoferProgress), matching: find.byType(ColoredBox));
    expect(tester.getSize(bars.first).height, 3);
  });
}
