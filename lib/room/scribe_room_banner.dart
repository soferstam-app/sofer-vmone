import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../widgets/feedback.dart';
import '../widgets/kod_surface.dart';
import 'scribe_room_runtime.dart';

/// Always-visible identity strip above every scribe's workspace. The name is
/// intentionally large so a shared computer never leaves a scribe guessing
/// whose window they are typing into. Only the primary window gets room
/// controls (show all / show only me / retile).
class ScribeRoomProfileBanner extends StatelessWidget
    implements PreferredSizeWidget {
  const ScribeRoomProfileBanner({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(68);

  @override
  Widget build(BuildContext context) {
    final session = ScribeRoomRuntime.session;
    if (session == null) return const SizedBox.shrink();
    final t = SoferTokens.of(context);
    final isPrimary = session.isPrimary;
    final profileName = session.profile.name;
    final narrow = MediaQuery.sizeOf(context).width < 520;
    final strip = Material(
      // On the card, the name is written on the card.
      color: t.blocks ? Colors.transparent : t.paper,
      child: Container(
        height: preferredSize.height,
        padding: t.blocks
            ? EdgeInsets.symmetric(horizontal: narrow ? 14 : 48, vertical: 6)
            : EdgeInsetsDirectional.fromSTEB(narrow ? 12 : 18, 6, 8, 6),
        decoration: t.blocks
            ? null
            : BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: t.accent, width: 2),
                ),
              ),
        child: Row(
          spacing: t.blocks ? 8 : 0,
          children: [
            if (!t.blocks)
              Icon(Icons.person_outline, size: narrow ? 24 : 28, color: t.accent),
            if (!t.blocks) const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                header: true,
                label: context.l10n.pick(
                  he: 'הסופר הנוכחי: $profileName',
                  en: 'Current scribe: $profileName',
                  yi: 'דער איצטיקער סופר: $profileName',
                ),
                child: Text(
                  profileName,
                  key: const ValueKey('scribe-room-profile-name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: t.numeralFamily,
                    fontSize: narrow ? 24 : 29,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    height: 1.1,
                  ),
                ),
              ),
            ),
            if (isPrimary)
              Container(
                margin: const EdgeInsetsDirectional.only(start: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: t.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: t.accent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  context.l10n.pick(
                      he: 'ראשי', en: 'Primary', yi: 'הויפּט'),
                  style: TextStyle(
                    fontFamily: t.labelFamily,
                    fontSize: t.blocks ? 15 : 11,
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
              ),
            if (isPrimary) ...[
              IconButton(
                key: const ValueKey('scribe-room-banner-open-all'),
                tooltip: context.l10n.pick(
                    he: 'הצג את כל הסופרים',
                    en: 'Show all scribes',
                    yi: 'ווײַזן אַלע סופרים'),
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  await ScribeRoomRuntime.restoreAll();
                },
                icon: Icon(Icons.grid_view_outlined, color: t.accent),
              ),
              ValueListenableBuilder<int>(
                valueListenable: ScribeRoomRuntime.hiddenCount,
                builder: (context, hidden, _) {
                  return IconButton(
                    key: const ValueKey('scribe-room-banner-only-me'),
                    tooltip: context.l10n.pick(
                        he: 'הצג רק אותי',
                        en: 'Show only me',
                        yi: 'ווײַזן נאָר מיר'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      final count = await ScribeRoomRuntime.minimizeOthers();
                      if (!context.mounted) return;
                      if (count == 0) {
                        showAppNote(
                          context,
                          context.l10n.pick(
                            he: 'אין חלונות פתוחים של סופרים אחרים',
                            en: 'No other scribe windows are open',
                            yi: 'קיין אַנדערע סופר־פֿענצטער זענען נישט אָפֿן',
                          ),
                        );
                      }
                    },
                    icon: Badge(
                      isLabelVisible: hidden > 0,
                      label: Text('$hidden'),
                      child: Icon(Icons.visibility_off_outlined,
                          color: t.accent),
                    ),
                  );
                },
              ),
              IconButton(
                key: const ValueKey('scribe-room-banner-arrange'),
                tooltip: context.l10n.pick(
                    he: 'סדר מחדש לאריחים',
                    en: 'Retile windows',
                    yi: 'צוריק אָרדענען אין קעסטעלעך'),
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  await ScribeRoomRuntime.arrangeTiles();
                },
                icon: Icon(Icons.dashboard_customize_outlined, color: t.accent),
              ),
            ],
          ],
        ),
      ),
    );
    if (!t.blocks) return strip;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: ButtonStyle(
          backgroundBuilder:
              KodFace.layer(KodButtonTone.light, depth: 3, radius: 14),
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      child: strip,
    );
  }
}
