import 'package:flutter/material.dart';

import '../theme/kod_look.dart';
import 'kod_surface.dart';

/// What every full screen of [AppTheme.kod] is laid out with: its lettering,
/// the row of buttons along the bottom, and the place above them where it
/// speaks.

TextStyle kodType(double size, FontWeight weight,
        {Color? color, double? height, bool pressed = true}) =>
    TextStyle(
      fontFamily: 'Heebo',
      fontSize: size,
      fontWeight: weight,
      height: height,
      color: color,
      // A clock whose digits change width makes the whole figure tremble.
      fontFeatures: const [FontFeature.tabularFigures()],
      // Pressed ink takes its edge from the theme, as its colour is taken.
      shadows: pressed ? null : const [],
    );

/// Where the screen speaks: kept free above the buttons, so that nothing it
/// says lies over anything else.
class KodNotePlace extends StatelessWidget {
  final KodNoteText? note;
  final bool wide;

  const KodNotePlace({super.key, required this.note, required this.wide});

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 48 : 18, 5, wide ? 48 : 18, 9),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 38),
        child: Center(
          heightFactor: 1,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: note == null
                ? const SizedBox.shrink()
                : KodNote(note, key: ValueKey(note)),
          ),
        ),
      ),
    );
  }
}

class KodAction {
  final String label;
  final String? note;
  final KodButtonTone tone;
  final VoidCallback? onPressed;

  const KodAction(this.label, this.tone, this.onPressed, {this.note});

  bool get isNext => tone == KodButtonTone.next;
}

/// The buttons, always along the bottom, the next step always first.
class KodActionArea extends StatelessWidget {
  final List<List<KodAction>> rows;
  final bool wide;
  final double height;

  const KodActionArea(
      {super.key,
      required this.rows,
      required this.wide,
      required this.height});

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).bottom;
    if (wide) {
      return Padding(
        // The space underneath is for the shadow.
        padding: EdgeInsets.fromLTRB(48, 0, 48, 34 + safe),
        child: SizedBox(
          height: (height * .19).clamp(76, 150).toDouble(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, action)
                  in rows.expand((row) => row).toList().indexed) ...[
                if (i > 0) const SizedBox(width: 24),
                Expanded(
                    flex: action.isNext ? 26 : 10,
                    child: KodPress(action, wide: true)),
              ],
            ],
          ),
        ),
      );
    }
    final first = (height * .145).clamp(68, 128).toDouble();
    final other = (height * .085).clamp(50, 78).toDouble();
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 4, 18, 22 + safe),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            SizedBox(
              height: i == 0 ? first : other,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (j, action) in row.indexed) ...[
                    if (j > 0) const SizedBox(width: 14),
                    Expanded(
                        flex: action.isNext ? 5 : 2,
                        child: KodPress(action, wide: false)),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class KodPress extends StatelessWidget {
  final KodAction action;
  final bool wide;

  const KodPress(this.action, {super.key, required this.wide});

  @override
  Widget build(BuildContext context) {
    final size = action.isNext ? (wide ? 50.0 : 36.0) : (wide ? 27.0 : 21.0);
    return KodButton(
      tone: action.tone,
      onPressed: action.onPressed,
      radius: wide ? 32 : 26,
      depth: action.isNext ? (wide ? 11 : 9) : (wide ? 9 : 7),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(action.label,
                    style: kodType(size, FontWeight.w800,
                        height: 1.15, pressed: false)),
                if (action.note case final note?)
                  Text(note,
                      style: kodType(wide ? 16 : 14, FontWeight.w400,
                          pressed: false)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How far along something is: the ring's light, laid out straight.
class KodTrack extends StatelessWidget {
  /// 0 to 1.
  final double value;

  const KodTrack(this.value, {super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, shown, _) => Container(
          height: 11,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: KodLook.of(context).channel,
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(
                  color: KodLook.of(context).lip, offset: const Offset(0, 1.4)),
            ],
          ),
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: shown < .02 ? .02 : shown,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFFFEFA6),
                borderRadius: BorderRadius.circular(3),
                boxShadow: const [
                  BoxShadow(color: Color(0xCCFFC93C), blurRadius: 9),
                ],
              ),
              child: const SizedBox(height: 5, width: double.infinity),
            ),
          ),
        ),
      );
}
