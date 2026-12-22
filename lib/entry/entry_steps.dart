part of 'entry_sheet.dart';

/// The questions the entry form asks, in the order they are asked.
enum _Question {
  project,

  /// Mezuza and tefillin: carry on with one that was stopped, or a new one.
  what,

  /// Tefillin: head or hand, which parshiya, which pair.
  side,
  parshiya,
  pair,

  /// Sefer: only when the app does not already know where he left off.
  from,

  /// How far he got.
  until,

  /// Tefillin recorded by words: the last one written.
  word,

  /// Mezuzot, or whole tefillin.
  count,

  /// Whether the last mezuza of them was finished.
  last,

  when,
  howLong,

  /// Everything that was said, on one page, before it is saved.
  check,
}

/// The entry form on the card: one question to a screen.
///
/// Only the asking is here. The answers go into the same fields the ordinary
/// form fills, and are checked, drafted and saved by the same code, so the two
/// cannot come to mean different things.
extension _OneAtATime on _EntrySheetState {
  // --- Which question ------------------------------------------------------

  List<_Question> _questions() {
    final project = _project;
    if (project == null) return const [_Question.project];
    return [
      if (_at == _Question.project) _Question.project,
      ...switch (project.type) {
        ProjectType.sefer || ProjectType.megillah => [
            if (_at == _Question.from || !_startKnown) _Question.from,
            _Question.until,
          ],
        ProjectType.mezuza => [
            if (_stoppedMezuzot(project).isNotEmpty) _Question.what,
            if (_mezuzaIndex != null)
              _Question.until
            else ...[
              _Question.count,
              _Question.last,
            ],
          ],
        ProjectType.tefillin => [
            _Question.what,
            if (_tefillinWords || _tefillinMode == 'parshiya') ...[
              if (_continuing(project) == null) ...[
                _Question.side,
                _Question.parshiya,
                _Question.pair,
              ],
              if (_tefillinWords) _Question.word else _Question.until,
            ] else
              _Question.count,
          ],
      },
      if (widget.isManual) ...[
        _Question.when,
        if (_date != null) _Question.howLong,
      ],
      _Question.check,
    ];
  }

  bool get _startKnown =>
      _pageNumber(_pageCtrl.text) > 0 &&
      (int.tryParse(_lineFromCtrl.text.trim()) ?? 0) > 0;

  /// A form brought back from a draft opens on what it already says.
  _Question _opening(List<_Question> questions) {
    final said = [_lineToCtrl, _amountCtrl]
            .any((field) => field.text.trim().isNotEmpty) ||
        _untilWord != null;
    return widget.initialDraft != null && said && _savedInSheet.isEmpty
        ? _Question.check
        : questions.first;
  }

  void _goTo(_Question question, {bool fromCheck = false}) {
    // Each question is read from its top, wherever the last one was left.
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _refresh(() {
      _at = question;
      _fromCheck = fromCheck;
      _formError = null;
      _said = null;
      _prepare(question);
    });
  }

  /// Gives a question its likely answer, so that most of the time the writer
  /// only has to agree.
  void _prepare(_Question question) {
    final project = _project;
    if (project == null) return;
    if (question == _Question.count && _amountCtrl.text.trim().isEmpty) {
      _amountCtrl.text = _prefilledAmount = '1';
    }
    if (question == _Question.pair && _pairCtrl.text.trim().isEmpty) {
      _pairCtrl.text = '${_nextFreePair(project)}';
    }
    if (question == _Question.until && project.type.isPaged) {
      final from = _pageNumber(_pageCtrl.text);
      final to = _pageNumber(_pageToCtrl.text);
      if (to < from) {
        _pageToCtrl.text = _prefilledPageTo = formatHebrewNumber(from);
      }
      if (to <= from &&
          (int.tryParse(_lineToCtrl.text.trim()) ?? 0) <
              (int.tryParse(_lineFromCtrl.text.trim()) ?? 1)) {
        _lineToCtrl.clear();
      }
    }
    if (question == _Question.when) _wasPrior = _date == null;
    if (question == _Question.from) {
      if (_pageNumber(_pageCtrl.text) < 1) _pageCtrl.text = 'א';
      if ((int.tryParse(_lineFromCtrl.text) ?? 0) < 1) {
        _lineFromCtrl.text = '1';
      }
    }
  }

  void _next() {
    FocusManager.instance.primaryFocus?.unfocus();
    final questions = _questions();
    final here = questions.indexOf(_at!);
    final project = _project;
    if (project == null) return;

    // The rules the save applies, applied as soon as there is enough to apply
    // them to: he hears about a line that cannot be while he is looking at it.
    final written =
        questions.lastIndexWhere((q) => q.index < _Question.when.index);
    if (here == written) {
      if (_outcome(project) case EntryRejected(:final message)) {
        _refresh(() => _formError = context.l10n.businessMessage(message));
        return;
      }
    }
    // Back to the summary once this answer is whole: the last question about
    // the work itself, or one about the time. A day given to work that had none
    // still needs to be asked how long.
    if (_fromCheck &&
        here >= written &&
        !(_at == _Question.when && _wasPrior && _date != null)) {
      _goTo(_Question.check);
      return;
    }
    final next = questions[(here + 1).clamp(0, questions.length - 1)];
    _goTo(next, fromCheck: _fromCheck && next != _Question.check);
  }

  void _back() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_fromCheck) {
      _goTo(_Question.check);
      return;
    }
    final questions = _questions();
    final here = questions.indexOf(_at!);
    if (here <= 0) {
      _close();
    } else {
      _goTo(questions[here - 1]);
    }
  }

  // --- The screen -----------------------------------------------------------

  Widget _oneAtATime(String title) {
    final l10n = context.l10n;
    if (_project != null && !_positionRead) {
      return const Scaffold(body: KodSurface(child: SizedBox.shrink()));
    }
    if (_at == null) {
      _at = _opening(_questions());
      _prepare(_at!);
    }
    final questions = _questions();
    if (!questions.contains(_at)) _at = questions.first;
    final at = _at!;
    final last = at == _Question.check;
    final error = _formError;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _back();
      },
      child: KodSurface(
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final wide = box.maxWidth > 680 * scale;
            final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
            return Scaffold(
              backgroundColor: Colors.transparent,
              bottomNavigationBar: typing
                  ? null
                  : KodActionArea(
                      wide: wide,
                      height: box.maxHeight,
                      rows: last
                          ? [
                              [
                                KodAction(
                                    l10n.pick(
                                        he: 'שמור וסגור', en: 'Save and close'),
                                    KodButtonTone.next,
                                    _saving ? null : _saveAndClose),
                              ],
                              [
                                KodAction(
                                    l10n.pick(
                                        he: 'הוסף עוד', en: 'Add another'),
                                    KodButtonTone.dark,
                                    _saving ? null : _saveAndContinue),
                                KodAction(
                                    l10n.pick(
                                        he: 'חזרה', en: 'Back', yi: 'צוריק'),
                                    KodButtonTone.dark,
                                    _saving ? null : _back),
                              ],
                            ]
                          : [
                              [
                                KodAction(
                                    l10n.pick(
                                        he: 'המשך',
                                        en: 'Continue',
                                        yi: 'ווײַטער'),
                                    KodButtonTone.next,
                                    _answered(at) ? _next : null),
                                KodAction(
                                    l10n.pick(
                                        he: 'חזרה', en: 'Back', yi: 'צוריק'),
                                    KodButtonTone.dark,
                                    _back),
                              ],
                            ],
                    ),
              body: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _top(title, questions, at, wide),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, view) => SingleChildScrollView(
                          controller: _scrollController,
                          child: ConstrainedBox(
                            constraints:
                                BoxConstraints(minHeight: view.maxHeight),
                            child: Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 620),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(18, 4, 18, 6),
                                  child: KeyedSubtree(
                                      key: ValueKey(at), child: _ask(at)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    KodNotePlace(
                      wide: wide,
                      note: error != null
                          ? (text: error, tone: KodNoteTone.error)
                          : _said,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _top(
      String title, List<_Question> questions, _Question at, bool wide) {
    final done = questions.indexOf(at) / (questions.length - 1).clamp(1, 99);
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 48 : 18, 14, wide ? 48 : 18, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  at == _Question.project || _project == null
                      ? title
                      : wide
                          ? '$title · ${_project!.name}'
                          : _project!.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: kodType(17, FontWeight.w600, height: 1.25),
                ),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: _saving ? null : _close,
                child: Text(context.l10n.cancel),
              ),
            ],
          ),
          const SizedBox(height: 10),
          KodTrack(done),
        ],
      ),
    );
  }

  /// Whether the question has an answer to go on with.
  bool _answered(_Question at) => switch (at) {
        _Question.project => _project != null,
        _Question.until => _project!.type == ProjectType.tefillin ||
            (int.tryParse((_project!.type.isPaged
                            ? _lineToCtrl
                            : _partialLineCtrl)
                        .text
                        .trim()) ??
                    0) >
                0,
        _Question.word => _untilWord != null,
        _Question.last => !_stoppedPartWay ||
            (int.tryParse(_partialLineCtrl.text.trim()) ?? 0) > 0,
        _Question.count => (int.tryParse(_amountCtrl.text.trim()) ?? 0) > 0,
        _Question.pair => (int.tryParse(_pairCtrl.text.trim()) ?? 0) > 0,
        _Question.from => _startKnown,
        _ => true,
      };

  Widget _ask(_Question at) {
    final project = _project;
    final l10n = context.l10n;
    if (project == null || at == _Question.project) return _askProject();
    return switch (at) {
      _Question.project => _askProject(),
      _Question.what => project.type == ProjectType.mezuza
          ? _askWhichMezuza(project)
          : _askWhatTefillin(project),
      _Question.side => _page(
          l10n.pick(
              he: 'של ראש או של יד?',
              en: 'Shel Rosh or Shel Yad?',
              yi: 'של ראש אָדער של יד?'),
          [
            for (final (part, he, en) in const [
              ('head', 'תפילין של ראש', 'Tefillin Shel Rosh'),
              ('hand', 'תפילין של יד', 'Tefillin Shel Yad'),
            ])
              _choice(l10n.pick(he: he, en: en), _tefillinPart == part, () {
                if (_tefillinPart != part) {
                  _pairCtrl.clear();
                  _partialLineCtrl.clear();
                }
                _tefillinPart = part;
              }),
          ],
        ),
      _Question.parshiya => _page(
          l10n.pick(
              he: 'איזו פרשייה?', en: 'Which Parashah?', yi: 'וועלכע פּרשה?'),
          [
            for (var i = 1; i <= 4; i++)
              _choice(TefillinUnits.names[i - 1], _tefillinParshiya == i, () {
                if (_tefillinParshiya != i) _pairCtrl.clear();
                _tefillinParshiya = i;
              }),
          ],
        ),
      _Question.pair => _page(
          l10n.pick(
              he: 'באיזה זוג?', en: 'Which set?', yi: 'אין וועלכן פּאָר?'),
          [
            _stepper(
              value: int.tryParse(_pairCtrl.text.trim()) ?? 0,
              field: _pairCtrl,
              onChanged: (n) => _pairCtrl.text = '$n',
              most: 9999,
            ),
          ],
          help: l10n.pick(
              he: 'המספר של הזוג בתוך ההזמנה הזאת.',
              en: 'The number of the set within this order.',
              yi: 'דער נומער פֿונעם פּאָר אין דער באַשטעלונג.'),
        ),
      _Question.from => _askFrom(project),
      _Question.until => switch (project.type) {
          ProjectType.mezuza => _askUntilMezuza(project),
          ProjectType.tefillin => _askUntilParshiya(project),
          _ => _askUntilPage(project),
        },
      _Question.word => _askWord(project),
      _Question.count => _askCount(project),
      _Question.last => _askLast(),
      _Question.when => _askWhen(),
      _Question.howLong => _askHowLong(),
      _Question.check => _summary(project),
    };
  }

  // --- What a question is made of -------------------------------------------

  Widget _page(String question, List<Widget> answers,
          {String? help, Widget? under}) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(question,
                textAlign: TextAlign.center,
                style: kodType(MediaQuery.sizeOf(context).width < 680 ? 28 : 42,
                    FontWeight.w800,
                    height: 1.15)),
          ),
          if (help != null) ...[
            const SizedBox(height: 6),
            Text(help,
                textAlign: TextAlign.center,
                style: kodType(17, FontWeight.w400, height: 1.35)),
          ],
          if (under != null) ...[const SizedBox(height: 8), under],
          SizedBox(height: MediaQuery.sizeOf(context).width < 680 ? 12 : 20),
          for (final (i, answer) in answers.indexed) ...[
            if (i > 0)
              SizedBox(height: MediaQuery.sizeOf(context).width < 680 ? 9 : 10),
            answer,
          ],
        ],
      );

  /// One answer to press. The one already given is pressed in; pressing either
  /// kind goes on to the next question, because there is nothing left to say
  /// here.
  Widget _choice(String label, bool chosen, VoidCallback choose,
      {String? note, bool goOn = true}) {
    void press() {
      _refresh(() {
        choose();
        _formError = null;
      });
      if (goOn) _next();
    }

    final words = Column(
      children: [
        Text(label,
            textAlign: TextAlign.center,
            style: kodType(21, FontWeight.w700, height: 1.25, pressed: chosen)),
        if (note != null)
          Text(note,
              textAlign: TextAlign.center,
              style:
                  kodType(15, FontWeight.w400, height: 1.3, pressed: chosen)),
      ],
    );
    return Semantics(
      selected: chosen,
      child: chosen
          ? Semantics(
              button: true,
              child: InkWell(
                onTap: press,
                borderRadius: BorderRadius.circular(18),
                child: KodWell(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    child: words),
              ),
            )
          : KodButton(
              tone: KodButtonTone.light,
              depth: 6,
              radius: 18,
              onPressed: press,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                child: words,
              ),
            ),
    );
  }

  Widget _small(String label, VoidCallback onPressed, {IconData? icon}) =>
      Center(
        child: icon == null
            ? TextButton(onPressed: onPressed, child: Text(label))
            : TextButton.icon(
                onPressed: onPressed, icon: Icon(icon), label: Text(label)),
      );

  /// A number between two buttons. It can also be typed.
  Widget _stepper({
    required int value,
    required TextEditingController field,
    required ValueChanged<int> onChanged,
    int least = 1,
    int most = 9999,
    bool letters = false,
    String? caption,
  }) {
    Widget step(String sign, String label, int to) => Semantics(
          label: label,
          child: Opacity(
            opacity: to < least || to > most ? .45 : 1,
            child: SizedBox(
              width: 72,
              child: KodButton(
                tone: KodButtonTone.light,
                depth: 6,
                radius: 20,
                onPressed: to < least || to > most
                    ? null
                    : () => _refresh(() {
                          onChanged(to);
                          _formError = null;
                        }),
                child: SizedBox(
                  height: 62,
                  child: Center(
                    child: ExcludeSemantics(
                      child: Text(sign,
                          style: kodType(36, FontWeight.w700,
                              height: 1, pressed: false)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        step('−', context.l10n.pick(he: 'פחות', en: 'Less', yi: 'ווייניקער'),
            value - 1),
        const SizedBox(width: 12),
        Expanded(
          child: KodWell(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(52),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (caption != null) ...[
                    Text(caption, style: kodType(19, FontWeight.w400)),
                    const SizedBox(width: 9),
                  ],
                  Flexible(
                    child: IntrinsicWidth(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 56),
                        child: TextField(
                          controller: field,
                          textAlign: caption == null
                              ? TextAlign.center
                              : TextAlign.start,
                          keyboardType: letters ? null : TextInputType.number,
                          onChanged: (_) => _refresh(() => _formError = null),
                          onSubmitted: (_) => _answered(_at!) ? _next() : null,
                          style: kodType(34, FontWeight.w800, height: 1.15),
                          cursorColor: KodPalette.teal,
                          decoration: const InputDecoration(
                            filled: false,
                            isCollapsed: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        step('+', context.l10n.pick(he: 'יותר', en: 'More', yi: 'מער'),
            value + 1),
      ],
    );
  }

  /// The lines of the page, each a button. The ones this entry covers are lit,
  /// as they are on the ring; the ones before it are already written.
  Widget _lines({
    required int total,
    required int from,
    required int? chosen,
    required ValueChanged<int> onPick,
    bool range = true,
  }) {
    return LayoutBuilder(builder: (context, box) {
      final columns = total <= 7
          ? total
          : box.maxWidth > 480
              ? 14
              : 7;
      const gap = 6.0;
      final cell = ((box.maxWidth - gap * (columns - 1)) / columns)
          .floorToDouble()
          .clamp(20.0, 76.0);
      final height = total <= 7
          ? 62.0
          : MediaQuery.sizeOf(context).height < 790
              ? 38.0
              : 42.0;
      return Wrap(
        alignment: total <= 7 ? WrapAlignment.center : WrapAlignment.start,
        spacing: gap,
        runSpacing: 5,
        children: [
          for (var line = 1; line <= total; line++)
            SizedBox(
              width: cell,
              height: height,
              child: line < from
                  ? Center(
                      child: Opacity(
                        opacity: .45,
                        child:
                            Text('$line', style: kodType(16, FontWeight.w500)),
                      ),
                    )
                  : KodButton(
                      tone: chosen != null &&
                              (range ? line <= chosen : line == chosen)
                          ? KodButtonTone.lit
                          : KodButtonTone.light,
                      depth: 4,
                      radius: 11,
                      onPressed: () => _refresh(() {
                        onPick(line);
                        _formError = null;
                      }),
                      child: Center(
                        child: FittedBox(
                          child: Text('$line',
                              style: kodType(
                                  18,
                                  line == chosen
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                  height: 1,
                                  pressed: false)),
                        ),
                      ),
                    ),
            ),
        ],
      );
    });
  }

  // --- The questions --------------------------------------------------------

  Widget _askProject() {
    final l10n = context.l10n;
    return _page(
      widget.projects.isEmpty
          ? l10n.pick(he: 'אין עדיין פרויקטים', en: 'No projects yet')
          : l10n.pick(
              he: 'באיזה פרויקט כתבת?',
              en: 'Which project did you write?',
              yi: 'אין וועלכן פּראָיעקט האָט איר געשריבן?'),
      [
        for (final p in widget.projects)
          _choice(p.name, p == _project, () {
            if (p != _project) unawaited(_chooseProject(p));
          }, goOn: p == _project),
        const SizedBox(height: 2),
        _small(l10n.pick(he: 'פרויקט חדש', en: 'New project'), _createProject,
            icon: Icons.add),
      ],
    );
  }

  int _pageNumber(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return int.tryParse(trimmed) ?? parseHebrewPageToNumber(trimmed);
  }

  Widget _pageStepper(Project project, TextEditingController field, int value,
          {int least = 1}) =>
      _stepper(
        caption: context.l10n.pick(he: 'עמוד', en: 'Page'),
        value: value,
        field: field,
        least: least,
        most: project.totalPages ?? 9999,
        letters: true,
        onChanged: (n) => field.text = formatHebrewNumber(n),
      );

  Widget _askFrom(Project project) {
    final l10n = context.l10n;
    return _page(
      l10n.pick(
          he: 'מאיפה התחלת?',
          en: 'Where did you start?',
          yi: 'פֿון וואַנען האָט איר אָנגעהויבן?'),
      [
        _pageStepper(project, _pageCtrl, _pageNumber(_pageCtrl.text)),
        _lines(
          total: ProductionCalculator.linesPerPageOf(project),
          from: 1,
          chosen: int.tryParse(_lineFromCtrl.text.trim()),
          range: false,
          onPick: (line) => _lineFromCtrl.text = '$line',
        ),
      ],
      help: l10n.pick(
          he: 'העמוד, והשורה הראשונה שכתבת.',
          en: 'The page, and the first line you wrote.',
          yi: 'דער עמוד, און די ערשטע שורה וואָס איר האָט געשריבן.'),
    );
  }

  Widget _askUntilPage(Project project) {
    final l10n = context.l10n;
    final fromPage = _pageNumber(_pageCtrl.text);
    final fromLine = int.tryParse(_lineFromCtrl.text.trim()) ?? 1;
    final toPage = _pageNumber(_pageToCtrl.text);
    final page = toPage < fromPage ? fromPage : toPage;
    return _page(
      l10n.pick(
          he: 'עד איזו שורה הגעת?',
          en: 'Which line did you reach?',
          yi: 'ביז וועלכער שורה האָט איר דערגרייכט?'),
      [
        _pageStepper(project, _pageToCtrl, page, least: fromPage),
        _lines(
          total: ProductionCalculator.linesPerPageOf(project),
          from: page == fromPage ? fromLine : 1,
          chosen: int.tryParse(_lineToCtrl.text.trim()),
          onPick: (line) => _lineToCtrl.text = '$line',
        ),
      ],
      under: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
                l10n.pick(
                    he: 'מעמוד ${formatHebrewNumber(fromPage)}, שורה $fromLine',
                    en: 'From page ${formatHebrewNumber(fromPage)}, line $fromLine',
                    yi: 'פֿון עמוד ${formatHebrewNumber(fromPage)}, שורה $fromLine'),
                style: kodType(18, FontWeight.w500)),
          ),
          const SizedBox(width: 12),
          _small(l10n.pick(he: 'שינוי', en: 'Change', yi: 'ענדערן'),
              () => _goTo(_Question.from, fromCheck: _fromCheck)),
        ],
      ),
    );
  }

  List<MezuzaSlot> _stoppedMezuzot(Project project) =>
      MezuzaState.slots(project, _history)
          .where((slot) => slot.state == MezuzaSlotState.partial)
          .toList();

  Widget _askWhichMezuza(Project project) {
    final l10n = context.l10n;
    return _page(
      l10n.pick(
          he: 'מה כתבת?',
          en: 'What did you write?',
          yi: 'וואָס האָט איר געשריבן?'),
      [
        for (final slot in _stoppedMezuzot(project))
          _choice(
            l10n.pick(
                he: 'המשך מזוזה ${slot.index}',
                en: 'Continued Mezuzah ${slot.index}',
                yi: 'ווײַטער מזוזה ${slot.index}'),
            _mezuzaIndex == slot.index,
            () {
              if (_mezuzaIndex != slot.index) _partialLineCtrl.text = '22';
              _mezuzaIndex = slot.index;
              _amountCtrl.clear();
              _prefilledAmount = '';
            },
            note: l10n.pick(
                he: 'משורה ${slot.resumeLine}',
                en: 'From line ${slot.resumeLine}'),
          ),
        _choice(
          l10n.pick(he: 'מזוזות חדשות', en: 'New Mezuzot', yi: 'נײַע מזוזות'),
          _mezuzaIndex == null,
          () {
            if (_mezuzaIndex != null) _partialLineCtrl.clear();
            _mezuzaIndex = null;
          },
        ),
      ],
    );
  }

  Widget _askUntilMezuza(Project project) {
    final l10n = context.l10n;
    var resume = 1;
    for (final slot in _stoppedMezuzot(project)) {
      if (slot.index == _mezuzaIndex) resume = slot.resumeLine;
    }
    return _page(
      l10n.pick(
          he: 'עד איזו שורה הגעת?',
          en: 'Which line did you reach?',
          yi: 'ביז וועלכער שורה האָט איר דערגרייכט?'),
      [
        _lines(
          total: ProductionCalculator.linesPerMezuza,
          from: resume,
          chosen: int.tryParse(_partialLineCtrl.text.trim()),
          onPick: (line) => _partialLineCtrl.text = '$line',
        ),
      ],
      help: l10n.pick(
          he: 'מזוזה $_mezuzaIndex, משורה $resume. שורה 22 היא הסוף.',
          en: 'Mezuzah $_mezuzaIndex, from line $resume. Line 22 is the end.',
          yi: 'מזוזה $_mezuzaIndex, פֿון שורה $resume. שורה 22 איז דער סוף.'),
    );
  }

  Widget _askCount(Project project) {
    final l10n = context.l10n;
    final question = project.type == ProjectType.mezuza
        ? l10n.pick(
            he: 'כמה מזוזות כתבת?',
            en: 'How many Mezuzot did you write?',
            yi: 'וויפֿל מזוזות האָט איר געשריבן?')
        : switch (_tefillinMode) {
            'head' => l10n.pick(
                he: 'כמה תפילין של ראש כתבת?',
                en: 'How many Shel Rosh did you write?',
                yi: 'וויפֿל תפילין של ראש האָט איר געשריבן?'),
            'hand' => l10n.pick(
                he: 'כמה תפילין של יד כתבת?',
                en: 'How many Shel Yad did you write?',
                yi: 'וויפֿל תפילין של יד האָט איר געשריבן?'),
            _ => l10n.pick(
                he: 'כמה זוגות תפילין כתבת?',
                en: 'How many Tefillin sets did you write?',
                yi: 'וויפֿל פּאָר תפילין האָט איר געשריבן?'),
          };
    return _page(question, [
      _stepper(
        value: int.tryParse(_amountCtrl.text.trim()) ?? 0,
        field: _amountCtrl,
        onChanged: (n) => _amountCtrl.text = '$n',
      ),
    ]);
  }

  Widget _askLast() {
    final l10n = context.l10n;
    final one = (int.tryParse(_amountCtrl.text.trim()) ?? 1) == 1;
    final partial = int.tryParse(_partialLineCtrl.text.trim());
    final open = _stoppedPartWay || (partial ?? 0) > 0;
    return _page(
      one
          ? l10n.pick(
              he: 'המזוזה נגמרה?',
              en: 'Is the Mezuzah finished?',
              yi: 'איז די מזוזה געענדיקט?')
          : l10n.pick(
              he: 'האחרונה נגמרה?',
              en: 'Is the last one finished?',
              yi: 'איז די לעצטע געענדיקט?'),
      [
        _choice(
            l10n.pick(
                he: 'כן, עד הסוף', en: 'Yes, to the end', yi: 'יאָ, ביזן סוף'),
            !open, () {
          _stoppedPartWay = false;
          _partialLineCtrl.clear();
        }),
        _choice(
            l10n.pick(
                he: 'לא, עצרתי באמצע',
                en: 'No, I stopped part-way',
                yi: 'ניין, איך האָב זיך אָפּגעשטעלט אין מיטן'),
            open,
            () => _stoppedPartWay = true,
            note: open
                ? l10n.pick(
                    he: 'עד איזו שורה?',
                    en: 'Up to which line?',
                    yi: 'ביז וועלכער שורה?')
                : null,
            goOn: false),
        if (open)
          _lines(
            total: ProductionCalculator.linesPerMezuza - 1,
            from: 1,
            chosen: partial,
            onPick: (line) => _partialLineCtrl.text = '$line',
          ),
      ],
    );
  }

  TefillinSlot? _continuing(Project project) {
    for (final slot in TefillinState.continuations(project, _history)) {
      if (_tefillinKey(slot) == _tefillinContinuationKey) return slot;
    }
    return null;
  }

  /// The first pair in which this parshiya can be begun.
  int _nextFreePair(Project project) {
    final side =
        _tefillinPart == 'head' ? TefillinSide.head : TefillinSide.hand;
    final slots = TefillinState.slots(project, _history);
    var most = 0;
    for (final slot in slots) {
      if (slot.pair > most) most = slot.pair;
    }
    for (var pair = 1; pair <= most; pair++) {
      final slot = slots.firstWhere(
          (s) =>
              s.pair == pair &&
              s.side == side &&
              s.parshiya == _tefillinParshiya,
          orElse: () => TefillinSlot(
              pair: pair, side: side, parshiya: _tefillinParshiya));
      if (slot.state == SlotState.empty &&
          TefillinState.canWrite(slot, slots)) {
        return pair;
      }
    }
    return most + 1;
  }

  Widget _askWhatTefillin(Project project) {
    final l10n = context.l10n;
    final continuing = _continuing(project);

    String where(TefillinSlot slot) => l10n.pick(
          he: '${slot.side == TefillinSide.head ? 'ראש' : 'יד'}, זוג ${slot.pair}${slot.wordBoundary != null ? ', אחרי מילה ${slot.wordBoundary}' : _tefillinWords ? '' : ', משורה ${slot.linesWritten + 1}'}',
          en: '${slot.side == TefillinSide.head ? 'Shel Rosh' : 'Shel Yad'}, set ${slot.pair}${slot.wordBoundary != null ? ', after word ${slot.wordBoundary}' : _tefillinWords ? '' : ', from line ${slot.linesWritten + 1}'}',
          yi: '${slot.side == TefillinSide.head ? 'ראש' : 'יד'}, פּאָר ${slot.pair}${slot.wordBoundary != null ? ', נאָך וואָרט ${slot.wordBoundary}' : _tefillinWords ? '' : ', פֿון שורה ${slot.linesWritten + 1}'}',
        );

    void fresh(String mode) {
      if (_continuing(project) != null) {
        _pairCtrl.clear();
        _partialLineCtrl.clear();
      }
      _clearTefillinContinuation();
      _tefillinMode = mode;
    }

    Widget kind(String mode) => _choice(
        switch (mode) {
          'set' => l10n.pick(
              he: 'זוג שלם', en: 'A complete set', yi: 'אַ גאַנץ פּאָר'),
          'head' =>
            l10n.pick(he: 'רק של ראש', en: 'Shel Rosh only', yi: 'נאָר של ראש'),
          'hand' =>
            l10n.pick(he: 'רק של יד', en: 'Shel Yad only', yi: 'נאָר של יד'),
          _ => l10n.pick(
              he: 'פרשייה אחת', en: 'A single Parashah', yi: 'איין פּרשה'),
        },
        continuing == null &&
            (_tefillinMode == mode || (_tefillinWords && mode == 'parshiya')),
        () => fresh(mode));
    Widget pair(Widget a, Widget b) => Row(children: [
          Expanded(child: a),
          const SizedBox(width: 11),
          Expanded(child: b),
        ]);

    // Those stopped in the middle come first; the rest are the next parshiya
    // of a set, and there can be one for every set of the order.
    final all = TefillinState.continuations(project, _history);
    final open = [
      ...all.where((slot) => slot.state == SlotState.partial),
      ...all.where((slot) => slot.state != SlotState.partial),
    ];
    const few = 2;
    final shown = _allOpen || open.length <= few + 1
        ? open
        : [
            ...open.take(few),
            // The one already chosen is never the one left out.
            if (continuing != null &&
                !open.take(few).any(
                    (slot) => _tefillinKey(slot) == _tefillinKey(continuing)))
              continuing,
          ];

    return _page(
      l10n.pick(
          he: 'מה כתבת?',
          en: 'What did you write?',
          yi: 'וואָס האָט איר געשריבן?'),
      [
        for (final slot in shown)
          _choice(
            l10n.pick(
                he: 'המשך ${slot.parshiyaName}',
                en: 'Continued ${slot.parshiyaName}',
                yi: 'ווײַטער ${slot.parshiyaName}'),
            continuing != null &&
                _tefillinKey(slot) == _tefillinKey(continuing),
            () => _selectTefillinContinuation(slot),
            note: where(slot),
          ),
        if (shown.length < open.length)
          _small(
              l10n.pick(
                  he: 'עוד ${open.length - shown.length} להמשך',
                  en: '${open.length - shown.length} more to continue',
                  yi: 'נאָך ${open.length - shown.length} צום ווײַטערשרײַבן'),
              () => _refresh(() => _allOpen = true)),
        if (!_tefillinWords) ...[
          pair(kind('set'), kind('parshiya')),
          pair(kind('head'), kind('hand')),
        ] else
          kind('parshiya'),
        KodWell(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
                l10n.pick(
                    he: 'הזנה לפי המילה האחרונה',
                    en: 'Record the last completed word'),
                style: kodType(17, FontWeight.w500)),
            value: _tefillinWords,
            onChanged: _wordSlot(project)?.wordBoundary != null
                ? null
                : (v) => _refresh(() {
                      _tefillinWords = v;
                      _untilWord = null;
                      _baselineWord = null;
                      if (v) _tefillinMode = 'parshiya';
                    }),
          ),
        ),
      ],
    );
  }

  Widget _askUntilParshiya(Project project) {
    final l10n = context.l10n;
    final head = _tefillinPart == 'head';
    final total =
        TefillinUnits.linesIn(head ? TefillinSide.head : TefillinSide.hand);
    final continuing = _continuing(project) ?? _wordSlot(project);
    final from = (continuing?.linesWritten ?? 0) + 1;
    // Left blank, a new parshiya is a whole one; that is how it has always
    // been stored, so the last line is kept as the blank it means.
    final typed = int.tryParse(_partialLineCtrl.text.trim()) ?? 0;
    return _page(
      l10n.pick(
          he: 'עד איזו שורה הגעת?',
          en: 'Which line did you reach?',
          yi: 'ביז וועלכער שורה האָט איר דערגרייכט?'),
      [
        _lines(
          total: total,
          from: from.clamp(1, total),
          chosen: typed > 0 ? typed : total,
          onPick: (line) =>
              _partialLineCtrl.text = line == total && from == 1 ? '' : '$line',
        ),
      ],
      help: l10n.pick(
        he: '${TefillinUnits.names[_tefillinParshiya - 1]} של ${head ? 'ראש' : 'יד'}, זוג ${_pairCtrl.text}. שורה $total היא הסוף.',
        en: '${TefillinUnits.names[_tefillinParshiya - 1]}, ${head ? 'Shel Rosh' : 'Shel Yad'}, set ${_pairCtrl.text}. Line $total is the end.',
        yi: '${TefillinUnits.names[_tefillinParshiya - 1]} של ${head ? 'ראש' : 'יד'}, פּאָר ${_pairCtrl.text}. שורה $total איז דער סוף.',
      ),
    );
  }

  Widget _askWord(Project project) {
    final l10n = context.l10n;
    final text = TefillinText.of(_tefillinParshiya);
    final saved = _wordSlot(project)?.wordBoundary;
    return _page(
      l10n.pick(
          he: 'מה המילה האחרונה שכתבת?',
          en: 'What was the last word you wrote?',
          yi: 'וואָס איז דאָס לעצטע וואָרט וואָס איר האָט געשריבן?'),
      [
        if (_untilWord case final until?)
          KodWell(
            child: Text(
                l10n.pick(
                    he: 'עד מילה $until: ${text.wordAt(until)}',
                    en: 'Through word $until: ${text.wordAt(until)}'),
                textAlign: TextAlign.center,
                style: kodType(24, FontWeight.w800)),
          ),
        KodButton(
          tone: KodButtonTone.light,
          depth: 6,
          radius: 18,
          onPressed: _saving ? null : () => _chooseLastWord(project),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
            child: Text(
                l10n.pick(
                    he: 'פתח פרשייה וסמן מילה',
                    en: 'Open Parashah and select word'),
                textAlign: TextAlign.center,
                style: kodType(21, FontWeight.w700, pressed: false)),
          ),
        ),
        DropdownButtonFormField<StamScript>(
          initialValue: _tefillinScript,
          key: ValueKey('script-${_tefillinScript.id}'),
          decoration: InputDecoration(
              labelText: l10n.pick(he: 'כתב לפרשייה', en: 'Parashah script')),
          items: [
            for (final s in StamScript.values)
              DropdownMenuItem(value: s, child: Text(s.label)),
          ],
          onChanged: (v) => _refresh(() => _tefillinScript = v!),
        ),
      ],
      help: saved == null
          ? null
          : l10n.pick(
              he: 'מילה אחרונה שנשמרה: ${text.wordAt(saved)} ($saved)',
              en: 'Last saved word: ${text.wordAt(saved)} ($saved)'),
    );
  }

  Widget _askWhen() {
    final l10n = context.l10n;
    final today = DateLogic.effectiveDate(DateTime.now(), widget.dayStart);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    bool same(DateTime? a, DateTime b) =>
        a != null && a.year == b.year && a.month == b.month && a.day == b.day;
    final date = _date;
    final other = date != null && !same(date, today) && !same(date, yesterday);
    String say(DateTime day) => formatDisplayDate(day, widget.useGregorianDates,
        english: l10n.isEnglish);

    return _page(
      l10n.pick(
          he: 'מתי כתבת?',
          en: 'When did you write?',
          yi: 'ווען האָט איר געשריבן?'),
      [
        _choice(l10n.pick(he: 'היום', en: 'Today', yi: 'הײַנט'),
            same(date, today), () => _date = today,
            note: say(today)),
        _choice(l10n.pick(he: 'אתמול', en: 'Yesterday', yi: 'נעכטן'),
            same(date, yesterday), () => _date = yesterday,
            note: say(yesterday)),
        _choice(
          l10n.pick(he: 'יום אחר', en: 'Another day', yi: 'אַן אַנדער טאָג'),
          other,
          () => unawaited(_pickOtherDay()),
          note: other ? say(date) : null,
          goOn: false,
        ),
        _choice(l10n.priorWriting, date == null, () => _setPriorWriting(true),
            note: l10n.priorWritingHelp),
      ],
    );
  }

  Future<void> _pickOtherDay() async {
    final picked = await showHebrewDatePicker(context,
        initialDate: _date ?? DateTime.now());
    if (picked == null || !mounted) return;
    _refresh(() => _date = picked);
    _next();
  }

  Widget _askHowLong() {
    final l10n = context.l10n;
    final english = l10n.isEnglish;
    final common = [
      (30, l10n.pick(he: 'חצי שעה', en: '30 minutes', yi: 'אַ האַלבע שעה')),
      (60, l10n.pick(he: 'שעה', en: '1 hour', yi: 'אַ שעה')),
      (90, l10n.pick(he: 'שעה וחצי', en: '1½ hours', yi: 'אָנדערהאַלבן שעה')),
      (120, l10n.pick(he: 'שעתיים', en: '2 hours', yi: 'צוויי שעה')),
      (180, l10n.pick(he: '3 שעות', en: '3 hours', yi: '3 שעה')),
      (240, l10n.pick(he: '4 שעות', en: '4 hours', yi: '4 שעה')),
    ];

    Widget way(String label, bool chosen, VoidCallback choose) => Expanded(
          child: chosen
              ? KodWell(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
                  child: Text(label,
                      textAlign: TextAlign.center,
                      style: kodType(15, FontWeight.w800, height: 1.2)),
                )
              : KodButton(
                  tone: KodButtonTone.light,
                  depth: 4,
                  radius: 16,
                  onPressed: () => _refresh(choose),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                    child: Text(label,
                        textAlign: TextAlign.center,
                        style: kodType(15, FontWeight.w600,
                            height: 1.2, pressed: false)),
                  ),
                ),
        );
    Widget clock(bool isStart, String label) => Expanded(
          child: KodButton(
            tone: KodButtonTone.light,
            depth: 6,
            radius: 18,
            onPressed: () =>
                _pickClockTime(isStart: isStart, setInner: _refresh),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              child: Column(children: [
                Text(label,
                    textAlign: TextAlign.center,
                    style: kodType(15, FontWeight.w500, pressed: false)),
                Text(_clockText(isStart ? _startTime : _endTime),
                    style: kodType(34, FontWeight.w800,
                        height: 1.2, pressed: false)),
              ]),
            ),
          ),
        );

    return _page(
      l10n.pick(
          he: 'כמה זמן כתבת?',
          en: 'How long did you write?',
          yi: 'ווי לאַנג האָט איר געשריבן?'),
      [
        if (_includeTime && _byDuration) ...[
          Row(
            children: [
              _nudge(
                  '−', l10n.pick(he: 'פחות', en: 'Less', yi: 'ווייניקער'), -5),
              const SizedBox(width: 12),
              Expanded(
                child: KodWell(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(formatSpanLong(_worked, english: english),
                        style: kodType(28, FontWeight.w800)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _nudge('+', l10n.pick(he: 'יותר', en: 'More', yi: 'מער'), 5),
            ],
          ),
          for (final row in [common.take(3), common.skip(3)])
            Row(
              children: [
                for (final (i, (minutes, label)) in row.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: KodButton(
                      tone: _worked.inMinutes == minutes
                          ? KodButtonTone.lit
                          : KodButtonTone.light,
                      depth: 5,
                      radius: 16,
                      onPressed: () =>
                          _refresh(() => _worked = Duration(minutes: minutes)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 11),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(label,
                              style:
                                  kodType(18, FontWeight.w700, pressed: false)),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
        ] else if (_includeTime) ...[
          Row(children: [
            clock(true, l10n.pick(he: 'שעת התחלה', en: 'Start time')),
            const SizedBox(width: 12),
            clock(
                false,
                _clockEndsNextDay
                    ? l10n.pick(
                        he: 'שעת סיום (למחרת)', en: 'End time (next day)')
                    : l10n.pick(he: 'שעת סיום', en: 'End time')),
          ]),
          Text(_whenNote(),
              textAlign: TextAlign.center, style: kodType(18, FontWeight.w600)),
        ] else
          Text(
              l10n.pick(
                  he: 'הכתיבה תירשם בלי זמן, ולא תיכנס לממוצעים.',
                  en: 'The writing is recorded without a time, and is left out of the averages.',
                  yi: 'דאָס שרײַבן ווערט פֿאַרשריבן אָן אַ צײַט, און גייט נישט אַרײַן אין די דורכשניטן.'),
              textAlign: TextAlign.center,
              style: kodType(19, FontWeight.w500, height: 1.4)),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            way(l10n.pick(he: 'משך', en: 'Duration'),
                _includeTime && _byDuration, () {
              _includeTime = true;
              _byDuration = true;
            }),
            const SizedBox(width: 8),
            way(l10n.pick(he: 'משעה עד שעה', en: 'Start and end time'),
                _includeTime && !_byDuration, () {
              _includeTime = true;
              _byDuration = false;
            }),
            const SizedBox(width: 8),
            way(l10n.pick(he: 'בלי זמן', en: 'No time', yi: 'אָן צײַט'),
                !_includeTime, () => _includeTime = false),
          ],
        ),
      ],
    );
  }

  Widget _nudge(String sign, String label, int minutes) {
    final to = _worked + Duration(minutes: minutes);
    final can =
        to >= const Duration(minutes: 5) && to < const Duration(hours: 24);
    return Semantics(
      label: label,
      child: SizedBox(
        width: 72,
        child: KodButton(
          tone: KodButtonTone.light,
          depth: 6,
          radius: 20,
          onPressed: can ? () => _refresh(() => _worked = to) : null,
          child: SizedBox(
            height: 56,
            child: Center(
              child: ExcludeSemantics(
                child: Text(sign,
                    style: kodType(36, FontWeight.w700,
                        height: 1, pressed: false)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Before it is saved ---------------------------------------------------

  String _whatWasWritten(Project project) => switch (_outcome(project)) {
        EntryRejected(:final message) => context.l10n.businessMessage(message),
        EntryBuilt(:final sessions) => sessions.length <= 2
            ? sessions
                .map((s) => context.l10n.businessMessage(s.description))
                .join('\n')
            : '${context.l10n.businessMessage(sessions.first.description)}\n'
                '…\n${context.l10n.businessMessage(sessions.last.description)}',
      };

  Widget _summary(Project project) {
    final l10n = context.l10n;
    final questions = _questions();
    final written = questions
        .where((q) => q.index < _Question.when.index && q != _Question.project)
        .toList();
    // Kinds of work that begin with a choice go back to the choice; a page
    // goes straight to the line, which is what is usually wrong.
    final reopen = project.type.isPaged ? _Question.until : written.first;

    Widget fact(String label, String value, VoidCallback? onTap) {
      final words = Row(
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(86),
            child: Text(label,
                style: kodType(15, FontWeight.w400,
                    height: 1.2, pressed: onTap == null)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(value,
                style: kodType(19, FontWeight.w700,
                    height: 1.25, pressed: onTap == null)),
          ),
          if (onTap != null) const Icon(Icons.edit_outlined, size: 20),
        ],
      );
      return onTap == null
          ? KodWell(child: words)
          : KodButton(
              tone: KodButtonTone.light,
              depth: 5,
              radius: 18,
              onPressed: onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: words,
              ),
            );
    }

    final reading = widget.initialDraft?.readingCorrection ?? Duration.zero;
    final conditions = _conditions.error() != null
        ? l10n.pick(
            he: 'יש לבדוק', en: 'Needs checking', yi: 'דאַרף אַ קאָנטראָל')
        : l10n.pick(he: 'רשות', en: 'Optional', yi: 'נישט קיין מוז');

    return _page(
      l10n.pick(he: 'לשמור?', en: 'Save this?', yi: 'אָפּהיטן?'),
      [
        fact(l10n.pick(he: 'הפרויקט', en: 'Project'), project.name,
            () => _goTo(_Question.project, fromCheck: true)),
        fact(l10n.pick(he: 'מה נכתב', en: 'What was written'),
            _whatWasWritten(project), () => _goTo(reopen, fromCheck: true)),
        if (widget.isManual) ...[
          fact(
              l10n.pick(he: 'מתי', en: 'When'),
              _date == null
                  ? l10n.priorWriting
                  : formatDisplayDate(_date!, widget.useGregorianDates,
                      english: l10n.isEnglish),
              () => _goTo(_Question.when, fromCheck: true)),
          if (_date != null)
            fact(
                l10n.pick(he: 'זמן כתיבה', en: 'Writing time'),
                !_includeTime
                    ? l10n.pick(he: 'בלי זמן', en: 'No time', yi: 'אָן צײַט')
                    : _byDuration
                        ? formatSpanLong(_worked, english: l10n.isEnglish)
                        : '${_clockText(_startTime)}–${_clockText(_endTime)}'
                            '${_clockEndsNextDay ? l10n.pick(he: " (למחרת)", en: " (next day)") : ""}',
                () => _goTo(_Question.howLong, fromCheck: true)),
        ] else
          fact(
              l10n.pick(he: 'זמן כתיבה', en: 'Writing time'),
              _sittingTimeUsed
                  ? l10n.pick(
                      he: "זמן הישיבה כבר נרשם ברשומה הקודמת",
                      en:
                          "The session time was already assigned to the previous record")
                  : reading > Duration.zero
                      ? WorkTimeBreakdown(widget.measuredTime, reading,
                              widget.initialDraft!.sittingBreak)
                          .label(english: l10n.isEnglish)
                      : l10n.pick(
                          he: "נמדדו ${formatClock(widget.measuredTime)}",
                          en: "Measured ${formatClock(widget.measuredTime)}"),
              null),
        fact(l10n.pick(he: 'תנאי הישיבה', en: 'Session conditions'), conditions,
            _editConditions),
      ],
    );
  }

  Future<void> _editConditions() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
            context.l10n.pick(he: 'תנאי הישיבה', en: 'Session conditions')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
              child: WritingConditionsFields(controller: _conditions)),
        ),
        actions: [
          SoferConfirmButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.l10n.confirm),
          ),
        ],
      ),
    );
    if (mounted) _refresh(() => _formError = null);
  }
}
