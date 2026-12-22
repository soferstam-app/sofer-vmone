import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/kod_look.dart';

/// The materials of [AppTheme.kod], taken from the institute's logo: kraft
/// card lit from above, things pressed into it, and buttons standing on it.

/// The card itself, with the warm light falling on it.
class KodSurface extends StatelessWidget {
  final Widget child;

  const KodSurface({super.key, required this.child});

  static Widget wrap(Widget child) => KodSurface(child: child);

  @override
  Widget build(BuildContext context) {
    // Every route lays the card once; a screen that lays it itself, to stand
    // without a route, does not lay it twice.
    if (context.getInheritedWidgetOfExactType<_CardIsLaid>() != null) {
      return child;
    }
    final look = KodLook.of(context);
    return _CardIsLaid(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // On a layer of its own: the clock above it repaints every second
          // and the card never changes.
          RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: look.card,
                image: DecorationImage(
                  image: const AssetImage('assets/textures/kraft.jpg'),
                  repeat: ImageRepeat.repeat,
                  colorFilter: look.tint == null
                      ? null
                      : ColorFilter.mode(look.tint!, BlendMode.multiply),
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(.32, -.2),
                    radius: 1.25,
                    colors: [
                      look.light,
                      look.glow,
                      look.edge.withValues(alpha: 0),
                      look.edge,
                    ],
                    stops: const [0, .32, .6, 1],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _CardIsLaid extends InheritedWidget {
  const _CardIsLaid({required super.child});

  @override
  bool updateShouldNotify(_CardIsLaid old) => false;
}

/// A sheet of paper lying on the card, for what is read closely: tables, long
/// text, forms.
class KodPaper extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  const KodPaper(
      {super.key,
      required this.child,
      this.padding = EdgeInsets.zero,
      this.radius = 18});

  @override
  Widget build(BuildContext context) {
    final look = KodLook.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.paper,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
              color: look.shade.withValues(alpha: .38),
              blurRadius: 14,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A hollow in the card, where a figure is read.
class KodWell extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Filled with ink rather than left as card, for a figure that is overdue.
  final bool filled;

  /// Pressed into paper rather than into the card, so lighter.
  final bool onPaper;

  const KodWell({
    super.key,
    required this.child,
    this.filled = false,
    this.onPaper = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _WellPainter(filled, onPaper, KodLook.of(context)),
        child: Padding(padding: padding, child: child),
      );
}

class _WellPainter extends CustomPainter {
  final bool filled;
  final bool onPaper;

  final KodLook look;

  const _WellPainter(this.filled, this.onPaper, this.look);

  @override
  void paint(Canvas canvas, Size size) {
    final shape =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18));
    canvas.drawRRect(
        shape.shift(const Offset(0, 1.4)), Paint()..color = look.lip);
    canvas.drawRRect(
        shape,
        Paint()
          ..color = filled
              ? KodPalette.quill
              : onPaper
                  ? look.paperWell
                  : look.well
          ..isAntiAlias = true);
    _innerShade(canvas, shape,
        offset: const Offset(0, 4),
        blur: 4,
        color: Color(onPaper ? 0x4D2D1B08 : 0x852D1B08));
  }

  @override
  bool shouldRepaint(_WellPainter old) =>
      old.filled != filled || old.onPaper != onPaper || old.look != look;
}

/// Shades the inside edge of [shape]: the shape minus itself moved by
/// [offset], blurred and kept inside.
void _innerShade(Canvas canvas, RRect shape,
    {required Offset offset, required double blur, required Color color}) {
  canvas.save();
  canvas.clipRRect(shape);
  canvas.drawPath(
    Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(shape.outerRect.inflate(40))
      ..addRRect(shape.shift(offset)),
    Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
  );
  canvas.restore();
}

/// What a button is made of.
enum KodButtonTone {
  /// The next step. Nothing else in the app is this colour.
  next(Color(0xFF6BF3E6), Color(0xFF17B3A6), Color(0xFF0B6F67),
      Color(0xFF05302C)),

  /// Any other act.
  dark(Color(0xFF4A3B27), Color(0xFF1F180F), Color(0xFF0A0704),
      Color(0xFFF6ECD6)),

  /// A line that has been written: the light of the ring.
  lit(Color(0xFFFFF0BC), Color(0xFFFFC94B), Color(0xFFB97C10),
      Color(0xFF3A2600)),

  /// Takes something away for good.
  danger(Color(0xFFD9603F), Color(0xFF9C2C17), Color(0xFF56160A),
      Color(0xFFFFF3E6)),

  /// A way to another screen, or out of this one.
  light(Color(0xFFFFFBF0), Color(0xFFEBDCBD), Color(0xFF8C7550),
      Color(0xFF1A140C));

  final Color top;
  final Color bottom;
  final Color side;
  final Color ink;
  const KodButtonTone(this.top, this.bottom, this.side, this.ink);

  /// The same button with the lamp turned down. What stands out by being pale
  /// by day stands out by being raised at night.
  ({Color top, Color bottom, Color side, Color ink}) at(Brightness brightness) {
    if (brightness == Brightness.light) {
      return (top: top, bottom: bottom, side: side, ink: ink);
    }
    return switch (this) {
      next => (
          top: const Color(0xFF35C9BB),
          bottom: const Color(0xFF0E8479),
          side: const Color(0xFF064A44),
          ink: const Color(0xFF02211E)
        ),
      dark => (
          top: const Color(0xFF2B2116),
          bottom: const Color(0xFF130E08),
          side: const Color(0xFF000000),
          ink: const Color(0xFFE6DAC2)
        ),
      light => (
          top: const Color(0xFF6A563D),
          bottom: const Color(0xFF4A3B28),
          side: const Color(0xFF1B130A),
          ink: const Color(0xFFF6ECD8)
        ),
      lit => (
          top: const Color(0xFFFFDD7E),
          bottom: const Color(0xFFDDA02A),
          side: const Color(0xFF7D4E05),
          ink: const Color(0xFF2B1B00)
        ),
      danger => (
          top: const Color(0xFFBD4B2D),
          bottom: const Color(0xFF7C1F0E),
          side: const Color(0xFF3C0E05),
          ink: const Color(0xFFFFEEDF)
        ),
    };
  }
}

/// A button with a body: it stands on the card, goes down under the finger and
/// comes back up.
class KodButton extends StatefulWidget {
  final Widget child;
  final KodButtonTone tone;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final double radius;

  /// How far it stands above the card, and so how far it travels.
  final double depth;

  const KodButton({
    super.key,
    required this.child,
    required this.tone,
    required this.onPressed,
    this.onLongPress,
    this.radius = 28,
    this.depth = 9,
  });

  @override
  State<KodButton> createState() => _KodButtonState();
}

class _KodButtonState extends State<KodButton> {
  bool _held = false;
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onPressed != null,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onPressed,
            onLongPress: widget.onLongPress,
            onHighlightChanged: (value) => setState(() => _held = value),
            onFocusChange: (value) => setState(() => _focused = value),
            onHover: (value) => setState(() => _hovered = value),
            splashFactory: NoSplash.splashFactory,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            borderRadius: BorderRadius.circular(widget.radius),
            child: KodFace(
              tone: widget.tone,
              radius: widget.radius,
              depth: widget.depth,
              pressed: _held,
              focused: _focused,
              hovered: _hovered,
              child: widget.child,
            ),
          ),
        ),
      );
}

/// The body of a button, told from outside whether it is being pressed.
class KodFace extends StatefulWidget {
  final Widget? child;
  final KodButtonTone tone;
  final double radius;
  final double depth;
  final bool pressed;
  final bool focused;
  final bool hovered;
  final bool enabled;

  const KodFace({
    super.key,
    required this.child,
    required this.tone,
    this.radius = 28,
    this.depth = 9,
    this.pressed = false,
    this.focused = false,
    this.hovered = false,
    this.enabled = true,
  });

  /// Gives Material's own buttons the same body, so that a button in a dialog
  /// is made of what the buttons on the home screen are made of.
  static ButtonLayerBuilder layer(KodButtonTone tone,
          {double depth = 4, double radius = 24}) =>
      (context, states, child) => KodFace(
            tone: tone,
            depth: depth,
            radius: radius,
            pressed: states.contains(WidgetState.pressed),
            focused: states.contains(WidgetState.focused),
            hovered: states.contains(WidgetState.hovered),
            enabled: !states.contains(WidgetState.disabled),
            child: child,
          );

  @override
  State<KodFace> createState() => _KodFaceState();
}

class _KodFaceState extends State<KodFace> with SingleTickerProviderStateMixin {
  // Down at once, up a little slower, the way a spring returns it.
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 55),
    reverseDuration: const Duration(milliseconds: 170),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && !widget.pressed) {
        _press.reverse();
      }
    });

  @override
  void didUpdateWidget(KodFace old) {
    super.didUpdateWidget(old);
    if (widget.pressed == old.pressed) return;
    if (widget.pressed) {
      _press.forward();
    } else if (_press.isCompleted) {
      _press.reverse();
    }
    // Let go before it reached the bottom: it finishes going down first, so
    // even the quickest tap is seen to have landed.
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final ink = widget.tone.at(brightness).ink;
    final face = AnimatedBuilder(
      animation: _press,
      builder: (context, child) {
        final down = Curves.easeOut.transform(_press.value) * widget.depth * .8;
        return CustomPaint(
          painter: _ButtonPainter(
            tone: widget.tone,
            brightness: brightness,
            radius: widget.radius,
            depth: widget.depth,
            down: down,
            focused: widget.focused,
            hovered: widget.hovered,
          ),
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.depth),
            child: Transform.translate(offset: Offset(0, down), child: child),
          ),
        );
      },
      child: widget.child == null
          ? null
          : DefaultTextStyle.merge(
              style: TextStyle(color: ink, shadows: const []),
              child: IconTheme.merge(
                  data: IconThemeData(color: ink), child: widget.child!),
            ),
    );
    return widget.enabled ? face : Opacity(opacity: .5, child: face);
  }
}

class _ButtonPainter extends CustomPainter {
  final KodButtonTone tone;
  final Brightness brightness;
  final double radius;
  final double depth;
  final double down;
  final bool focused;
  final bool hovered;

  const _ButtonPainter({
    required this.tone,
    required this.brightness,
    required this.radius,
    required this.depth,
    required this.down,
    required this.focused,
    required this.hovered,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final night = brightness == Brightness.dark;
    final colors = tone.at(brightness);
    final body = Size(size.width, size.height - depth);
    final corner = Radius.circular(math.min(radius, body.height / 2));
    final base = RRect.fromRectAndRadius(Offset(0, depth) & body, corner);
    final face = RRect.fromRectAndRadius(Offset(0, down) & body, corner);
    final up = 1 - down / depth;

    // The shadow draws in as the button goes down to meet it.
    canvas.drawRRect(
        base.shift(Offset(0, depth * (.5 + 1.3 * up))),
        Paint()
          ..color = const Color(0xFF231404).withValues(alpha: .26 + .16 * up)
          ..maskFilter =
              MaskFilter.blur(BlurStyle.normal, depth * (.5 + 1.1 * up)));
    canvas.drawRRect(
        base.shift(const Offset(0, 2)),
        Paint()
          ..color = const Color(0x801E1204)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));

    // Its side, from the card up to the face.
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(0, down, size.width, size.height), corner),
        Paint()..color = colors.side);

    final top =
        hovered ? Color.lerp(colors.top, Colors.white, .18)! : colors.top;
    canvas.drawRRect(
        face,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              top,
              Color.lerp(top, colors.bottom, .62)!,
              colors.bottom,
            ],
            stops: const [0, .55, 1],
          ).createShader(face.outerRect));
    _innerShade(canvas, face,
        offset: Offset(0, -depth * .45),
        blur: depth * .55,
        color: colors.side.withValues(alpha: .42));
    _innerShade(canvas, face,
        offset: Offset(0, depth * .28),
        blur: 1.2,
        color: Colors.white.withValues(
            alpha: (tone == KodButtonTone.dark
                    ? (night ? .16 : .3)
                    : night
                        ? .26
                        : .75) *
                up));
    if (down > 0) {
      _innerShade(canvas, face,
          offset: Offset(0, down * .7),
          blur: 5,
          color: Colors.black.withValues(alpha: .3 * (1 - up)));
    }
    if (focused) {
      canvas.drawRRect(
          face.deflate(3),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = night || tone == KodButtonTone.dark
                ? KodPalette.glow
                : KodPalette.quill);
    }
  }

  @override
  bool shouldRepaint(_ButtonPainter old) =>
      old.down != down ||
      old.focused != focused ||
      old.hovered != hovered ||
      old.tone != tone ||
      old.brightness != brightness ||
      old.radius != radius ||
      old.depth != depth;
}

/// The logo's ring of light. It fills from the top, right to left, and closes
/// when the page is done.
class KodRing extends StatelessWidget {
  /// 0 to 1.
  final double value;
  final double size;
  final Widget child;

  const KodRing(
      {super.key,
      required this.value,
      required this.size,
      required this.child});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, shown, child) => CustomPaint(
              painter: _RingPainter(shown, KodLook.of(context)), child: child),
          child: Padding(
            padding: EdgeInsets.all(size * .085),
            child: Center(child: child),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final double value;
  final KodLook look;

  const _RingPainter(this.value, this.look);

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * .025;
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - width * 1.4;
    Paint stroke(Color color, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = color
      ..strokeWidth = w;

    // The channel it lies in, with light on its lower lip.
    canvas.drawCircle(
        center + const Offset(0, 1.6), radius, stroke(look.lip, width * 1.7));
    canvas.drawCircle(center, radius, stroke(look.channel, width * 1.7));
    canvas.drawCircle(center - Offset(0, width * .25), radius,
        stroke(const Color(0x40301C06), width * .7));

    if (value <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    void light(Paint paint) => value >= 1
        ? canvas.drawCircle(center, radius, paint)
        : canvas.drawArc(
            rect, -math.pi / 2, -2 * math.pi * value, false, paint);
    light(stroke(const Color(0xB3FFC93C), width * 3.4)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 1.7));
    light(stroke(const Color(0xFFFFD35C), width * 1.15));
    light(stroke(const Color(0xFFFFEFA6), width * .8));
    light(stroke(const Color(0xFFFFFCEB), width * .3));
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.look != look;
}

/// What a passing message is about.
enum KodNoteTone {
  /// Something was done.
  done(Color(0xFF17B3A6)),

  /// The day's target was reached: the light of the ring.
  reached(Color(0xFFFFC93C)),

  /// A remark, or something not understood.
  remark(Color(0xFF8C7550)),

  /// Refused, and why.
  refused(Color(0xFFD9820F)),

  /// Something went wrong.
  error(Color(0xFFB3301A));

  final Color light;
  const KodNoteTone(this.light);
}

typedef KodNoteText = ({String text, KodNoteTone tone});

/// A slip of paper lying on the card, with a small lamp that says what kind of
/// message it is. Flat, so that it is not taken for a button.
class KodNote extends StatelessWidget {
  final KodNoteText note;

  const KodNote(this.note, {super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: KodLook.of(context).paper,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x59231404),
                  blurRadius: 12,
                  offset: Offset(0, 5)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: KodNoteLine(note),
          ),
        ),
      );
}

/// The lamp and the words, without the paper.
class KodNoteLine extends StatelessWidget {
  final KodNoteText note;

  const KodNoteLine(this.note, {super.key});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: note.tone.light,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                    color: note.tone.light.withValues(alpha: .7),
                    blurRadius: 8,
                    offset: const Offset(0, 1)),
              ],
            ),
          ),
          const SizedBox(width: 11),
          Flexible(
            child: Text(
              note.text,
              style: TextStyle(
                fontFamily: 'Heebo',
                fontSize: 17,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: KodLook.of(context).ink,
              ),
            ),
          ),
        ],
      );
}

/// The entry of a list the writer is on. A hollow in blocks, a frame elsewhere.
class KodHere extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double border;

  const KodHere(
      {super.key, required this.child, required this.padding, this.border = 1});

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    return t.blocks
        ? KodWell(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            onPaper: true,
            child: child)
        : Container(
            padding: padding,
            decoration: BoxDecoration(
                border: Border.all(color: t.accent, width: border)),
            child: child,
          );
  }
}

/// An entry of a list that is there to be picked. A button in blocks, a ruled
/// row elsewhere.
class KodPick extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;

  const KodPick({super.key, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    if (t.blocks) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: KodButton(
          tone: KodButtonTone.light,
          depth: 4,
          radius: 16,
          onPressed: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: child,
          ),
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.rule)),
        ),
        child: child,
      ),
    );
  }
}
