import 'package:flutter/material.dart';

import 'app_theme.dart';

/// What the card and everything on it is coloured with, by day and by night.
///
/// The night is the same desk with the lamp turned down: the card goes dark,
/// the ink goes light, and what glows is what glowed before.
@immutable
class KodLook {
  /// Multiplied over the card's texture. Null leaves it as it is.
  final Color? tint;

  /// The card where the texture does not reach: under the status bar.
  final Color card;

  /// The light falling on the card: centre, spread, and the dark at the edges.
  final Color light;
  final Color glow;
  final Color edge;

  final Color ink;
  final Color inkMuted;

  /// The edge under ink pressed into the card.
  final Color pressed;

  /// A hollow in the card, a hollow in paper, and the lip of either.
  final Color well;
  final Color paperWell;
  final Color lip;

  /// Paper lying on the card: dialogs, menus, messages, tables.
  final Color paper;
  final Color rule;
  final Color shade;

  /// The channel the ring and the bars lie in.
  final Color channel;

  const KodLook({
    required this.tint,
    required this.card,
    required this.light,
    required this.glow,
    required this.edge,
    required this.ink,
    required this.inkMuted,
    required this.pressed,
    required this.well,
    required this.paperWell,
    required this.lip,
    required this.paper,
    required this.rule,
    required this.shade,
    required this.channel,
  });

  static const KodLook day = KodLook(
    tint: null,
    card: Color(0xFFA8916A),
    light: Color(0x66FFE2A0),
    glow: Color(0x26FFE2A0),
    edge: Color(0x70301E0A),
    ink: Color(0xFF14110C),
    inkMuted: Color(0xFF33291A),
    pressed: Color(0x8CFFF0CD),
    well: Color(0xFF9F8761),
    paperWell: Color(0xFFE2D5B8),
    lip: Color(0x80FFEEC8),
    paper: Color(0xFFF8F0DE),
    rule: Color(0x66301E0A),
    shade: Color(0xB3231404),
    channel: Color(0xFF826A48),
  );

  static const KodLook night = KodLook(
    tint: Color(0xFF54473A),
    card: Color(0xFF34291C),
    light: Color(0x40FFC873),
    glow: Color(0x14FFC873),
    edge: Color(0x99080502),
    ink: Color(0xFFF1E7D3),
    inkMuted: Color(0xFFCFC2A8),
    pressed: Color(0xB3000000),
    well: Color(0xFF241B11),
    paperWell: Color(0xFF2A2015),
    lip: Color(0x26FFE2B0),
    paper: Color(0xFF3B2F21),
    rule: Color(0x4DF1E7D3),
    shade: Color(0xE6000000),
    channel: Color(0xFF1C140B),
  );

  static KodLook of(BuildContext context) =>
      forBrightness(Theme.of(context).brightness);

  static KodLook forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? night : day;

  List<Shadow> get pressedInk =>
      [Shadow(color: pressed, offset: const Offset(0, 1))];
}

/// Lays the card under every screen of [AppTheme.kod], and brings one in over
/// the other with a short fade: two textured cards sliding past one another
/// would look like two apps.
class KodPageTransitions extends PageTransitionsBuilder {
  final Widget Function(Widget child) surface;

  const KodPageTransitions(this.surface);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildTransitions<T>(
          PageRoute<T> route,
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child) =>
      FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: surface(route.isFirst || route.fullscreenDialog
            ? child
            // The home screen and the entry form set their own large type. The
            // screens behind them were drawn for clean paper, and need a size
            // more to be read as easily on the card.
            : Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(
                        MediaQuery.textScalerOf(context).scale(1) * 1.14),
                  ),
                  child: child,
                ),
              )),
      );
}

/// The edge of a field on the card. Its name stands inside, over what was
/// filled in: across the edge it would lie half on paper and half on card.
class KodFieldBorder extends OutlineInputBorder {
  const KodFieldBorder({super.borderSide, super.borderRadius});

  @override
  bool get isOutline => false;

  @override
  KodFieldBorder copyWith(
          {BorderSide? borderSide,
          BorderRadius? borderRadius,
          double? gapPadding}) =>
      KodFieldBorder(
          borderSide: borderSide ?? this.borderSide,
          borderRadius: borderRadius ?? this.borderRadius);

  @override
  KodFieldBorder scale(double t) => KodFieldBorder(
      borderSide: borderSide.scale(t), borderRadius: borderRadius * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is KodFieldBorder
      ? KodFieldBorder(
          borderSide: BorderSide.lerp(a.borderSide, borderSide, t),
          borderRadius: BorderRadius.lerp(a.borderRadius, borderRadius, t)!)
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is KodFieldBorder
      ? KodFieldBorder(
          borderSide: BorderSide.lerp(borderSide, b.borderSide, t),
          borderRadius: BorderRadius.lerp(borderRadius, b.borderRadius, t)!)
      : super.lerpTo(b, t);

  @override
  void paint(Canvas canvas, Rect rect,
          {double? gapStart,
          double gapExtent = 0,
          double gapPercentage = 0,
          TextDirection? textDirection}) =>
      super.paint(canvas, rect, textDirection: textDirection);
}
