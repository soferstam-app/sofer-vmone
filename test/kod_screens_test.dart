// The parts of the Kod HaSofer look that the screens behind the home screen
// rest on: the night, the fields, and what moved into a menu for want of room.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sofer_vmone/models.dart';
import 'package:sofer_vmone/project/commission_timeline.dart';
import 'package:sofer_vmone/project_summary_screen.dart';
import 'package:sofer_vmone/projects_screen.dart';
import 'package:sofer_vmone/theme/app_theme.dart';
import 'package:sofer_vmone/theme/kod_look.dart';
import 'package:sofer_vmone/theme/theme_controller.dart';
import 'package:sofer_vmone/widgets/kod_surface.dart';
import 'package:sofer_vmone/widgets/sofer_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Project project(String id, String name) => Project(
        id: id,
        name: name,
        type: ProjectType.sefer,
        price: 500,
        expenses: 0,
        targetDaily: 1,
        targetMonthly: 20,
        linesPerPage: 42,
        totalPages: 245,
      );
  final projects = [project('a', 'ספר ראשון'), project('b', 'ספר שני')];

  Future<void> show(WidgetTester tester, Widget home,
      {AppTheme theme = AppTheme.kod,
      Size size = const Size(375, 720),
      Brightness system = Brightness.light}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppThemeBuilder.build(theme, system: system),
      builder: (_, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: home,
    ));
    await tester.pumpAndSettle();
  }

  group('after dark', () {
    test('the look keeps its layout and turns dark by the clock only',
        () async {
      final controller = ThemeController();
      addTearDown(controller.dispose);
      await controller.setChoice(AppTheme.kod);
      controller.clock = () => DateTime(2026, 12, 22, 23, 30);
      controller.setSystemBrightness(Brightness.dark);
      expect(controller.themeData.brightness, Brightness.light);

      await controller.setAutoNight(true);
      expect(controller.effective, AppTheme.kod);
      expect(controller.themeData.brightness, Brightness.dark);
      expect(controller.themeData.extension<SoferTokens>()!.blocks, isTrue);

      controller.clock = () => DateTime(2026, 12, 22, 12);
      expect(controller.themeData.brightness, Brightness.light);
    });

    test('ink stands out from the card and from paper, day and night', () {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
        return x > y ? x / y : y / x;
      }

      for (final brightness in Brightness.values) {
        final look = KodLook.forBrightness(brightness);
        final t = AppThemeBuilder.build(AppTheme.kod, system: brightness)
            .extension<SoferTokens>()!;
        for (final ink in [look.ink, look.inkMuted, t.danger, t.accent]) {
          for (final ground in [look.card, look.paper, look.paperWell]) {
            expect(contrast(ink, ground), greaterThan(3),
                reason: '$brightness $ink on $ground');
          }
        }
        expect(contrast(look.inkMuted, look.card), greaterThan(4.5));
        expect(contrast(look.inkMuted, look.paper), greaterThan(4.5));
      }
    });
  });

  testWidgets('the name of a field stands inside it', (tester) async {
    await show(
        tester,
        const Scaffold(
            body: Center(
                child: TextField(
                    decoration: InputDecoration(
                        labelText: 'שם',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        border: OutlineInputBorder())))));
    final field = tester.getRect(find.byType(InputDecorator));
    final label = tester.getRect(find.text('שם'));
    expect(label.top, greaterThan(field.top + 3));
  });

  testWidgets('a list with dividers becomes sheets on the card only',
      (tester) async {
    Widget page() => Scaffold(
          body: Builder(
              builder: (context) => ListView(
                      children: soferGroups(context, const [
                    Text('א'),
                    Text('ב'),
                    Divider(),
                    Divider(),
                    Text('ג'),
                  ]))),
        );
    await show(tester, page());
    expect(find.byType(KodPaper), findsNWidgets(2));
    expect(find.byType(Divider), findsNothing);
    await show(tester, page(), theme: AppTheme.klaf);
    expect(find.byType(KodPaper), findsNothing);
    expect(find.byType(Divider), findsNWidgets(2));
  });

  testWidgets('a phone keeps the name of the projects screen whole',
      (tester) async {
    Widget page() => ProjectsScreen(
        projects: projects,
        onProjectAdded: (_) {},
        onProjectUpdated: (_) {},
        onProjectDeleted: (_) {},
        onResetAllData: () {});
    await show(tester, page());
    expect(find.byIcon(Icons.auto_delete), findsNothing);
    await tester.tap(find.byTooltip('פעולות נוספות'));
    await tester.pumpAndSettle();
    expect(find.text('סל מחזור'), findsOneWidget);
    expect(find.text('אודות'), findsOneWidget);
    await tester.tap(find.text('סל מחזור'));
    await tester.pumpAndSettle();
    expect(find.text('סל המחזור ריק'), findsOneWidget);

    Navigator.of(tester.element(find.text('סל המחזור ריק'))).pop();
    await tester.pumpAndSettle();
    await show(tester, page(), size: const Size(1180, 800));
    expect(find.byIcon(Icons.auto_delete), findsOneWidget);
  });

  testWidgets('closing a project waits in the menu, reopening does not',
      (tester) async {
    bool? closed;
    await show(
        tester,
        ProjectSummaryScreen(
          projects: projects,
          history: const [],
          onHistoryUpdated: (_) {},
          onSetProjectClosed: (project, value) async {
            closed = value;
            return project.copyWith(isClosed: value);
          },
        ));
    // The selector names the project in full; the bar names the screen.
    expect(find.text('מרכז הפרויקט'), findsOneWidget);
    expect(find.text('סגור פרויקט'), findsNothing);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('סגור פרויקט'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(find.text('פתח מחדש לכתיבה'), findsOneWidget);
  });

  testWidgets('the run of a project starts where the language starts',
      (tester) async {
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(MaterialApp(
        theme: AppThemeBuilder.build(AppTheme.klaf),
        home: Directionality(
          textDirection: direction,
          child: const CommissionTimeline(elapsed: .1, marks: [
            TimelineMark(caption: 'A', value: '1', at: 0),
            TimelineMark(caption: 'B', at: .1, current: true),
            TimelineMark(caption: 'C', value: '3', at: 1),
          ]),
        ),
      ));
      final x = [
        for (final c in ['A', 'B', 'C']) tester.getCenter(find.text(c)).dx
      ];
      final ordered = direction == TextDirection.ltr ? x : x.reversed.toList();
      expect(ordered[0], lessThan(ordered[1]), reason: '$direction $x');
      expect(ordered[1], lessThan(ordered[2]), reason: '$direction $x');
    }
  });
}
