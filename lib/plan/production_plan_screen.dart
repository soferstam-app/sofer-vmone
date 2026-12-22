import 'dart:async';

import 'package:flutter/material.dart';

import '../hebrew_utils.dart';
import '../logic/hebrew_month.dart';
import '../logic/calendar_days.dart';
import '../logic/diagnostic_report.dart';
import '../logic/hebrew_clock.dart';
import '../logic/hebrew_work_calendar.dart';
import '../logic/production_plan.dart';
import '../models.dart';
import '../storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/sofer_widgets.dart';
import 'package:printing/printing.dart';
import '../logic/plan_table.dart';
import '../logic/save_user_file.dart';
import '../widgets/feedback.dart';
import 'plan_export.dart';
import '../l10n/app_localizations.dart';
import '../l10n/prior_writing_labels.dart';

/// The month as a calendar, saying which page each day asks for.
///
/// Asked for by a sofer: *someone who sets himself a page a day and is holding
/// at page ten should see, on a calendar, which page he is meant to be writing
/// on each day of the month.* And: *on Fridays and Motzei Shabbat I make up
/// what I missed, so it should say what I have to catch up to by the weekend.*
///
/// Every square carries a **position**, not an amount. "Two pages today" has to
/// be added up in the writer's head, on exactly the day he is already behind;
/// "be at page fourteen" is the answer to both questions at once, and the
/// catching up is the gap between it and where he is.
class ProductionPlanScreen extends StatefulWidget {
  final List<Project> projects;
  final List<WorkSession> history;
  final Project? initialProject;

  /// Told when a day is overruled, so the change reaches the rest of the app
  /// rather than living only on this screen.
  final FutureOr<void> Function(Project updated)? onProjectUpdated;

  const ProductionPlanScreen({
    super.key,
    required this.projects,
    required this.history,
    this.initialProject,
    this.onProjectUpdated,
  });

  @override
  State<ProductionPlanScreen> createState() => _ProductionPlanScreenState();
}

class _ProductionPlanScreenState extends State<ProductionPlanScreen> {
  final StorageService _storage = StorageService();

  Project? _project;
  final Map<String, Project> _editedProjects = {};
  bool _editingDay = false;
  DateTime _anchor = DateTime.now();

  /// A week or a month. The same engine answers both — they are one question
  /// over a different number of days — and a writer planning a weekend wants
  /// the short view without the other three weeks around it.
  bool _weekly = false;
  WorkCalendarRules _rules = WorkCalendarRules.standard;
  DayStart _dayStart = DayStart.midnight;

  /// Which calendar leads on the exported sheet. Both are always printed; this
  /// only says which one the writer reads first.
  bool _useGregorianDates = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _project = widget.initialProject ??
        (widget.projects.isEmpty ? null : widget.projects.first);
    _load();
  }

  Future<void> _load() async {
    final rules = await _storage.getWorkCalendarRules();
    final dayStart = await _storage.getDayStart();
    final gregorian = await _storage.getUseGregorianDates();
    if (!mounted) return;
    setState(() {
      _rules = rules;
      _dayStart = dayStart;
      _useGregorianDates = gregorian;
      _loaded = true;
    });
  }

  /// A week or a Hebrew month back or forward.
  ///
  /// A month is walked through the Hebrew calendar rather than by adding thirty
  /// days, which drifts; a week is exactly seven calendar days — which is not
  /// the same as 168 hours on the two weekends the clocks change.
  void _shift(int by) {
    if (_weekly) {
      setState(() => _anchor = CalendarDays.addDays(_anchor, 7 * by));
      return;
    }
    setState(() => _anchor = shiftHebrewMonth(_anchor, by));
  }

  /// What the stretch is called at the top of the screen.
  String _periodLabel(ProductionPlan plan) {
    if (!_weekly) {
      return formatDisplayDateMonth(_anchor, false,
          english: context.l10n.isEnglish);
    }
    return context.l10n.pick(
        he: 'שבוע: ${formatDisplayDate(plan.from, false)} – ${formatDisplayDate(plan.to, false)}',
        en: 'Week: ${formatDisplayDate(plan.from, false, english: true)} – ${formatDisplayDate(plan.to, false, english: true)}');
  }

  /// The plan the screen is showing. The grid and the export buttons go
  /// through here, so a sheet can never be printed from a different month than
  /// the one on screen.
  ProductionPlan _currentPlan(Project project) => _weekly
      ? ProductionPlan.forWeek(
          project: project,
          history: widget.history,
          anyDayInWeek: _anchor,
          rules: _rules,
          dayStart: _dayStart,
          overrides: project.planOverrides,
        )
      : ProductionPlan.forMonth(
          project: project,
          history: widget.history,
          anyDayInMonth: _anchor,
          rules: _rules,
          dayStart: _dayStart,
          overrides: project.planOverrides,
        );

  /// The plan as it stands, ready to be drawn or written out.
  PlanTable _table(Project project, ProductionPlan plan) => PlanTable.of(
        project: project,
        plan: plan,
        periodLabel: _periodLabel(plan),
        useGregorianDates: _useGregorianDates,
        english: context.l10n.isEnglish,
      );

  /// Preview, print, or save as PDF — all three are one dialog on every
  /// platform, which is the reason `printing` is here rather than `pdf` alone.
  Future<void> _print(Project project, ProductionPlan plan) async {
    final table = _table(project, plan);
    try {
      final out = table.toExportTable(english: context.l10n.isEnglish);
      await Printing.layoutPdf(
        name: PlanExport.fileName(out, 'pdf'),
        onLayout: (_) => PlanExport.toPdf(out),
      );
    } catch (e) {
      if (mounted) {
        showAppError(
            context,
            context.l10n
                .pick(he: 'ההדפסה נכשלה: $e', en: 'Printing failed: $e'));
      }
    }
  }

  /// A real workbook, not a CSV renamed: it opens with its columns the right
  /// way round and its Hebrew intact, with no import dialog to get wrong.
  Future<void> _exportXlsx(Project project, ProductionPlan plan) async {
    final table = _table(project, plan);
    try {
      final out = table.toExportTable(english: context.l10n.isEnglish);
      final bytes = await PlanExport.toXlsx(out);
      if (!mounted) return;
      final path = await saveUserFile(
        dialogTitle:
            context.l10n.pick(he: 'שמירת טבלת הספקים', en: 'Save output plan'),
        fileName: PlanExport.fileName(out, 'xlsx'),
        bytes: bytes,
      );
      if (!mounted || path == null) return;

      if (mounted) {
        showAppSuccess(
            context, context.l10n.pick(he: 'נשמר: $path', en: 'Saved: $path'));
      }
    } catch (e) {
      if (mounted) {
        showAppError(context,
            context.l10n.pick(he: 'הייצוא נכשל: $e', en: 'Export failed: $e'));
      }
    }
  }

  /// Lets the writer overrule the calendar for one day.
  ///
  /// The rules know about Shabbat and Chanukah. They do not know that he has a
  /// wedding on Tuesday, or that he has decided to sit down on a fast day
  /// after all — and a plan he cannot correct is a plan he will stop believing.
  ///
  /// Everything after the day moves, because the plan is a cumulative line and
  /// not a fixed one. That is the whole reason it was built that way.
  Future<void> _editDay(Project project, PlannedDay day) async {
    if (_editingDay) return;
    _editingDay = true;
    try {
      await Diagnostics.record(DiagnosticEvent.planDayTapped);
      if (!mounted) return;
      await _chooseAndSaveDay(project, day);
    } catch (error, stack) {
      unawaited(Diagnostics.record(DiagnosticEvent.planDayFailed,
          error: error, stack: stack));
      if (mounted) showAppError(context, context.l10n.writingChangeSaveFailed);
    } finally {
      _editingDay = false;
    }
  }

  Future<void> _chooseAndSaveDay(Project project, PlannedDay day) async {
    final personal = _rules.exceptionOn(day.date);
    var dialogReported = false;
    final chosen = await showDialog<double>(
      context: context,
      builder: (ctx) {
        if (!dialogReported) {
          dialogReported = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (ctx.mounted) {
              unawaited(Diagnostics.record(DiagnosticEvent.planDayDialogShown));
            }
          });
        }
        return AlertDialog(
          scrollable: true,
          title: Text(context.l10n.pick(
              he: 'יום ${formatHebrewNumber(day.hebrewDay)}',
              en: 'Day ${day.hebrewDay}')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.pick(
                    he: 'כמה אתה כותב ביום הזה? כל מה שאחריו יזוז בהתאם.',
                    en: 'How much will you write on this day? Every later target will move accordingly.'),
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 12),
              if (personal != null)
                Text(context.l10n.pick(
                  he: 'בהגדרות ימי עבודה התאריך מוגדר כ${personal.weight == DayWeight.none ? "יום חופש" : "חצי יום"}${personal.note.isEmpty ? "" : " — ${personal.note}"}. ניתן לשנות זאת שם.',
                  en: 'Workday settings limit this date to ${personal.weight == DayWeight.none ? "a day off" : "a half day"}${personal.note.isEmpty ? "" : " — ${personal.note}"}. Change that limit in settings.',
                )),
              for (final option in [
                (1.0, context.l10n.pick(he: 'יום מלא', en: 'Full day')),
                (0.5, context.l10n.pick(he: 'חצי יום', en: 'Half day')),
                (0.0, context.l10n.pick(he: 'לא כותב', en: 'Not writing')),
              ])
                ListTile(
                  enabled:
                      personal == null || option.$1 <= personal.weight.value,
                  contentPadding: EdgeInsets.zero,
                  title: Text(option.$2),
                  trailing: day.weight == option.$1
                      ? Icon(Icons.check, color: SoferTokens.of(ctx).accent)
                      : null,
                  onTap: personal != null && option.$1 > personal.weight.value
                      ? null
                      : () => Navigator.pop(ctx, option.$1),
                ),
              if (day.isOverridden)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton.icon(
                    icon: const Icon(Icons.undo, size: 18),
                    label: Text(context.l10n
                        .pick(he: 'חזור ללוח', en: 'Use calendar setting')),
                    onPressed: () => Navigator.pop(ctx, -1.0),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(context.l10n.cancel)),
          ],
        );
      },
    );
    if (chosen == null || !mounted) return;

    final key = Project.planDay(day.date);
    final latest = _editedProjects[project.id] ?? project;
    final next = Map<DateTime, double>.from(latest.planOverrides);
    // -1 is "forget my decision", which is not the same as "do not write":
    // one hands the day back to the calendar, the other overrules it with zero.
    chosen < 0 ? next.remove(key) : next[key] = chosen;

    final updated = latest.copyWith(planOverrides: next);
    await Diagnostics.record(DiagnosticEvent.planDaySaveStarted);
    await _storage.saveProjects([updated]);
    unawaited(Diagnostics.record(DiagnosticEvent.planDaySaved));
    if (!mounted) return;
    setState(() {
      _editedProjects[updated.id] = updated;
      if (_project?.id == updated.id) _project = updated;
    });
    await widget.onProjectUpdated?.call(updated);
  }

  /// A position as a sofer says it — "עמוד יד", "מזוזה 3".
  String _position(Project project, double units) {
    // Rounded up: reaching a target means finishing the unit it lands in, and
    // "be at page 13.4" is not an instruction anyone can follow.
    final n = units <= 0 ? 0 : units.ceil();
    if (n <= 0) return '—';
    return switch (project.type) {
      ProjectType.sefer =>
        '${context.l10n.pick(he: 'עמוד', en: 'Page')} ${formatHebrewNumber(n)}',
      ProjectType.megillah =>
        '${context.l10n.pick(he: 'עמוד', en: 'Page')} ${formatHebrewNumber(n)}',
      ProjectType.mezuza =>
        '${context.l10n.pick(he: 'מזוזה', en: 'Mezuzah')} $n',
      ProjectType.tefillin => '${context.l10n.pick(he: 'זוג', en: 'Set')} $n',
    };
  }

  Widget _summary(BuildContext context, ProductionPlan plan, Project project) {
    final t = SoferTokens.of(context);
    final behind = plan.behindBy;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            behind == null
                ? context.l10n.pick(
                    he:
                        'אתה בקצב. עד סוף החודש: ${_position(project, plan.closingTarget)}.',
                    en:
                        'You are on pace. End-of-period target: ${_position(project, plan.closingTarget)}.')
                : context.l10n.pick(
                    he: 'אתה מפגר ב-${behind.ceil()} ${project.type.isPaged ? "עמודים" : "יחידות"}. עד הסוף: ${_position(project, plan.closingTarget)}.',
                    en: 'You are ${behind.ceil()} ${project.type.isPaged ? "pages" : "units"} behind. End-of-period target: ${_position(project, plan.closingTarget)}.'),
            style: TextStyle(
              fontFamily: t.labelFamily,
              fontSize: 15,
              height: 1.7,
              color: behind == null ? t.inkMuted : t.danger,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.pick(
                he: 'כל יום מראה לאן צריך להגיע עד סופו. הפיגור מתחלק על הימים שנותרו, לכן יום שכבר עבר שומר על היעד שנמדד מולו.',
                en: 'Each day shows the position to reach by its end. Any shortfall is spread across the remaining days, while past days keep the target against which they were measured.'),
            style: TextStyle(
                fontFamily: t.labelFamily,
                fontSize: 11,
                height: 1.7,
                color: t.inkFaint),
          ),
        ],
      ),
    );
  }

  /// A square on a phone has no room to name the unit in every day; the line
  /// above the calendar names it.
  String _inSquare(BuildContext context, String position) =>
      SoferTokens.of(context).blocks && MediaQuery.sizeOf(context).width < 520
          ? position.split(' ').last
          : position;

  /// One square of the calendar.
  Widget _cell(BuildContext context, PlannedDay day, Project project) {
    final t = SoferTokens.of(context);

    final Color background;
    if (day.isToday) {
      background = t.accent.withValues(alpha: 0.14);
    } else if (!day.isWorkingDay) {
      background = t.rule.withValues(alpha: t.blocks ? .12 : 0.25);
    } else if (day.isBehind) {
      background = t.danger.withValues(alpha: 0.10);
    } else {
      background = Colors.transparent;
    }

    return InkWell(
      onTap: () => _editDay(project, day),
      child: Container(
        decoration: BoxDecoration(
          color: background,
          border: Border.all(
              color: day.isOverridden
                  ? t.caution
                  : (day.isToday ? t.accent : t.rule),
              width: day.isToday || day.isOverridden ? 1.5 : 0.5),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.isEnglish
                  ? '${day.hebrewDay}'
                  : formatHebrewNumber(day.hebrewDay),
              style: TextStyle(
                  fontFamily: t.numeralFamily,
                  fontWeight: t.numeralWeight,
                  fontSize: 12,
                  color: day.isWorkingDay ? t.ink : t.inkFaint),
            ),
            const SizedBox(height: 2),
            if (!day.isWorkingDay)
              Text(
                context.l10n.nonWorkReason(day.closedReason?.label ?? ''),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontFamily: t.labelFamily, fontSize: 9, color: t.inkFaint),
              )
            else ...[
              // The target for the day: the adjusted one where it still matters,
              // the original where the day has already been judged.
              Text(
                _inSquare(
                    context,
                    _position(
                        project,
                        day.isFuture || day.isToday
                            ? day.adjustedTarget
                            : day.plannedTarget)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontFamily: t.numeralFamily,
                    fontWeight: t.numeralWeight,
                    fontSize: 11,
                    color: day.isBehind ? t.danger : t.ink),
              ),
              if (day.isHalfDay)
                Text(context.l10n.pick(he: 'חצי יום', en: 'Half day'),
                    style: TextStyle(
                        fontFamily: t.labelFamily,
                        fontSize: 8,
                        color: t.inkFaint)),
              if (day.actual != null && !day.isFuture)
                Text(
                  context.l10n.pick(
                      he: 'בפועל ${_inSquare(context, _position(project, day.actual!))}',
                      en: 'Actual ${_inSquare(context, _position(project, day.actual!))}'),
                  maxLines: t.blocks ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: t.labelFamily,
                      fontSize: 9,
                      color: day.isBehind ? t.danger : t.inkMuted),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// The month as weeks, Sunday first, with the leading blanks a calendar needs.
  Widget _grid(BuildContext context, ProductionPlan plan, Project project) {
    final t = SoferTokens.of(context);
    final names = context.l10n.isEnglish
        ? const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
        : const ['א', 'ב', 'ג', 'ד', 'ה', 'ו', 'ש'];

    // weekday: Monday is 1 in Dart, and the Hebrew week starts on Sunday.
    int column(DateTime d) => d.weekday % 7;
    final lead = plan.days.isEmpty ? 0 : column(plan.days.first.date);

    return SoferSheet(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
      child: Column(
        children: [
          Row(
            children: [
              for (final n in names)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(n,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontFamily: t.labelFamily,
                            fontSize: 11,
                            letterSpacing: 1.2,
                            color: t.inkMuted)),
                  ),
                ),
            ],
          ),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            // Tall enough for a date, a target and what was actually reached.
            childAspectRatio:
                t.blocks && MediaQuery.sizeOf(context).width < 520 ? .48 : .72,
            children: [
              for (var i = 0; i < lead; i++) const SizedBox.shrink(),
              for (final day in plan.days) _cell(context, day, project),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    final project = _project;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.pick(he: 'לוח הספקים', en: 'Output plan')),
        actions: [
          if (_loaded && project != null && project.targetDaily > 0) ...[
            IconButton(
              icon: const Icon(Icons.print),
              tooltip: context.l10n
                  .pick(he: 'הדפסה או שמירה כ-PDF', en: 'Print or save as PDF'),
              onPressed: () => _print(project, _currentPlan(project)),
            ),
            IconButton(
              icon: const Icon(Icons.table_view),
              tooltip:
                  context.l10n.pick(he: 'ייצוא לאקסל', en: 'Export to Excel'),
              onPressed: () => _exportXlsx(project, _currentPlan(project)),
            ),
          ],
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : project == null
              ? Center(
                  child: Text(context.l10n.pick(
                      he: 'אין פרויקטים לתכנן', en: 'No projects to plan')))
              : SoferPage(
                  maxWidth: 760,
                  child: ListView(
                    children: [
                      if (widget.projects.length > 1)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                          child: DropdownButtonFormField<String>(
                            initialValue:
                                widget.projects.any((p) => p.id == project.id)
                                    ? project.id
                                    : null,
                            decoration: InputDecoration(
                              labelText: context.l10n
                                  .pick(he: 'פרויקט', en: 'Project'),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: widget.projects
                                .map((p) => DropdownMenuItem(
                                    value: p.id, child: Text(p.name)))
                                .toList(),
                            onChanged: (id) {
                              if (id == null) return;
                              setState(() => _project = _editedProjects[id] ??
                                  widget.projects
                                      .firstWhere((p) => p.id == id));
                            },
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                        child: SegmentedButton<bool>(
                          segments: [
                            ButtonSegment(
                                value: false,
                                label: Text(context.l10n
                                    .pick(he: 'חודש', en: 'Month'))),
                            ButtonSegment(
                                value: true,
                                label: Text(
                                    context.l10n.pick(he: 'שבוע', en: 'Week'))),
                          ],
                          selected: {_weekly},
                          onSelectionChanged: (v) =>
                              setState(() => _weekly = v.first),
                        ),
                      ),
                      Builder(builder: (context) {
                        if (project.targetDaily <= 0) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                            child: Text(
                              context.l10n.pick(
                                  he: 'לפרויקט הזה אין יעד יומי, ולכן אין מה לתכנן. אפשר להגדיר אותו במסך הפרויקטים.',
                                  en: 'This project has no daily target, so there is nothing to plan. Set one on the Projects screen.'),
                              style: TextStyle(
                                  fontFamily: t.labelFamily,
                                  fontSize: 14,
                                  height: 1.7,
                                  color: t.inkMuted),
                            ),
                          );
                        }

                        final plan = _currentPlan(project);
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                              child: Row(
                                children: [
                                  IconButton(
                                    onPressed: () => _shift(-1),
                                    icon: const Icon(Icons.chevron_left),
                                    tooltip: _weekly
                                        ? context.l10n.pick(
                                            he: 'שבוע קודם',
                                            en: 'Previous week')
                                        : context.l10n.pick(
                                            he: 'חודש קודם',
                                            en: 'Previous month'),
                                  ),
                                  Expanded(
                                    child: Text(
                                      _periodLabel(plan),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontFamily: t.numeralFamily,
                                          fontWeight: t.numeralWeight,
                                          fontSize: 17,
                                          color: t.ink),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => _shift(1),
                                    icon: const Icon(Icons.chevron_right),
                                    tooltip: _weekly
                                        ? context.l10n.pick(
                                            he: 'שבוע הבא', en: 'Next week')
                                        : context.l10n.pick(
                                            he: 'חודש הבא', en: 'Next month'),
                                  ),
                                ],
                              ),
                            ),
                            _summary(context, plan, project),
                            SoferRule(strong: SoferTokens.of(context).blocks),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(12, 12, 12, 24),
                              child: _grid(context, plan, project),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
    );
  }
}
