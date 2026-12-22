import 'package:flutter/material.dart';

import '../format.dart';
import '../logic/timer_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/kod_surface.dart';
import '../l10n/app_localizations.dart';

/// The timer as a small always-on-top window, for writing at a desk.
///
/// A sofer at a computer wants the clock visible and everything else out of the
/// way, so on Windows the whole app shrinks to this. It needs nothing from the
/// home screen but the clock and four things to do with it, which is why it can
/// stand on its own — it was seventy lines in the middle of a screen it has
/// nothing else to do with.
///
/// It used to be exempt from the themes on the argument that a control surface
/// wants contrast rather than character. That reasoning does not survive
/// contact with the thing: a writer who chose parchment and shrank the window
/// got a deep purple box on his desk, belonging to no app he recognised. The
/// palettes are already built for reading at length, so each of them has a
/// paper and an ink that carry across a desk perfectly well — and the one that
/// does not want a bright box in the corner is exactly the writer who chose
/// the night theme.
class FloatingTimerWindow extends StatelessWidget {
  final TimerController clock;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onStop;
  final VoidCallback onLap;
  final VoidCallback onRestore;
  final bool lineSaving;
  final String lineActionTooltip;
  final Duration? lineElapsed;
  final bool showReadingCorrection;
  final VoidCallback? onReadingCorrection;

  const FloatingTimerWindow({
    super.key,
    required this.clock,
    required this.onStart,
    required this.onPause,
    required this.onStop,
    required this.onLap,
    required this.onRestore,
    this.lineSaving = false,
    this.lineActionTooltip = "סיום שורה",
    this.lineElapsed,
    this.showReadingCorrection = false,
    this.onReadingCorrection,
  });

  Widget _button({
    required VoidCallback? onPressed,
    required IconData icon,
    required String tooltip,
    required Color background,
    required Color foreground,
  }) =>
      IconButton.filled(
        onPressed: onPressed,
        icon: Icon(icon),
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
        ),
      );

  /// The same small window on the card: the next step is the wide turquoise
  /// button, and the others stand under it with their names on them.
  Widget _onCard(BuildContext context) {
    final l10n = context.l10n;
    final writing = !clock.isPaused && !clock.isReadingCorrection;

    Widget press(String label, String tooltip, KodButtonTone tone,
            VoidCallback? onPressed,
            {bool main = false}) =>
        Tooltip(
          message: tooltip,
          child: KodButton(
            tone: tone,
            depth: main ? 6 : 4,
            radius: main ? 18 : 14,
            onPressed: onPressed,
            child: SizedBox(
              height: main ? 44 : 34,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        style: TextStyle(
                          fontFamily: 'Heebo',
                          fontSize: main ? 21 : 15,
                          fontWeight: FontWeight.w800,
                        )),
                  ),
                ),
              ),
            ),
          ),
        );
    Widget time(String label, String value) => Expanded(
          child: KodWell(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
            child: Column(children: [
              FittedBox(
                child: Text(value,
                    style: const TextStyle(
                        fontFamily: 'Heebo',
                        fontSize: 25,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()])),
              ),
              Text(label,
                  style: const TextStyle(fontFamily: 'Heebo', fontSize: 13)),
            ]),
          ),
        );
    final pause = l10n.pick(he: "הפסקה", en: "Break");
    final resume = l10n.pick(he: "המשך", en: "Resume");
    final finish = l10n.pick(he: "סיום", en: "Finish");
    final restore = l10n.pick(he: "החזר חלון", en: "Restore window");

    return KodSurface(
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(spacing: 8, children: [
                  time(l10n.pick(he: 'זמן השורה', en: 'Line time'),
                      formatClock(lineElapsed ?? clock.sinceLastLap)),
                  time(l10n.pick(he: 'זמן עבודה', en: 'Working time'),
                      formatClock(clock.elapsed)),
                ]),
                const SizedBox(height: 10),
                if (clock.isPaused)
                  press(resume, resume, KodButtonTone.next,
                      lineSaving ? null : onStart, main: true)
                else if (writing)
                  press(lineActionTooltip, lineActionTooltip,
                      KodButtonTone.next, lineSaving ? null : onLap, main: true)
                else
                  press(
                      l10n.pick(he: 'חזרה לכתיבה', en: 'Back to writing'),
                      formatClock(clock.readingCorrectionElapsed),
                      KodButtonTone.next,
                      lineSaving ? null : onReadingCorrection,
                      main: true),
                const SizedBox(height: 9),
                Row(spacing: 8, children: [
                  if (!clock.isPaused)
                    Expanded(
                        child: press(pause, pause, KodButtonTone.dark,
                            lineSaving ? null : onPause)),
                  Expanded(
                      child: press(finish, finish, KodButtonTone.dark, onStop)),
                  Expanded(
                      child: press(
                          restore, restore, KodButtonTone.light, onRestore)),
                ]),
                if (showReadingCorrection && writing) ...[
                  const SizedBox(height: 9),
                  press(
                      l10n.pick(
                          he:
                              'קריאה / תיקון · ${formatClock(clock.readingCorrectionElapsed)}',
                          en:
                              'Reading / correction · ${formatClock(clock.readingCorrectionElapsed)}'),
                      l10n.pick(
                          he: 'קריאה / תיקון', en: 'Reading / correction'),
                      KodButtonTone.light,
                      lineSaving ? null : onReadingCorrection),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    if (t.blocks) return _onCard(context);

    return Material(
      color: t.paper,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _FloatingClock(
                    label:
                        context.l10n.pick(he: 'זמן עבודה', en: 'Working time'),
                    value: formatClock(clock.elapsed),
                  ),
                  Container(
                    width: 1,
                    height: 46,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: t.rule,
                  ),
                  _FloatingClock(
                    label: context.l10n.pick(he: 'זמן השורה', en: 'Line time'),
                    value: formatClock(lineElapsed ?? clock.sinceLastLap),
                  ),
                ],
              ),
              if (showReadingCorrection)
                TextButton.icon(
                  onPressed:
                      clock.isPaused || lineSaving ? null : onReadingCorrection,
                  icon: Icon(clock.isReadingCorrection
                      ? Icons.play_arrow
                      : Icons.menu_book_outlined),
                  label: Text(context.l10n.pick(
                      he: '${clock.isReadingCorrection ? "חזרה לכתיבה" : "קריאה / תיקון"} · ${formatClock(clock.readingCorrectionElapsed)}',
                      en: '${clock.isReadingCorrection ? "Back to writing" : "Reading / correction"} · ${formatClock(clock.readingCorrectionElapsed)}')),
                ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  _button(
                    onPressed: lineSaving
                        ? null
                        : clock.isPaused
                            ? onStart
                            : onPause,
                    icon: clock.isPaused ? Icons.play_arrow : Icons.pause,
                    tooltip: clock.isPaused
                        ? context.l10n.pick(he: "המשך", en: "Resume")
                        : context.l10n.pick(he: "הפסקה", en: "Break"),
                    background: t.caution,
                    foreground: t.paper,
                  ),
                  _button(
                    // The main screen queues stop behind a line checkpoint;
                    // keeping this enabled prevents a quick second tap from
                    // disappearing in the floating window too.
                    onPressed: onStop,
                    icon: Icons.stop,
                    tooltip: context.l10n.pick(he: "סיום", en: "Finish"),
                    background: t.danger,
                    foreground: t.paper,
                  ),
                  // Marking a line finished means nothing during a break: the
                  // time it would report is time nobody was writing.
                  if (!clock.isPaused && !clock.isReadingCorrection)
                    _button(
                      onPressed: lineSaving ? null : onLap,
                      icon: Icons.flag,
                      tooltip: lineActionTooltip,
                      background: t.accent,
                      foreground: t.paper,
                    ),
                  _button(
                    onPressed: onRestore,
                    icon: Icons.open_in_full,
                    tooltip: context.l10n
                        .pick(he: "החזר חלון", en: "Restore window"),
                    // The way out, not an action on the sitting — drawn as part
                    // of the surface rather than as a fourth coloured button.
                    background: t.rule,
                    foreground: t.ink,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingClock extends StatelessWidget {
  final String label;
  final String value;

  const _FloatingClock({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: t.inkMuted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: t.ink,
                fontFamily: t.numeralFamily,
                fontSize: 28,
                fontWeight: FontWeight.w300,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
