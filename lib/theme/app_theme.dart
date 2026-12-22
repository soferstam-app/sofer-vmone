import 'package:flutter/material.dart';

import '../widgets/kod_surface.dart';
import 'kod_look.dart';

/// The looks the app ships with.
///
/// A theme is only ever colour, type and line weight. What arranges the
/// information is [AppLayout], and there are deliberately fewer of those than
/// there are themes — see the note on [AppLayout].
enum AppTheme {
  /// Material, as the app has always looked.
  modern,

  /// Parchment and ink: warm paper, hairline rules, one oxide red.
  klaf,

  /// The same language after dark: warm charcoal, brass.
  layla,

  /// The institute's logo as a place to work: kraft card, warm light, a ring
  /// that fills line by line, and buttons that go down when pressed.
  kod;

  String get label => switch (this) {
        AppTheme.modern => 'מודרני',
        AppTheme.klaf => 'קלף',
        AppTheme.layla => 'לילה',
        AppTheme.kod => 'קוד הסופר',
      };

  String get description => switch (this) {
        AppTheme.modern => 'כרטיסים, צבע, מוד כהה לפי המערכת',
        AppTheme.klaf => 'נייר חם, קווי שרטוט, בלי כרטיסים',
        AppTheme.layla => 'פחם ופליז, לכתיבה בלילה',
        AppTheme.kod => 'קרטון, אור וטבעת זוהרת, וכפתורים שנלחצים',
      };

  static AppTheme fromName(String? name) => AppTheme.values
      .firstWhere((t) => t.name == name, orElse: () => AppTheme.modern);
}

/// How a screen arranges its information.
///
/// There are two, not three, and that is the point. A theme costs one table of
/// colours; a layout costs a widget tree per screen, and every feature added
/// later has to be built once per layout. [AppTheme.klaf] and [AppTheme.layla]
/// are the same design language at two light levels, so they share
/// [AppLayout.rules] — which keeps the ongoing cost of a third look at almost
/// nothing.
enum AppLayout {
  /// Raised cards on a tinted page, filled progress bars, chips.
  cards,

  /// No cards and no shadows. Hairline rules separate content the way ruling
  /// separates the columns of a page.
  rules,
}

/// Everything the two layouts need that Material's own theme does not carry.
@immutable
class SoferTokens extends ThemeExtension<SoferTokens> {
  final AppLayout layout;

  /// Page background.
  final Color paper;

  /// A raised surface in [AppLayout.cards]; the same as [paper] in
  /// [AppLayout.rules], which has no raised surfaces at all.
  final Color panel;

  /// Hairline between rows inside one area.
  final Color rule;

  /// Heavier line between areas.
  final Color ruleStrong;

  final Color ink;
  final Color inkMuted;
  final Color inkFaint;

  /// The single accent. It marks three things and nothing else: the timer is
  /// running, the hourly rate, and what has been completed.
  final Color accent;

  /// Destructive and error states.
  ///
  /// A separate token rather than plain red, because in the parchment theme the
  /// accent is itself an oxide red — a delete button in the same hue would read
  /// as decoration instead of as a warning.
  final Color danger;

  /// A figure that is better than expected: profit, a goal met.
  final Color positive;

  /// Something that needs attention but is not an error — a missing setting, an
  /// estimate resting on an assumption.
  final Color caution;

  /// Numbers and titles.
  final String numeralFamily;

  /// Labels and controls.
  final String labelFamily;

  final double panelRadius;

  /// Whether the home screen is built from solid blocks of colour, each block
  /// being one action. Every other screen follows [layout].
  final bool blocks;

  const SoferTokens({
    required this.layout,
    required this.paper,
    required this.panel,
    required this.rule,
    required this.ruleStrong,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.accent,
    required this.danger,
    required this.positive,
    required this.caution,
    required this.numeralFamily,
    required this.labelFamily,
    required this.panelRadius,
    this.blocks = false,
  });

  /// What has been written, wherever writing is drawn as filled cells: on the
  /// card it is lit, like the ring.
  Color get written => blocks ? const Color(0xFFF0B83A) : accent;

  /// The serif is heavy enough as it is; the sans on the card is not.
  FontWeight? get numeralWeight => blocks ? FontWeight.w700 : null;
  Color get onWritten => blocks ? const Color(0xFF2B1B00) : paper;

  bool get isRules => layout == AppLayout.rules;
  bool get isCards => layout == AppLayout.cards;

  /// Reads the tokens for the current theme. Safe to call from any widget below
  /// the app's [MaterialApp].
  static SoferTokens of(BuildContext context) =>
      Theme.of(context).extension<SoferTokens>() ?? _fallback;

  static const SoferTokens _fallback = SoferTokens(
    layout: AppLayout.cards,
    paper: Color(0xFFFDF7FF),
    panel: Colors.white,
    rule: Color(0xFFE0DAE6),
    ruleStrong: Color(0xFFBDB4C6),
    ink: Color(0xFF1D1B20),
    inkMuted: Color(0xFF625B71),
    inkFaint: Color(0xFF938F99),
    accent: Colors.deepPurple,
    danger: Color(0xFFB3261E),
    positive: Color(0xFF2E6B4F),
    caution: Color(0xFF8A5300),
    numeralFamily: 'Heebo',
    labelFamily: 'Heebo',
    panelRadius: 12,
  );

  @override
  SoferTokens copyWith({
    AppLayout? layout,
    Color? paper,
    Color? panel,
    Color? rule,
    Color? ruleStrong,
    Color? ink,
    Color? inkMuted,
    Color? inkFaint,
    Color? accent,
    Color? danger,
    Color? positive,
    Color? caution,
    String? numeralFamily,
    String? labelFamily,
    double? panelRadius,
    bool? blocks,
  }) =>
      SoferTokens(
        layout: layout ?? this.layout,
        paper: paper ?? this.paper,
        panel: panel ?? this.panel,
        rule: rule ?? this.rule,
        ruleStrong: ruleStrong ?? this.ruleStrong,
        ink: ink ?? this.ink,
        inkMuted: inkMuted ?? this.inkMuted,
        inkFaint: inkFaint ?? this.inkFaint,
        accent: accent ?? this.accent,
        danger: danger ?? this.danger,
        positive: positive ?? this.positive,
        caution: caution ?? this.caution,
        numeralFamily: numeralFamily ?? this.numeralFamily,
        labelFamily: labelFamily ?? this.labelFamily,
        panelRadius: panelRadius ?? this.panelRadius,
        blocks: blocks ?? this.blocks,
      );

  @override
  SoferTokens lerp(ThemeExtension<SoferTokens>? other, double t) {
    if (other is! SoferTokens) return this;
    return SoferTokens(
      // Layout and fonts cannot be interpolated — they snap at the halfway
      // point so a theme change never renders a half-built tree.
      layout: t < 0.5 ? layout : other.layout,
      numeralFamily: t < 0.5 ? numeralFamily : other.numeralFamily,
      labelFamily: t < 0.5 ? labelFamily : other.labelFamily,
      panelRadius: t < 0.5 ? panelRadius : other.panelRadius,
      blocks: t < 0.5 ? blocks : other.blocks,
      paper: Color.lerp(paper, other.paper, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      rule: Color.lerp(rule, other.rule, t)!,
      ruleStrong: Color.lerp(ruleStrong, other.ruleStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      inkFaint: Color.lerp(inkFaint, other.inkFaint, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      positive: Color.lerp(positive, other.positive, t)!,
      caution: Color.lerp(caution, other.caution, t)!,
    );
  }
}

/// The colours of the institute's logo, as its website uses them.
///
/// Each has one job in the app. [teal] is always the next step and nothing
/// else is ever that colour; [quill] ends or leaves; [kraft] says where the
/// writer is; [cream] is for reading.
class KodPalette {
  const KodPalette._();

  static const Color kraft = Color(0xFFA38D64);
  static const Color cream = Color(0xFFECE4D3);

  /// Paper lying on the card: dialogs, menus and messages.
  static const Color slip = Color(0xFFF8F0DE);
  static const Color creamDeep = Color(0xFFE3D8C2);
  static const Color quill = Color(0xFF14110C);
  static const Color teal = Color(0xFF0C5753);
  static const Color glow = Color(0xFF2FE0D0);
  static const Color onDark = Color(0xFFF3EEE3);
}

/// Builds the [ThemeData] for each look.
class AppThemeBuilder {
  const AppThemeBuilder._();

  static const String _serif = 'FrankRuhlLibre';
  static const String _sans = 'Heebo';

  static ThemeData build(AppTheme theme,
          {Brightness system = Brightness.light}) =>
      switch (theme) {
        AppTheme.modern => _modern(system),
        AppTheme.klaf => _klaf(),
        AppTheme.layla => _layla(),
        AppTheme.kod => _kodParts(_kod(system), KodLook.forBrightness(system)),
      };

  // --- Modern: Material, unchanged in character, now with a dark mode. ---

  static ThemeData _modern(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.deepPurple,
      brightness: brightness,
    );
    final dark = brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: _sans,
      scaffoldBackgroundColor: dark ? scheme.surface : const Color(0xFFFDF7FF),
      extensions: [
        SoferTokens(
          layout: AppLayout.cards,
          paper: dark ? scheme.surface : const Color(0xFFFDF7FF),
          panel: dark ? scheme.surfaceContainerHigh : Colors.white,
          rule: scheme.outlineVariant,
          ruleStrong: scheme.outline,
          ink: scheme.onSurface,
          inkMuted: scheme.onSurfaceVariant,
          inkFaint: scheme.outline,
          accent: scheme.primary,
          danger: scheme.error,
          positive: dark ? const Color(0xFF7FC4A0) : const Color(0xFF2E6B4F),
          caution: dark ? const Color(0xFFE0B65C) : const Color(0xFF8A5300),
          numeralFamily: _sans,
          labelFamily: _sans,
          panelRadius: 12,
        ),
      ],
    );
  }

  // --- Klaf: parchment and ink. ---

  static const Color _kPaper = Color(0xFFF2EADB);
  static const Color _kRule = Color(0xFFCFBFA3);
  static const Color _kInk = Color(0xFF241C12);
  static const Color _kMuted = Color(0xFF6E5B44);
  static const Color _kFaint = Color(0xFFA08E72);
  static const Color _kAccent = Color(0xFF8C2E1F);

  static ThemeData _klaf() => _ruled(
        brightness: Brightness.light,
        paper: _kPaper,
        rule: _kRule,
        ruleStrong: _kInk,
        ink: _kInk,
        inkMuted: _kMuted,
        inkFaint: _kFaint,
        accent: _kAccent,
        danger: const Color(0xFF7A1E10),
        positive: const Color(0xFF3E6B4A),
        caution: const Color(0xFF9C5A16),
      );

  // --- Layla: the same language after dark. ---

  static const Color _nPaper = Color(0xFF14130E);
  static const Color _nRule = Color(0xFF2E2B21);
  static const Color _nRuleStrong = Color(0xFF4A4636);
  static const Color _nInk = Color(0xFFEDE6D6);
  static const Color _nMuted = Color(0xFF8C8471);
  static const Color _nFaint = Color(0xFF5E5849);
  static const Color _nAccent = Color(0xFFC99B3F);

  static ThemeData _layla() => _ruled(
        brightness: Brightness.dark,
        paper: _nPaper,
        rule: _nRule,
        ruleStrong: _nRuleStrong,
        ink: _nInk,
        inkMuted: _nMuted,
        inkFaint: _nFaint,
        accent: _nAccent,
        danger: const Color(0xFFD4643C),
        positive: const Color(0xFF8FB08A),
        caution: const Color(0xFFD9B36A),
      );

  // --- Kod: the institute's website, as an app. ---

  static ThemeData _kod(Brightness brightness) {
    final look = KodLook.forBrightness(brightness);
    final night = brightness == Brightness.dark;
    return _ruled(
      brightness: brightness,
      paper: look.paper,
      rule: look.rule,
      ruleStrong: look.ink.withValues(alpha: .6),
      ink: look.ink,
      inkMuted: look.inkMuted,
      inkFaint: look.inkMuted,
      accent: night ? const Color(0xFF63E3D6) : const Color(0xFF053F3B),
      danger: night ? const Color(0xFFFF9A80) : const Color(0xFF6E1509),
      positive: night ? const Color(0xFF9ADBA9) : const Color(0xFF0F4526),
      caution: night ? const Color(0xFFFFCB6B) : const Color(0xFF5B3300),
      blocks: true,
    );
  }

  /// The parts of Material that stand on the card rather than lie in it. A
  /// dialog or a menu opened from the home screen is then made of the same
  /// things the home screen is made of.
  static ThemeData _kodParts(ThemeData base, KodLook look) {
    final brightness = base.brightness;
    final night = brightness == Brightness.dark;
    final shade = look.shade;
    // Material's own label styles stand alone, and a style that inherits
    // cannot be blended with one that does not when the look is changed.
    const label = TextStyle(
        inherit: false,
        textBaseline: TextBaseline.alphabetic,
        fontFamily: _sans,
        fontSize: 16,
        fontWeight: FontWeight.w700);
    ButtonStyle button(KodButtonTone tone) => ButtonStyle(
          backgroundBuilder: KodFace.layer(tone),
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          foregroundColor: WidgetStatePropertyAll(tone.at(brightness).ink),
          iconColor: WidgetStatePropertyAll(tone.at(brightness).ink),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          elevation: const WidgetStatePropertyAll(0),
          side: const WidgetStatePropertyAll(BorderSide.none),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          minimumSize: const WidgetStatePropertyAll(Size(64, 46)),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 20, vertical: 9)),
          textStyle: const WidgetStatePropertyAll(label),
        );
    KodFieldBorder field(Color color, double width) => KodFieldBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    final paper = look.paper;
    final rounded =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(26));

    return base.copyWith(
      elevatedButtonTheme:
          ElevatedButtonThemeData(style: button(KodButtonTone.next)),
      filledButtonTheme:
          FilledButtonThemeData(style: button(KodButtonTone.next)),
      outlinedButtonTheme:
          OutlinedButtonThemeData(style: button(KodButtonTone.light)),
      textButtonTheme: TextButtonThemeData(style: button(KodButtonTone.light)),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        elevation: 18,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 600),
        shadowColor: shade,
        barrierColor: Color(night ? 0xB3000000 : 0x99301E0A),
        shape: rounded,
        titleTextStyle: TextStyle(
            fontFamily: _sans,
            fontWeight: FontWeight.w800,
            fontSize: 24,
            color: look.ink),
        contentTextStyle: TextStyle(
            fontFamily: _sans, fontSize: 17, height: 1.4, color: look.ink),
        actionsPadding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: paper,
        modalBackgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        elevation: 18,
        modalElevation: 18,
        shadowColor: shade,
        modalBarrierColor: Color(night ? 0xB3000000 : 0x99301E0A),
        // As wide as the screen, up to a comfortable measure: a sheet with two
        // words in it is still a sheet, not a slip.
        constraints: const BoxConstraints(minWidth: 640, maxWidth: 640),
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: shade,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: TextStyle(fontFamily: _sans, fontSize: 17, color: look.ink),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: paper,
        contentTextStyle:
            TextStyle(fontFamily: _sans, fontSize: 17, color: look.ink),
        behavior: SnackBarBehavior.floating,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
            color: KodPalette.quill, borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
            fontFamily: _sans, fontSize: 14, color: KodPalette.onDark),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: KodButtonTone.light.at(brightness).top,
        elevation: 3,
        pressElevation: 0,
        shadowColor: shade,
        side: BorderSide(color: look.rule),
        shape: const StadiumBorder(),
        selectedColor: const Color(0xFFFFC94B),
        checkmarkColor: const Color(0xFF3A2600),
        color: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? const Color(0xFFFFC94B)
                : KodButtonTone.light.at(brightness).top),
        secondaryLabelStyle: label.copyWith(color: const Color(0xFF3A2600)),
        labelStyle: label.copyWith(
          color: WidgetStateColor.resolveWith((s) =>
              s.contains(WidgetState.selected)
                  ? const Color(0xFF3A2600)
                  : look.ink),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: look.paperWell,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
        labelStyle: TextStyle(fontFamily: _sans, color: look.inkMuted),
        border: field(look.rule, 1.2),
        enabledBorder: field(look.rule, 1.2),
        disabledBorder: field(look.rule, .6),
        focusedBorder: field(night ? KodPalette.glow : KodPalette.teal, 2.4),
        errorBorder: field(base.colorScheme.error, 1.6),
        focusedErrorBorder: field(base.colorScheme.error, 2.4),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Color(0xFFFFFBF0)),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? const Color(0xFF17A497)
                : look.channel),
        trackOutlineColor: const WidgetStatePropertyAll(Color(0x66301E0A)),
      ),
      // The card runs under every screen, so a screen has no ground of its own.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: paper,
      pageTransitionsTheme: PageTransitionsTheme(builders: {
        for (final platform in TargetPlatform.values)
          platform: const KodPageTransitions(KodSurface.wrap),
      }),
      textTheme: base.textTheme
          .apply(fontFamily: _sans, bodyColor: look.ink, displayColor: look.ink)
          .copyWith(
            // What text on the card inherits: its colour, and the edge that makes
            // it look pressed into it.
            bodyMedium: base.textTheme.bodyMedium!.copyWith(
                fontFamily: _sans,
                // Thin strokes drown in the grain of the card.
                fontWeight: FontWeight.w500,
                color: look.ink,
                shadows: look.pressedInk),
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: look.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 68,
        titleSpacing: 12,
        actionsPadding: const EdgeInsetsDirectional.only(end: 14),
        titleTextStyle: TextStyle(
            fontFamily: _sans,
            fontWeight: FontWeight.w800,
            fontSize: 25,
            color: look.ink,
            shadows: look.pressedInk),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          backgroundBuilder:
              KodFace.layer(KodButtonTone.light, depth: 3, radius: 14),
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          iconColor: WidgetStatePropertyAll(look.ink),
          foregroundColor: WidgetStatePropertyAll(look.ink),
          minimumSize: const WidgetStatePropertyAll(Size(42, 42)),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(7)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: KodButtonTone.next.at(brightness).bottom,
        foregroundColor: KodButtonTone.next.at(brightness).ink,
        elevation: 10,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      cardTheme: CardThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
        elevation: 5,
        shadowColor: shade,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      listTileTheme: ListTileThemeData(
        textColor: look.ink,
        iconColor: look.ink,
        titleTextStyle: base.textTheme.bodyLarge!.copyWith(
            fontFamily: _sans,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: look.ink),
        subtitleTextStyle: base.textTheme.bodyMedium!
            .copyWith(fontFamily: _sans, fontSize: 15, color: look.inkMuted),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        textColor: look.ink,
        collapsedTextColor: look.ink,
        iconColor: look.ink,
        collapsedIconColor: look.ink,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          // Not a row of separate buttons: one strip, with a place pressed in.
          backgroundBuilder: (context, states, child) => child!,
          side: WidgetStatePropertyAll(BorderSide(color: look.rule)),
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected)
                  ? look.channel
                  : KodButtonTone.light.at(brightness).top),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected)
                  ? const Color(0xFFFFF6E0)
                  : look.ink),
          textStyle: const WidgetStatePropertyAll(label),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
          shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        side: BorderSide(color: look.ink, width: 2),
        fillColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? const Color(0xFF17A497)
                : look.paperWell),
        checkColor: const WidgetStatePropertyAll(Color(0xFF02211E)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(look.ink)),
      sliderTheme: SliderThemeData(
        activeTrackColor: const Color(0xFFFFC94B),
        inactiveTrackColor: look.channel,
        thumbColor: KodButtonTone.light.at(brightness).top,
        trackHeight: 8,
      ),
      dividerTheme: DividerThemeData(color: look.rule, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: const Color(0xFFFFC94B),
        linearTrackColor: look.channel,
        circularTrackColor: look.channel,
      ),
    );
  }

  /// Shared construction for the ruled themes: klaf and layla are identical in
  /// every respect except the palette, which is what makes them one design
  /// language. [blocks] swaps the serif for heavy sans and the squared buttons
  /// for the website's pills.
  static ThemeData _ruled({
    required Brightness brightness,
    required Color paper,
    required Color rule,
    required Color ruleStrong,
    required Color ink,
    required Color inkMuted,
    required Color inkFaint,
    required Color accent,
    required Color danger,
    required Color positive,
    required Color caution,
    bool blocks = false,
  }) {
    final display = blocks ? _sans : _serif;
    final displayWeight = blocks ? FontWeight.w800 : null;
    final action = blocks ? accent : ink;
    final OutlinedBorder buttonShape = blocks
        ? const StadiumBorder()
        : const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(2)),
          );
    final scheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: paper,
      secondary: ink,
      onSecondary: paper,
      error: blocks ? danger : accent,
      onError: paper,
      surface: paper,
      onSurface: ink,
      surfaceContainerHighest: paper,
      onSurfaceVariant: inkMuted,
      outline: ruleStrong,
      outlineVariant: rule,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: _sans,
      scaffoldBackgroundColor: paper,
      dividerTheme: DividerThemeData(color: rule, thickness: 1, space: 1),
      // No raised surfaces anywhere: separation is a line, not a shadow.
      cardTheme: CardThemeData(
        color: paper,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: rule),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: display,
          fontWeight: displayWeight,
          fontSize: 21,
          color: ink,
          letterSpacing: blocks ? 0 : .5,
        ),
      ),
      textTheme: _displayText(ink, display, displayWeight),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: action,
          foregroundColor: paper,
          elevation: 0,
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: BorderSide(color: ink),
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        labelStyle: TextStyle(color: inkMuted, fontFamily: _sans),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: rule),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: ink, width: 1.5),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? paper : inkFaint),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? accent : paper),
        trackOutlineColor: WidgetStatePropertyAll(rule),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: WidgetStatePropertyAll(BorderSide(color: rule)),
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? ink : paper),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? paper : inkMuted),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(2)),
          )),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: rule,
        circularTrackColor: rule,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: paper,
        elevation: 0,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? accent : inkFaint)),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontFamily: _sans, color: inkMuted),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: TextStyle(color: paper, fontFamily: _sans),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(blocks ? 14 : 2),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: paper,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: rule),
          borderRadius: BorderRadius.circular(blocks ? 14 : 2),
        ),
        titleTextStyle: TextStyle(
            fontFamily: display,
            fontWeight: displayWeight,
            fontSize: 20,
            color: ink),
      ),
      extensions: [
        SoferTokens(
          layout: AppLayout.rules,
          paper: paper,
          panel: paper,
          rule: rule,
          ruleStrong: ruleStrong,
          ink: ink,
          inkMuted: inkMuted,
          inkFaint: inkFaint,
          accent: accent,
          danger: danger,
          positive: positive,
          caution: caution,
          numeralFamily: display,
          labelFamily: _sans,
          panelRadius: blocks ? 12 : 2,
          blocks: blocks,
        ),
      ],
    );
  }

  /// Display sizes take the serif; body and labels stay sans, because a label
  /// set in a serif at 12px is harder to read, not more elegant.
  static TextTheme _displayText(Color ink, String family, FontWeight? weight) =>
      TextTheme(
        displayLarge:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
        displayMedium:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
        displaySmall:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
        headlineLarge:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
        headlineMedium:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
        headlineSmall:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
        titleLarge:
            TextStyle(fontFamily: family, fontWeight: weight, color: ink),
      );
}
