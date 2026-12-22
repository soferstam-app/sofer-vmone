import '../logic/writing_conditions.dart';
import '../logic/writing_timeline.dart';
import 'dart:convert';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../logic/entry_builder.dart';
import '../logic/hebrew_clock.dart';
import '../logic/id_generator.dart';
import '../logic/production_calculator.dart';
import '../logic/session_logic.dart';
import '../logic/writing_journal.dart';
import '../models.dart';
import '../widgets/confirm.dart';
import 'entry_sheet.dart';
import 'entry_draft.dart';

/// Transient fields live in the journal row until storage accepts the save.
class JournalInlineEditor extends StatefulWidget {
  final DateTime day;
  final DayStart dayStart;
  final JournalEntry? entry;
  final List<Project> projects;
  final List<WorkSession> history;
  final Future<void> Function(EntrySave) onAdd;
  final Future<void> Function(List<WorkSession>) onEdit;
  final VoidCallback onClose;
  final Future<void> Function(EntryDraft?, String) onFullForm;

  const JournalInlineEditor({
    super.key,
    required this.day,
    this.dayStart = DayStart.midnight,
    this.entry,
    required this.projects,
    required this.history,
    required this.onAdd,
    required this.onEdit,
    required this.onClose,
    required this.onFullForm,
  });

  @override
  State<JournalInlineEditor> createState() => _JournalInlineEditorState();
}

class _JournalInlineEditorState extends State<JournalInlineEditor> {
  Project? _project;
  late final TextEditingController _from;
  late final TextEditingController _to;
  late final TextEditingController _firstLine;
  late final TextEditingController _lastLine;
  late final TextEditingController _amount;
  late final TextEditingController _minutes;
  late final TextEditingController _notes;
  late final String _initialMinutes;
  late final List<String> _initialOutput;
  late final String _entryId;
  bool _recordTime = false;
  bool _saving = false;

  /// Hours of the clock rather than a length. Both say how long; only the
  /// hours say when.
  bool _byClock = false;
  TimeOfDay _clockFrom = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _clockTo = const TimeOfDay(hour: 10, minute: 0);
  late final bool _initialByClock;
  late final TimeOfDay _initialFrom;
  late final TimeOfDay _initialTo;
  String? _error;
  String _mode = 'set';

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    final slices = entry?.sessions ?? const <WorkSession>[];
    for (final p in widget.projects) {
      if (p.id == entry?.projectId) _project = p;
    }
    if (entry == null && widget.projects.isNotEmpty) {
      _project = widget.projects.first;
    }
    final ordered = [...slices]..sort((a, b) => a.amount.compareTo(b.amount));
    final first = ordered.isEmpty ? null : ordered.first;
    final last = ordered.isEmpty ? null : ordered.last;
    _from = TextEditingController(text: first?.amount.toString() ?? '');
    _to = TextEditingController(text: last?.amount.toString() ?? '');
    _firstLine = TextEditingController(text: first?.startLine.toString() ?? '');
    _lastLine = TextEditingController(text: last?.endLine.toString() ?? '');
    _amount = TextEditingController(text: first?.amount.toString() ?? '');
    _initialMinutes =
        entry == null ? '' : (entry.duration.inMilliseconds / 60000).toString();
    _minutes = TextEditingController(text: _initialMinutes);
    _notes = TextEditingController(text: entry?.notes ?? '');
    _recordTime = entry?.timeRecorded ?? false;
    _entryId = slices.isEmpty
        ? IdGenerator.generate()
        : slices.first.entryId ?? IdGenerator.generate();
    _mode = first?.tefillinType ?? 'set';
    _initialOutput = _output;
    final hours = entry?.hours;
    if (hours != null && hours.isKnown) {
      _clockFrom = TimeOfDay.fromDateTime(hours.entered);
      _clockTo = TimeOfDay.fromDateTime(hours.left);
      // What the timer measured holds its seconds and its breaks. It is shown
      // as the length it is, and becomes two plain hours only when asked.
      _byClock = hours.complete &&
          hours.ranges.length == 1 &&
          slices.every((s) => s.isManual);
    }
    _initialByClock = _byClock;
    _initialFrom = _clockFrom;
    _initialTo = _clockTo;
  }

  List<String> get _output => [
        _from.text,
        _to.text,
        _firstLine.text,
        _lastLine.text,
        _amount.text,
        _mode
      ];

  bool get _simpleOutput {
    final p = _project;
    if (p == null) return false;
    final entry = widget.entry;
    if (entry == null) return true;
    final sessions = entry.sessions;
    if (sessions.any((s) => s.isInvalid || s.isPartialLine || s.backlogOnly)) {
      return false;
    }
    if (p.type.isPaged) {
      final sorted = [...sessions]
        ..sort((a, b) => a.amount.compareTo(b.amount));
      final lines = ProductionCalculator.linesPerPageOf(p);
      for (var i = 0; i < sorted.length; i++) {
        if (sorted[i].linesPerPageAtEntry != null &&
            sorted[i].linesPerPageAtEntry != lines) {
          return false;
        }
        if (i > 0 &&
            (sorted[i].amount != sorted[i - 1].amount + 1 ||
                sorted[i].startLine != 1 ||
                sorted[i - 1].endLine != lines)) {
          return false;
        }
      }
      return true;
    }
    return sessions.length == 1 &&
        sessions.first.mezuzaIndex == null &&
        sessions.first.pairIndex == null &&
        sessions.first.parshiya == null &&
        sessions.first.startLine == 0 &&
        sessions.first.endLine == 0;
  }

  bool get _timeChanged {
    final entry = widget.entry;
    if (entry == null) return true;
    if (_recordTime != entry.timeRecorded) return true;
    if (!_recordTime) return false;
    if (_byClock != _initialByClock) return true;
    return _byClock
        ? _clockFrom != _initialFrom || _clockTo != _initialTo
        : _minutes.text != _initialMinutes;
  }

  ({DateTime start, DateTime end}) get _clockRange =>
      WritingJournalLogic.clockRange(widget.day, widget.dayStart,
          fromHour: _clockFrom.hour,
          fromMinute: _clockFrom.minute,
          toHour: _clockTo.hour,
          toMinute: _clockTo.minute);

  /// The minutes as typed, or why they cannot be used.
  double? _checkedMinutes() {
    if (!_recordTime) return null;
    if (_byClock) {
      if (_clockFrom == _clockTo) {
        throw FormatException(context.l10n.pick(
            he: 'שעת הסיום זהה לשעת ההתחלה',
            en: 'The end time is the same as the start time',
            yi: 'די ענדיק־שעה איז די זעלבע ווי די אָנהייב־שעה'));
      }
      return null;
    }
    final minutes = double.tryParse(_minutes.text.trim());
    if (minutes == null ||
        !minutes.isFinite ||
        minutes < 0 ||
        minutes > 7 * 24 * 60) {
      throw FormatException(context.l10n.pick(
          he: 'יש להזין זמן תקין בדקות (עד שבוע)',
          en: 'Enter valid minutes (up to one week)'));
    }
    return minutes;
  }

  Future<void> _save() async {
    if (_saving || (_project == null && widget.entry == null)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final parsedMinutes = _checkedMinutes();
      final timeChanged = _timeChanged;
      // Two hours just stated, as against a length, or hours left as they were.
      final clock = _recordTime && _byClock && timeChanged ? _clockRange : null;
      final duration = clock != null
          ? clock.end.difference(clock.start)
          : !_recordTime
              ? Duration.zero
              : !timeChanged
                  ? widget.entry!.duration
                  : Duration(milliseconds: (parsedMinutes! * 60000).round());
      final entry = widget.entry;
      final original = entry?.sessions ?? const <WorkSession>[];
      final start = clock?.start ??
          (original.isEmpty
              ? DateTime(widget.day.year, widget.day.month, widget.day.day, 12)
              : original.first.startTime);
      final hoursKnown = clock != null ||
          (!timeChanged && original.every((s) => s.timeOfDayKnown));
      final outputChanged = entry == null ||
          List.generate(_output.length, (i) => _output[i] != _initialOutput[i])
              .any((v) => v);
      EntryBuilt? built;
      if (outputChanged && _simpleOutput) {
        final ids = original.map((s) => s.id).toSet();
        final result = EntryBuilder.build(
            input: EntryInput(
              project: _project!,
              start: start,
              end: start.add(duration),
              statedDate: widget.day,
              isManual: true,
              timeRecorded: _recordTime,
              timeOfDayKnown: hoursKnown,
              entryId: _entryId,
              pageFrom: _from.text,
              pageTo: _to.text,
              lineFrom: _firstLine.text,
              lineTo: _lastLine.text,
              amount: _amount.text,
              tefillinMode: _mode,
            ),
            history: widget.history.where((s) => !ids.contains(s.id)));
        if (result is EntryRejected) {
          throw FormatException(context.l10n.businessMessage(result.message));
        }
        built = result as EntryBuilt;
        if (built.overlapsRecordedWork) {
          if (!await confirmOverlap(context,
              pages: built.sessions.map((s) => s.amount).toList())) {
            return;
          }
          if (!mounted) return;
        }
      }
      var replacements = built?.sessions ?? original;
      if (built == null && entry != null && timeChanged) {
        final measured = original.fold<int>(
            0,
            (sum, s) =>
                sum +
                (s.timeRecorded && !s.duration.isNegative
                    ? s.duration.inMilliseconds
                    : 0));
        final ranges = SessionLogic.splitByWeight(
            start: start,
            end: start.add(duration),
            weights: [
              for (final s in original)
                measured == 0
                    ? 1
                    : (s.timeRecorded && !s.duration.isNegative
                        ? s.duration.inMilliseconds
                        : 0)
            ]);
        replacements = [
          for (var i = 0; i < original.length; i++)
            WorkSession.fromJson({
              ...original[i]
                  .copyWith(
                      startTime: ranges[i].start,
                      endTime: ranges[i].end,
                      timeRecorded: _recordTime,
                      timeOfDayKnown: hoursKnown)
                  .toJson(),
              'dayRule': null,
              'workingDateAtEntry': widget.day.toIso8601String(),
              'isManual': true
            })
        ];
      }
      // Reuse record identities when their physical page remains in the entry.
      // Removed slices become tombstones so backup merge cannot revive them.
      final used = <String>{};
      replacements = [
        for (final s in replacements) _withOriginalIdentity(s, original, used)
      ];
      if (clock != null) {
        replacements = [
          for (final s in replacements)
            s.copyWith(extraFields: {
              ...s.extraFields,
              WritingTimeline.key: [
                WritingSpan(s.startTime, s.endTime, s.duration.inMilliseconds)
                    .toJson()
              ]
            })
        ];
      } else if (built != null && original.isNotEmpty && !timeChanged) {
        // Correcting what was written does not change when it was written.
        replacements = WritingTimeline.allocate(
            replacements, [for (final s in original) ...WritingTimeline.of(s)]);
      }
      final next = [
        for (final old in original)
          if (!used.contains(old.id)) old.copyWith(isDeleted: true),
        for (final s in replacements)
          s.copyWith(extraFields: {
            ...s.extraFields,
            'entryNotes': _notes.text.trim()
          }),
      ];
      if (entry == null) {
        await widget.onAdd(EntrySave(
            project: _project!,
            sessions: next,
            reachedPage: built!.reachedPage,
            reachedLine: built.reachedLine,
            backlogOnly: false));
      } else {
        await widget.onEdit(next);
      }
      if (mounted) widget.onClose();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  WorkSession _withOriginalIdentity(
      WorkSession next, List<WorkSession> original, Set<String> used) {
    WorkSession? match;
    for (final old in original) {
      if (!used.contains(old.id) &&
          (next.id == old.id ||
              (_project!.type.isPaged && next.amount == old.amount) ||
              (!_project!.type.isPaged && original.length == 1))) {
        match = old;
        break;
      }
    }
    if (match == null) {
      if (original.isEmpty) return next;
      final first = original.first.extraFields[WritingConditions.key];
      final same = original.every((s) =>
          jsonEncode(s.extraFields[WritingConditions.key]) ==
          jsonEncode(first));
      return next.copyWith(extraFields: {
        ...next.extraFields,
        WritingConditions.key: same ? first : null,
        WritingTimeline.key: <dynamic>[]
      });
    }
    used.add(match.id);
    // Notes/time editing retains every output and extension field. A rebuilt
    // range retains its new output and carries old extensions and identity.
    return WorkSession.fromJson({
      ...match.extraFields,
      ...next.toJson(),
      WritingConditions.key: match.extraFields[WritingConditions.key],
      WritingTimeline.key:
          (next.startTime == match.startTime && next.endTime == match.endTime)
              ? match.extraFields[WritingTimeline.key]
              : <dynamic>[],
      'id': match.id,
      'deletedAt': match.deletedAt?.toIso8601String(),
      'restoredAt': match.restoredAt?.toIso8601String(),
    });
  }

  Widget _field(
          TextEditingController controller, String he, String en, String yi) =>
      SizedBox(
          width: 155,
          child: TextField(
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  labelText: context.l10n.pick(he: he, en: en, yi: yi),
                  border: const OutlineInputBorder())));

  List<Widget> _timeFields() {
    final l10n = context.l10n;
    String clock(TimeOfDay time) => '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
    final nextDay = _clockTo.isBefore(_clockFrom);
    return [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
                value: false,
                label:
                    Text(l10n.pick(he: 'משך', en: 'Duration', yi: 'געדויער'))),
            ButtonSegment(
                value: true,
                label: Text(l10n.pick(
                    he: 'משעה עד שעה',
                    en: 'Start and end',
                    yi: 'פֿון ווען ביז ווען'))),
          ],
          selected: {_byClock},
          onSelectionChanged: (v) => setState(() => _byClock = v.first),
        ),
      ),
      const SizedBox(height: 10),
      if (!_byClock)
        Align(
            alignment: AlignmentDirectional.centerStart,
            child: _field(_minutes, 'זמן בדקות', 'Minutes', 'צייט אין מינוט'))
      else ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
              key: const ValueKey('journal-from-hour'),
              onPressed: () => _pickClock(isStart: true),
              child: Text(l10n.pick(
                  he: 'משעה ${clock(_clockFrom)}',
                  en: 'From ${clock(_clockFrom)}',
                  yi: 'פֿון ${clock(_clockFrom)}'))),
          OutlinedButton(
              key: const ValueKey('journal-to-hour'),
              onPressed: () => _pickClock(isStart: false),
              child: Text(l10n.pick(
                  he: 'עד שעה ${clock(_clockTo)}',
                  en: 'To ${clock(_clockTo)}',
                  yi: 'ביז ${clock(_clockTo)}'))),
        ]),
        if (nextDay)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(l10n.pick(
                he: 'הסיום אחרי חצות',
                en: 'Ends after midnight',
                yi: 'ענדיקט זיך נאָך חצות')),
          ),
      ],
    ];
  }

  Future<void> _pickClock({required bool isStart}) async {
    final l10n = context.l10n;
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _clockFrom : _clockTo,
      helpText: isStart
          ? l10n.pick(he: 'שעת התחלה', en: 'Start time')
          : l10n.pick(he: 'שעת סיום', en: 'End time'),
      cancelText: l10n.cancel,
      confirmText: l10n.confirm,
      builder: (pickerContext, child) => MediaQuery(
        data:
            MediaQuery.of(pickerContext).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => isStart ? _clockFrom = picked : _clockTo = picked);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(12),
        child: AbsorbPointer(
            absorbing: _saving,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saving) const LinearProgressIndicator(),
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                if (widget.entry == null)
                  DropdownButtonFormField<Project>(
                    initialValue: _project,
                    isExpanded: true,
                    decoration: InputDecoration(
                        labelText:
                            context.l10n.pick(he: 'פרויקט', en: 'Project')),
                    items: [
                      for (final p in widget.projects)
                        DropdownMenuItem(value: p, child: Text(p.name))
                    ],
                    onChanged: (p) => setState(() => _project = p),
                  )
                else
                  Text(_project?.name ??
                      context.l10n.pick(
                          he: 'פרויקט שאינו זמין', en: 'Unavailable project')),
                const SizedBox(height: 10),
                if (_simpleOutput)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (_project?.type.isPaged == true) ...[
                      _field(_from, 'מעמוד', 'From page', 'פון עמוד'),
                      _field(_to, 'עד עמוד', 'Through page', 'ביז עמוד'),
                      _field(_firstLine, 'משורה', 'From line', 'פון שורה'),
                      _field(_lastLine, 'עד שורה', 'Through line', 'ביז שורה'),
                    ] else ...[
                      _field(_amount, 'כמות', 'Quantity', 'צאל'),
                      if (_project?.type == ProjectType.tefillin)
                        SizedBox(
                            width: 180,
                            child: DropdownButtonFormField<String>(
                                initialValue: _mode,
                                items: [
                                  DropdownMenuItem(
                                      value: 'set',
                                      child: Text(context.l10n
                                          .pick(he: 'זוגות', en: 'Sets'))),
                                  DropdownMenuItem(
                                      value: 'head',
                                      child: Text(context.l10n
                                          .pick(he: 'ראש', en: 'Shel Rosh'))),
                                  DropdownMenuItem(
                                      value: 'hand',
                                      child: Text(context.l10n
                                          .pick(he: 'יד', en: 'Shel Yad'))),
                                ],
                                onChanged: (v) =>
                                    setState(() => _mode = v ?? _mode))),
                    ],
                  ])
                else
                  Text(widget.entry?.description ??
                      context.l10n.pick(
                          he: 'בחר פרויקט או פתח טופס מלא',
                          en: 'Choose a project or open the full form')),
                CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _recordTime,
                    title: Text(context.l10n.pick(
                        he: 'כולל זמן כתיבה', en: 'Include writing time')),
                    onChanged: (v) => setState(() => _recordTime = v ?? false)),
                if (_recordTime) ..._timeFields(),
                const SizedBox(height: 8),
                TextField(
                    controller: _notes,
                    minLines: 1,
                    maxLines: 3,
                    decoration: InputDecoration(
                        labelText: context.l10n.pick(he: 'הערות', en: 'Notes'),
                        border: const OutlineInputBorder())),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  FilledButton(
                      onPressed: _project == null && widget.entry == null
                          ? null
                          : _save,
                      child: Text(
                          context.l10n.pick(he: 'שמור שורה', en: 'Save row'))),
                  OutlinedButton(
                      onPressed: () async {
                        try {
                          final minutes = _checkedMinutes();
                          await widget.onFullForm(
                              widget.entry == null && _project != null
                                  ? EntryDraft(
                                      projectId: _project!.id,
                                      entryId: _entryId,
                                      isManual: true,
                                      date: widget.day,
                                      includeTime: _recordTime,
                                      byDuration: !_byClock,
                                      startTime: _clockFrom,
                                      endTime: _clockTo,
                                      worked: Duration(
                                          milliseconds: _recordTime
                                              ? ((minutes ?? 0) * 60000).round()
                                              : 0),
                                      pageFrom: _from.text,
                                      pageTo: _to.text,
                                      lineFrom: _firstLine.text,
                                      lineTo: _lastLine.text,
                                      amount: _amount.text,
                                      tefillinMode: _mode,
                                    )
                                  : null,
                              _notes.text.trim());
                        } catch (error) {
                          if (mounted) setState(() => _error = '$error');
                        }
                      },
                      child: Text(
                          context.l10n.pick(he: 'טופס מלא', en: 'Full form'))),
                  TextButton(
                      onPressed: widget.onClose,
                      child: Text(context.l10n.cancel)),
                ]),
              ],
            )),
      );

  @override
  void dispose() {
    for (final c in [
      _from,
      _to,
      _firstLine,
      _lastLine,
      _amount,
      _minutes,
      _notes
    ]) {
      c.dispose();
    }
    super.dispose();
  }
}
