import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../models.dart';
import '../theme/app_theme.dart';
import '../widgets/kod_actions.dart';
import '../widgets/kod_surface.dart';
import 'ruled_home_body.dart';

/// The home screen of [AppTheme.kod].
///
/// The institute's logo, made into a working desk: kraft card, warm light, and
/// the ring of light around the line being written. The writer has a quill in
/// one hand, so there is one large turquoise button that is always the next
/// step and always in the same place, and it goes down when it is pressed.
///
/// It shows what [RuledHomeBody] shows and does what it does, from the same
/// [HomeSnapshot] and [HomeActions].
class BlocksHomeBody extends StatelessWidget {
  final HomeSnapshot snapshot;
  final HomeActions actions;
  final bool isSmart;

  /// Leads to the projects screen, for when there is nothing to write yet.
  final VoidCallback onManageProjects;

  /// There are projects, but all of them are closed.
  final bool onlyClosed;

  const BlocksHomeBody({
    super.key,
    required this.snapshot,
    required this.actions,
    required this.isSmart,
    required this.onManageProjects,
    this.onlyClosed = false,
    this.note,
  });

  /// What is being said now, if anything. It has a place of its own above the
  /// buttons; a long one takes its room from the ring, which gives way.
  final KodNoteText? note;

  @override
  Widget build(BuildContext context) {
    final empty = snapshot.projects.isEmpty;
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final wide = box.maxWidth > 680 * scale;
        return Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          bottomNavigationBar: KodActionArea(
            rows: empty ? _emptyRows(context) : _rows(context),
            wide: wide,
            height: box.maxHeight,
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                // At least the height of the window, so the parts spread out
                // over it; more than that, and it scrolls.
                child: LayoutBuilder(
                  builder: (context, view) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: view.maxHeight),
                      child: empty
                          ? _Nothing(
                              date: snapshot.hebrewDate, onlyClosed: onlyClosed)
                          : _Reading(
                              snapshot: snapshot,
                              actions: actions,
                              isSmart: isSmart,
                              wide: wide,
                              room: box.biggest,
                              height: view.maxHeight,
                            ),
                    ),
                  ),
                ),
              ),
              KodNotePlace(note: note, wide: wide),
            ],
          ),
        );
      },
    );
  }

  List<List<KodAction>> _emptyRows(BuildContext context) => [
        [
          KodAction(
            onlyClosed
                ? context.l10n.pick(
                    he: 'ניהול פרויקטים',
                    en: 'Manage projects',
                    yi: 'פֿאַרוואַלטן פּראָיעקטן')
                : context.l10n
                    .pick(he: "פתיחת פרויקט ראשון", en: "Create first project"),
            KodButtonTone.next,
            onManageProjects,
          ),
        ],
      ];

  /// The actions, one list per row on a phone. A wide window lays the same
  /// blocks side by side in the same order.
  List<List<KodAction>> _rows(BuildContext context) {
    final s = snapshot;
    final l10n = context.l10n;
    // Held still while a line is being written to disk, so a double tap cannot
    // file it twice. Not dimmed: it lasts a few milliseconds, and a button
    // that blinks on every line is a distraction.
    final saving = s.isSavingLine;
    VoidCallback? held(VoidCallback? action) => saving ? null : action;

    if (!s.isActive) {
      final ready = s.project != null;
      if (!ready) {
        return [
          [
            KodAction(
              l10n.pick(
                  he: 'בחירת פרויקט',
                  en: 'Choose a project',
                  yi: 'אויסקלײַבן אַ פּראָיעקט'),
              KodButtonTone.next,
              () => chooseProject(context, s, actions),
            ),
          ],
        ];
      }
      return [
        [
          KodAction(l10n.pick(he: "תחילת כתיבה", en: "Start writing"),
              KodButtonTone.next, actions.onStart),
        ],
        [
          KodAction(
            l10n.pick(he: "הזנה ידנית", en: "Manual entry"),
            KodButtonTone.dark,
            actions.onManualEntry,
            note: l10n.pick(
                he: 'למה שכבר נכתב',
                en: 'For what is already written',
                yi: 'פֿאַר וואָס איז שוין געשריבן'),
          ),
        ],
      ];
    }

    final finish = KodAction(
        l10n.pick(he: "סיים", en: "Finish"),
        KodButtonTone.dark,
        // Never held: finishing a line and stopping right after is queued by
        // the home screen, and must not lose its second tap.
        actions.onStop);
    final pause = KodAction(l10n.pick(he: "הפסקה", en: "Break"),
        KodButtonTone.dark, held(actions.onBreak));

    // On a break, and while reading over, the next step is to write again. So
    // that is what the turquoise block says, in the place it always is.
    if (s.isPaused) {
      return [
        [
          KodAction(l10n.pick(he: "המשך", en: "Resume"), KodButtonTone.next,
              actions.onResume),
        ],
        [finish],
      ];
    }
    if (s.isReadingCorrection) {
      return [
        [
          KodAction(l10n.pick(he: 'חזרה לכתיבה', en: 'Back to writing'),
              KodButtonTone.next, held(actions.onReadingCorrection)),
        ],
        [pause, finish],
      ];
    }
    return [
      [
        KodAction(
          isSmart
              ? l10n.pick(
                  he: s.wordEntry ? 'סמן מילה אחרונה' : "סיימתי שורה",
                  en: s.wordEntry ? 'Select last word' : "Finished a line")
              : l10n.pick(he: "איפוס זמן שורה", en: "Reset line timer"),
          KodButtonTone.next,
          held(isSmart ? actions.onNextLine : actions.onLap),
        ),
      ],
      if (isSmart && s.project?.type == ProjectType.mezuza)
        [
          KodAction(
              l10n.pick(he: "עבור למזוזה הבאה", en: "Move to next Mezuzah"),
              KodButtonTone.dark,
              held(actions.onSkipMezuza)),
        ],
      [pause, finish],
    ];
  }
}

/// The projects, each a full-width row: a list to press rather than a small
/// arrow to aim at.
Future<void> chooseProject(
    BuildContext context, HomeSnapshot snapshot, HomeActions actions) async {
  final chosen = await showDialog<Project>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.l10n.pick(
          he: 'בחירת פרויקט',
          en: 'Choose a project',
          yi: 'אויסקלײַבן אַ פּראָיעקט')),
      contentPadding: const EdgeInsets.fromLTRB(0, 18, 0, 12),
      children: [
        for (final project in snapshot.projects)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
            // The one in use is already pressed in.
            child: project.id == snapshot.project?.id
                ? InkWell(
                    onTap: () => Navigator.pop(context, project),
                    borderRadius: BorderRadius.circular(18),
                    child: KodWell(
                      onPaper: true,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      child: Text(project.name,
                          style: kodType(19, FontWeight.w800, height: 1.25)),
                    ),
                  )
                : KodButton(
                    tone: KodButtonTone.light,
                    depth: 5,
                    radius: 18,
                    onPressed: () => Navigator.pop(context, project),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(project.name,
                            style: kodType(19, FontWeight.w600,
                                height: 1.25, pressed: false)),
                      ),
                    ),
                  ),
          ),
      ],
    ),
  );
  if (chosen != null) actions.onProjectChanged(chosen);
}

/// Everything above the buttons: the ring that says where the writer is, the
/// project, and the figures.
class _Reading extends StatelessWidget {
  final HomeSnapshot snapshot;
  final HomeActions actions;
  final bool isSmart;
  final bool wide;
  final Size room;

  /// What the window leaves for this part.
  final double height;

  const _Reading({
    required this.snapshot,
    required this.actions,
    required this.isSmart,
    required this.wide,
    required this.room,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final edge = wide ? 48.0 : 18.0;
    final additions = s.hasHomeAdditions
        ? Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _Extras(snapshot: s, actions: actions),
          )
        : null;
    final about = _ProjectName(snapshot: s, actions: actions);
    final figures = _figures(context);

    if (wide) {
      final ring =
          math.min(room.width * .38, room.height * .54).clamp(190.0, 430.0);
      return Padding(
        padding: EdgeInsets.fromLTRB(edge, 12, edge, 14),
        child: Row(
          children: [
            Expanded(flex: 5, child: Center(child: _position(context, ring))),
            SizedBox(width: edge),
            Expanded(
              flex: 6,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  about,
                  if (!s.isActive) const SizedBox(height: 10),
                  _Line(_facts(context)),
                  const SizedBox(height: 18),
                  _Figures(figures, gap: 14),
                  if (additions != null) additions,
                ],
              ),
            ),
          ],
        ),
      );
    }

    // On a low screen the figures stand beside the ring rather than under it,
    // so that everything is seen at once and the ring stays large enough to
    // read. A tall one has room for a large ring with the figures beneath.
    final low = room.height < 690 &&
        s.project != null &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    final shown = low || !figures.take(2).any((f) => f.isLong)
        ? figures.take(2).toList()
        : figures.take(1).toList();
    final rest = figures.skip(shown.length);
    return _Gathered(
      height: height,
      most: (low ? room.width * .47 : 290) + _ringMargin,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(edge, 2, edge, low ? 4 : 0),
          child: about,
        ),
        LayoutBuilder(
          builder: (context, box) {
            final ring = _position(
                context,
                math.min(box.maxHeight - _ringMargin,
                    low ? box.maxWidth * .47 : box.maxWidth - 2 * edge));
            if (!low) return Center(child: ring);
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              child: Row(
                children: [
                  ring,
                  const SizedBox(width: 14),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, side) => FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: side.maxWidth,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (i, figure) in shown.indexed) ...[
                                if (i > 0) const SizedBox(height: 10),
                                _Figures.well(figure, narrow: true),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A phone has room for one row of figures, the ones that matter
              // now; the rest are said in words beneath them.
              if (!low) _Figures(shown, gap: 10),
              if (additions != null) additions,
              const SizedBox(height: 7),
              _Line([
                for (final figure in rest)
                  (label: figure.caption, value: figure.value),
                ..._facts(context).reversed,
              ]),
            ],
          ),
        ),
      ],
    );
  }

  /// The ring with the position in it — or the clock, when the position is
  /// not being followed.
  Widget _position(BuildContext context, double size) {
    final s = snapshot;
    final l10n = context.l10n;
    final smart = isSmart && s.project != null;
    final lines = s.unitLines;

    final String lead;
    String? above, below;
    if (s.project == null) {
      lead = l10n.pick(
          he: "בחר פרויקט להתחלת עבודה",
          en: "Choose a project to start writing");
    } else if (!smart) {
      lead = s.elapsed;
      below = s.isReadingCorrection
          ? l10n.pick(he: 'קריאה / תיקון', en: 'Reading / correction')
          : s.isPaused
              ? l10n.pick(he: "בהפסקה", en: "On break")
              : s.isRunning
                  ? l10n.pick(he: 'זמן עבודה', en: 'Working time')
                  : l10n.pick(he: "מוכן להתחיל", en: "Ready to start");
    } else if (s.positionTitle case final title?) {
      lead = title;
      // The line goes under the rest, rather than breaking wherever it may.
      final cut = s.pageLabel.lastIndexOf(' · ');
      below = cut < 0
          ? s.pageLabel
          : '${s.pageLabel.substring(0, cut)}\n${s.pageLabel.substring(cut + 3)}';
    } else {
      above = s.pageLabel;
      lead = '${s.positionUnit} ${s.currentLine}';
      below = lines == null
          ? null
          : l10n.pick(he: 'מתוך $lines', en: 'of $lines', yi: 'פֿון $lines');
    }

    final done = smart && lines != null && lines > 0
        ? (s.currentLine - 1) / lines
        : s.progress;
    // A small ring still has to be read.
    final small = math.max(size * .062, 13.0);
    final ring = KodRing(
      value: done,
      size: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (above != null)
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(above, style: kodType(small, FontWeight.w500))),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: size * 1.4),
                child: Text(
                  lead,
                  textAlign: TextAlign.center,
                  style: kodType(s.project == null ? size * .11 : size * .215,
                          FontWeight.w800,
                          height: 1.12)
                      .copyWith(letterSpacing: -size * .003),
                ),
              ),
            ),
          ),
          if (below != null)
            Flexible(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: size * .05),
                child: Text(below,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: kodType(small, FontWeight.w500, height: 1.2)),
              ),
            ),
        ],
      ),
    );
    // Everything here is drawn to the size of the ring and is large already;
    // scaled again, it would run into its own rim.
    Widget fixed(Widget child) =>
        MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: child);
    if (!smart) return fixed(ring);

    // Saying where the quill is belongs to the position, so the whole ring
    // answers to it; the small button on its rim is what says so.
    return fixed(GestureDetector(
      onTap: actions.onEditPosition,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            ring,
            Positioned(
              bottom: -16,
              child: KodButton(
                tone: KodButtonTone.light,
                depth: 4,
                radius: 24,
                onPressed: actions.onEditPosition,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: Text(
                    l10n.pick(he: 'שינוי מיקום', en: 'Change position'),
                    style: kodType(16, FontWeight.w600, pressed: false),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ));
  }

  List<_Figure> _figures(BuildContext context) {
    final s = snapshot;
    final l10n = context.l10n;
    if (s.project == null) return const [];
    final today = _Figure(s.todayOutput,
        l10n.pick(he: 'נכתב היום', en: 'Written today', yi: 'הײַנט געשריבן'));
    final rate = s.hourlyRate == null
        ? null
        : _Figure(s.hourlyRate!, l10n.pick(he: "לשעה", en: "Per hour"));
    if (!s.isActive) {
      return [
        today,
        if (s.doneOfTotal case final done?)
          _Figure(done, l10n.pick(he: "מהעבודה", en: "Of project")),
        if (rate != null) rate,
        if (s.completion case final finishOn?)
          _Figure(
              finishOn, l10n.pick(he: "צפי סיום", en: "Estimated completion")),
      ];
    }
    return [
      if (s.isPaused)
        _Figure(
          s.breakElapsed.isEmpty
              ? l10n.pick(he: "בהפסקה", en: "On break")
              : s.breakElapsed,
          s.breakRemaining.isEmpty
              ? l10n.pick(he: "הפסקה", en: "Break")
              : s.breakOverrun
                  ? l10n.pick(
                      he: "חריגה ${s.breakRemaining}",
                      en: "Overtime ${s.breakRemaining}")
                  : l10n.pick(
                      he: "נותרו ${s.breakRemaining}",
                      en: "Remaining ${s.breakRemaining}"),
          urgent: s.breakOverrun,
        ),
      _Figure(s.shownLineValue, s.shownLineLabel, urgent: s.lineClockOverrun),
      if (isSmart)
        _Figure(s.elapsed, l10n.pick(he: 'זמן עבודה', en: 'Working time')),
      today,
      if (rate != null) rate,
    ];
  }

  /// What is worth knowing but not worth a figure of its own.
  List<_Fact> _facts(BuildContext context) {
    final s = snapshot;
    final l10n = context.l10n;
    return [
      (label: null, value: s.hebrewDate),
      if (s.isActive) ...[
        if (s.doneOfTotal case final done?)
          (label: l10n.pick(he: "מהעבודה", en: "Of project"), value: done),
        if (s.completion case final finishOn?)
          (
            label: l10n.pick(he: "צפי סיום", en: "Estimated completion"),
            value: finishOn
          ),
      ] else if (s.completionDetail case final detail?)
        (label: null, value: detail),
    ];
  }
}

/// The button on the ring's rim, and a little air.
const double _ringMargin = 34;

/// Three parts one under the other on a phone. The first and last take what
/// they need and the middle one, the ring, takes what is left: it is the only
/// one that says as much when it is smaller. When even a small ring does not
/// fit, the whole is taller than the window and scrolls.
class _Gathered extends MultiChildRenderObjectWidget {
  final double height;

  /// The most the middle one may take.
  final double most;

  const _Gathered(
      {required this.height, required this.most, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGathered(height, most);

  @override
  void updateRenderObject(BuildContext context, _RenderGathered object) =>
      object
        ..height = height
        ..most = most;
}

class _GatheredParent extends ContainerBoxParentData<RenderBox> {}

class _RenderGathered extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GatheredParent>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GatheredParent> {
  _RenderGathered(this._height, this._most);

  static const double _least = 128 + _ringMargin;

  double _most;
  set most(double value) {
    if (value == _most) return;
    _most = value;
    markNeedsLayout();
  }

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GatheredParent) {
      child.parentData = _GatheredParent();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final first = firstChild!;
    final middle = childAfter(first)!;
    final last = lastChild!;
    final loose = BoxConstraints(minWidth: width, maxWidth: width);
    first.layout(loose, parentUsesSize: true);
    last.layout(loose, parentUsesSize: true);
    final taken = first.size.height + last.size.height;
    final ring =
        (_height - taken).clamp(_least, math.max(_least, _most)).toDouble();
    middle.layout(BoxConstraints.tightFor(width: width, height: ring));
    final whole = math.max(_height, taken + ring);
    size = constraints.constrain(Size(width, whole));
    final air = whole - taken - ring;
    (first.parentData! as _GatheredParent).offset = Offset.zero;
    (middle.parentData! as _GatheredParent).offset =
        Offset(0, first.size.height + air / 2);
    (last.parentData! as _GatheredParent).offset =
        Offset(0, whole - last.size.height);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// The tools the writer switched on for this screen: what can be pressed is a
/// button, what only tells is a line of words.
class _Extras extends StatelessWidget {
  final HomeSnapshot snapshot;
  final HomeActions actions;

  const _Extras({required this.snapshot, required this.actions});

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final l10n = context.l10n;

    Widget words(IconData icon, String text, {bool urgent = false}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: urgent ? KodPalette.onDark : null),
            const SizedBox(width: 8),
            Flexible(
              child: Text(text,
                  style: kodType(16, FontWeight.w600,
                      height: 1.25,
                      color: urgent ? KodPalette.onDark : null,
                      pressed: false)),
            ),
          ],
        );
    Widget tell(IconData icon, String text, {bool urgent = false}) => urgent
        ? KodWell(
            filled: true,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: words(icon, text, urgent: true),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: words(icon, text),
          );
    Widget press(IconData icon, String text, VoidCallback? onPressed,
            {bool urgent = false}) =>
        Opacity(
          opacity: onPressed == null ? .5 : 1,
          child: KodButton(
            tone: urgent ? KodButtonTone.dark : KodButtonTone.light,
            depth: 4,
            radius: 20,
            onPressed: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: words(icon, text, urgent: urgent),
            ),
          ),
        );

    return Wrap(
      spacing: 12,
      runSpacing: 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (s.showSessionConditions)
          press(
              Icons.thermostat_outlined,
              l10n.pick(
                  he: s.isActive ? 'תנאי הישיבה' : 'תנאי הישיבה הבאה',
                  en: s.isActive
                      ? 'Session conditions'
                      : 'Next session conditions'),
              s.isSavingLine ? null : actions.onSessionConditions),
        // While reading, going back to writing is the turquoise button.
        if (s.showReadingCorrection && !s.isReadingCorrection)
          press(
              Icons.menu_book_outlined,
              l10n.pick(he: 'קריאה / תיקון', en: 'Reading / correction'),
              s.isPaused || s.isSavingLine
                  ? null
                  : actions.onReadingCorrection),
        if (s.showReadingCorrection)
          tell(
              Icons.menu_book_outlined,
              l10n.pick(
                  he: 'קריאה / תיקון: ${s.readingCorrectionElapsed}',
                  en: 'Reading / correction: ${s.readingCorrectionElapsed}')),
        if (s.writingTargetStatus case final value?)
          s.showWritingTargetButton && actions.onWritingTarget != null
              ? press(Icons.hourglass_bottom, value, actions.onWritingTarget,
                  urgent: s.writingTargetOverrun)
              : tell(Icons.hourglass_bottom, value,
                  urgent: s.writingTargetOverrun),
        if (s.endTimeStatus case final value?)
          tell(Icons.alarm, value, urgent: s.endTimeOverrun),
        if (s.metronomeBpm case final bpm?)
          tell(
              Icons.graphic_eq,
              s.metronomeActive
                  ? l10n.pick(
                      he: 'מטרונום · $bpm פעימות בדקה',
                      en: 'Metronome · $bpm beats per minute')
                  : s.isActive
                      ? l10n.pick(
                          he: 'מטרונום · $bpm פעימות בדקה · מושהה',
                          en: 'Metronome · $bpm beats per minute · paused')
                      : l10n.pick(
                          he: 'מטרונום · $bpm פעימות בדקה · יתחיל עם הטיימר',
                          en: 'Metronome · $bpm beats per minute · starts with the timer')),
      ],
    );
  }
}

/// Which project this is. Pressing it changes it, until the writing starts.
class _ProjectName extends StatelessWidget {
  final HomeSnapshot snapshot;
  final HomeActions actions;

  const _ProjectName({required this.snapshot, required this.actions});

  @override
  Widget build(BuildContext context) {
    final project = snapshot.project;
    if (project == null) return const SizedBox.shrink();
    if (snapshot.isActive) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(project.name,
            style: kodType(MediaQuery.sizeOf(context).width < 680 ? 20 : 24,
                FontWeight.w700,
                height: 1.25)),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: KodButton(
        tone: KodButtonTone.light,
        depth: 5,
        radius: 26,
        onPressed: () => chooseProject(context, snapshot, actions),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 9, 12, 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(project.name,
                    style: kodType(20, FontWeight.w700,
                        height: 1.25, pressed: false)),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }
}

class _Figure {
  final String value;
  final String caption;
  final bool urgent;

  const _Figure(this.value, this.caption, {this.urgent = false});

  /// Dates and equivalents are sentences, and take a whole row.
  bool get isLong => value.length > 13;
}

/// The figures, each in its own hollow: two to a row, and a long one alone.
class _Figures extends StatelessWidget {
  final List<_Figure> figures;
  final double gap;

  const _Figures(this.figures, {required this.gap});

  @override
  Widget build(BuildContext context) {
    // Long ones go last, so that the short ones pair up.
    final ordered = [
      ...figures.where((f) => !f.isLong),
      ...figures.where((f) => f.isLong),
    ];
    final rows = <List<_Figure>>[];
    for (final figure in ordered) {
      if (!figure.isLong && rows.isNotEmpty && rows.last.length == 1) {
        rows.last.add(figure);
      } else {
        rows.add([figure]);
      }
    }
    return Column(
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          Row(
            children: [
              for (final (j, figure) in row.indexed) ...[
                if (j > 0) SizedBox(width: gap),
                Expanded(child: well(figure)),
              ],
            ],
          ),
        ],
      ],
    );
  }

  static Widget well(_Figure figure, {bool narrow = false}) {
    // Red on kraft is hard to read, so time that has run over is turned
    // inside out instead: light on ink, which no other figure is.
    final color = figure.urgent ? KodPalette.onDark : null;
    Widget fit(Widget child) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: child);
    final value = Text(figure.value,
        maxLines: narrow ? 3 : 1,
        overflow: TextOverflow.ellipsis,
        style: kodType(figure.isLong ? (narrow ? 17 : 24) : (narrow ? 28 : 33),
            FontWeight.w800,
            height: 1.2, color: color, pressed: !figure.urgent));
    return KodWell(
      filled: figure.urgent,
      padding: EdgeInsets.symmetric(
          horizontal: narrow ? 14 : 18, vertical: narrow ? 8 : 11),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A sentence in a narrow hollow goes over to a second line; a clock
          // is never broken, only made smaller.
          if (narrow && figure.isLong) value else fit(value),
          fit(Text(figure.caption,
              style: kodType(16, FontWeight.w400,
                  color: color, pressed: !figure.urgent))),
        ],
      ),
    );
  }
}

typedef _Fact = ({String? label, String value});

/// Facts in running words.
class _Line extends StatelessWidget {
  final List<_Fact> facts;

  const _Line(this.facts);

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 22,
        runSpacing: 2,
        children: [
          for (final fact in facts)
            Text.rich(TextSpan(children: [
              if (fact.label case final label?)
                TextSpan(text: '$label ', style: kodType(16, FontWeight.w400)),
              TextSpan(
                  text: fact.value,
                  style: kodType(16,
                      fact.label == null ? FontWeight.w400 : FontWeight.w700)),
            ])),
        ],
      );
}

class _Nothing extends StatelessWidget {
  final String date;
  final bool onlyClosed;

  const _Nothing({required this.date, required this.onlyClosed});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(date, style: kodType(17, FontWeight.w400)),
            const SizedBox(height: 14),
            Text(
              onlyClosed
                  ? context.l10n.pick(
                      he: 'אין פרויקטים פתוחים לכתיבה',
                      en: 'No projects open for writing',
                      yi: 'קיין אָפֿענע פּראָיעקטן צום שרײַבן')
                  : context.l10n
                      .pick(he: "אין עוד פרויקטים", en: "No projects yet"),
              textAlign: TextAlign.center,
              style: kodType(44, FontWeight.w800, height: 1.1),
            ),
            const SizedBox(height: 10),
            Text(
              onlyClosed
                  ? context.l10n.pick(
                      he: 'אפשר לפתוח פרויקט חדש או לפתוח מחדש פרויקט סגור.',
                      en: 'Create a project or reopen a closed project.',
                      yi:
                          'איר קענט שאַפֿן אַ פּראָיעקט אָדער ווידער עפֿענען אַ פֿאַרמאַכטן פּראָיעקט.')
                  : context.l10n.pick(
                      he: "פתח פרויקט ראשון כדי להתחיל למדוד כתיבה, רווח וצפי סיום.",
                      en: "Create your first project to start measuring writing, profit, and estimated completion."),
              textAlign: TextAlign.center,
              style: kodType(19, FontWeight.w400, height: 1.5),
            ),
          ],
        ),
      );
}

/// One entry of [BlocksHomeBar]'s menu.
typedef BlocksMenuItem = ({String label, VoidCallback onSelected});

/// The row along the top: where else there is to go, in words.
class BlocksHomeBar extends StatelessWidget {
  final List<BlocksMenuItem> destinations;
  final List<BlocksMenuItem> more;

  /// Shown before the destinations — the voice status, when there is one.
  final Widget? status;

  const BlocksHomeBar(
      {super.key, required this.destinations, required this.more, this.status});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 680;

    Widget button(String label, VoidCallback onPressed) => KodButton(
          tone: KodButtonTone.light,
          depth: 4,
          radius: 24,
          onPressed: onPressed,
          child: Padding(
            padding:
                EdgeInsets.symmetric(horizontal: wide ? 20 : 13, vertical: 9),
            child: Text(label,
                style:
                    kodType(wide ? 17 : 16, FontWeight.w600, pressed: false)),
          ),
        );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              wide ? 48 : 12, wide ? 20 : 12, wide ? 48 : 12, 8),
          child: Row(
            children: [
              if (wide)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 24),
                  child: Text(
                    context.l10n.appName,
                    style: context.l10n.isEnglish
                        ? kodType(24, FontWeight.w800)
                        // The logo's own lettering.
                        : kodType(31, FontWeight.w400)
                            .copyWith(fontFamily: 'StamBeitYosef'),
                  ),
                ),
              Expanded(
                child: Wrap(
                  alignment:
                      wide ? WrapAlignment.end : WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: wide ? 12 : 4,
                  runSpacing: 8,
                  children: [
                    if (status case final widget?) widget,
                    for (final item in destinations)
                      button(item.label, item.onSelected),
                    Builder(
                      builder: (context) => button(
                        context.l10n.pick(he: 'עוד', en: 'More', yi: 'נאָך'),
                        () => _openMore(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens under the button that was pressed.
  Future<void> _openMore(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final corner =
        box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay);
    final chosen = await showMenu<BlocksMenuItem>(
      context: context,
      position: RelativeRect.fromRect(
          corner & Size(box.size.width, 0), Offset.zero & overlay.size),
      items: [
        for (final item in more)
          PopupMenuItem(
            value: item,
            height: 52,
            child: Text(item.label,
                style: kodType(18, FontWeight.w500, pressed: false)),
          ),
      ],
    );
    chosen?.onSelected();
  }
}
