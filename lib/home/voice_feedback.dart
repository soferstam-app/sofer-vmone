import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../logic/voice_commands.dart';
import '../logic/voice_cues.dart';
import '../logic/voice_microphone.dart';
import '../theme/app_theme.dart';
import 'voice_command_listener.dart';

/// What became of a command the timer heard.
///
/// Every one of these is answered, with a sound and a line on screen. A
/// command that was heard and not carried out used to pass in silence, and
/// the writer could not tell it from one that worked.
enum VoiceOutcome {
  applied,
  notWriting,
  onBreak,
  alreadyWriting,
  alreadyOnBreak,
  notOnBreak,
  byWord,
  repeated,
  busy,
  nothingToUndo,
  failed,
}

enum VoiceAnswerTone { done, refused, again }

/// The refusal for a command the current timer state does not take.
VoiceOutcome voiceRefusal(VoiceCommand command, VoiceTimerMode mode) =>
    switch ((command, mode)) {
      (VoiceCommand.start || VoiceCommand.resume, VoiceTimerMode.writing) ||
      (VoiceCommand.start || VoiceCommand.resume, VoiceTimerMode.writingByWord) =>
        VoiceOutcome.alreadyWriting,
      (VoiceCommand.resume, VoiceTimerMode.idle) => VoiceOutcome.notOnBreak,
      (VoiceCommand.line, VoiceTimerMode.paused) => VoiceOutcome.onBreak,
      (VoiceCommand.line, VoiceTimerMode.writingByWord) => VoiceOutcome.byWord,
      (VoiceCommand.takeBreak, VoiceTimerMode.paused) =>
        VoiceOutcome.alreadyOnBreak,
      (VoiceCommand.line || VoiceCommand.takeBreak, VoiceTimerMode.idle) =>
        VoiceOutcome.notWriting,
      _ => VoiceOutcome.failed,
    };

VoiceCue voiceCueFor(VoiceCommand command, VoiceOutcome outcome) =>
    outcome != VoiceOutcome.applied
        ? VoiceCue.refused
        : switch (command) {
            VoiceCommand.start || VoiceCommand.resume => VoiceCue.writing,
            VoiceCommand.line => VoiceCue.line,
            VoiceCommand.takeBreak => VoiceCue.takeBreak,
            VoiceCommand.undo => VoiceCue.undo,
          };

String _undoneAction(AppLocalizations l10n, VoiceCommand undone) =>
    switch (undone) {
      VoiceCommand.line => l10n.pick(
          he: 'סימון השורה',
          en: 'the line mark',
          yi: 'דער סימן פֿון דער שורה',
        ),
      VoiceCommand.takeBreak => l10n.pick(
          he: 'היציאה להפסקה',
          en: 'the break',
          yi: 'די הפּסקה',
        ),
      VoiceCommand.resume => l10n.pick(
          he: 'החזרה לכתיבה',
          en: 'the return to writing',
          yi: 'דאָס צוריקקומען צום שרײַבן',
        ),
      _ => l10n.pick(
          he: 'התחלת הכתיבה',
          en: 'the start of writing',
          yi: 'דער אָנהייב פֿון שרײַבן',
        ),
    };

/// The line shown after a command, and kept in the recognition log.
String voiceOutcomeMessage(
  AppLocalizations l10n,
  VoiceCommand command,
  VoiceOutcome outcome, {
  VoiceCommand? undone,
  bool backToWriting = false,
}) {
  switch (outcome) {
    case VoiceOutcome.applied:
      return switch (command) {
        VoiceCommand.start when !backToWriting => l10n.pick(
            he: 'הכתיבה התחילה',
            en: 'Writing started',
            yi: 'דאָס שרײַבן האָט זיך אָנגעהויבן',
          ),
        VoiceCommand.start || VoiceCommand.resume => l10n.pick(
            he: 'חזרתם לכתיבה',
            en: 'Back to writing',
            yi: 'צוריק צום שרײַבן',
          ),
        VoiceCommand.line => l10n.pick(
            he: 'השורה נרשמה',
            en: 'Line recorded',
            yi: 'די שורה איז פֿאַרשריבן',
          ),
        VoiceCommand.takeBreak => l10n.pick(
            he: 'יצאתם להפסקה',
            en: 'Break started',
            yi: 'די הפּסקה האָט זיך אָנגעהויבן',
          ),
        VoiceCommand.undo => undone == null
            ? l10n.pick(
                he: 'הפעולה בוטלה',
                en: 'Action undone',
                yi: 'בטל געמאַכט',
              )
            : l10n.pick(
                he: 'בוטל: ${_undoneAction(l10n, undone)}',
                en: 'Undone: ${_undoneAction(l10n, undone)}',
                yi: 'בטל געמאַכט: ${_undoneAction(l10n, undone)}',
              ),
      };
    case VoiceOutcome.notWriting:
      return l10n.pick(
        he: 'לא בוצע: הכתיבה עוד לא התחילה.',
        en: 'Not done: writing has not started.',
        yi: 'נישט געטאָן: דאָס שרײַבן האָט זיך נאָך נישט אָנגעהויבן.',
      );
    case VoiceOutcome.onBreak:
      return l10n.pick(
        he: 'לא בוצע: אתם בהפסקה. אמרו קודם ״${VoiceCommand.resume.phrase}״.',
        en: 'Not done: you are on a break. Say “${VoiceCommand.resume.phrase}” first.',
        yi: 'נישט געטאָן: איר זענט אין אַ הפּסקה. זאָגט פֿריִער ״${VoiceCommand.resume.phrase}״.',
      );
    case VoiceOutcome.alreadyWriting:
      return l10n.pick(
        he: 'הכתיבה כבר פעילה.',
        en: 'Writing is already under way.',
        yi: 'מען שרײַבט שוין.',
      );
    case VoiceOutcome.alreadyOnBreak:
      return l10n.pick(
        he: 'אתם כבר בהפסקה.',
        en: 'You are already on a break.',
        yi: 'איר זענט שוין אין אַ הפּסקה.',
      );
    case VoiceOutcome.notOnBreak:
      return l10n.pick(
        he: 'לא בוצע: אין הפסקה פעילה. אמרו ״${VoiceCommand.start.phrase}״.',
        en: 'Not done: there is no break to return from. Say “${VoiceCommand.start.phrase}”.',
        yi: 'נישט געטאָן: ס׳איז נישטאָ קיין הפּסקה. זאָגט ״${VoiceCommand.start.phrase}״.',
      );
    case VoiceOutcome.byWord:
      return l10n.pick(
        he: 'לא בוצע: בסימון מילים בוחרים את המילה במסך.',
        en: 'Not done: when marking words, choose the word on screen.',
        yi: 'נישט געטאָן: בײַם צייכענען ווערטער קלײַבט מען דאָס וואָרט אויפֿן עקראַן.',
      );
    case VoiceOutcome.repeated:
      return l10n.pick(
        he: '״${command.phrase}״ כבר נרשמה לפני רגע. חזרה בתוך 30 שניות לא נספרת.',
        en: '“${command.phrase}” was recorded a moment ago. A repeat within 30 seconds does not count.',
        yi: '״${command.phrase}״ איז שוין פֿאַרשריבן מיט אַ רגע צוריק. אַ חזרה אין 30 סעקונדעס ווערט נישט גערעכנט.',
      );
    case VoiceOutcome.busy:
      return l10n.pick(
        he: 'לא בוצע: הפעולה הקודמת עוד נשמרת. אמרו שוב.',
        en: 'Not done: the previous action is still being saved. Say it again.',
        yi: 'נישט געטאָן: די פֿריִערדיקע פּעולה ווערט נאָך אָפּגעהיט. זאָגט נאָכאַמאָל.',
      );
    case VoiceOutcome.nothingToUndo:
      return l10n.pick(
        he: 'אין פעולה קולית מהדקה האחרונה לביטול.',
        en: 'There is no voice action from the last minute to undo.',
        yi: 'ס׳איז נישטאָ קיין קול־פּעולה פֿון דער לעצטער מינוט צו בטל מאַכן.',
      );
    case VoiceOutcome.failed:
      return l10n.pick(
        he: 'לא בוצע. הפרטים בהודעה שבתחתית המסך.',
        en: 'Not done. See the message at the bottom of the screen.',
        yi: 'נישט געטאָן. זעט די מעלדונג אונטן אויפֿן עקראַן.',
      );
  }
}

String voiceNearMissMessage(AppLocalizations l10n, VoiceCommand near) =>
    l10n.pick(
      he: 'לא הבנתי בוודאות. אם התכוונתם ל״${near.phrase}״, אמרו שוב.',
      en: 'Not sure what was said. If you meant “${near.phrase}”, say it again.',
      yi: 'נישט זיכער פֿאַרשטאַנען. אויב איר האָט געמיינט ״${near.phrase}״, זאָגט נאָכאַמאָל.',
    );

/// A recognition log line, in the reader's language.
String voiceLogMessage(AppLocalizations l10n, VoiceLogEntry entry) {
  final command = entry.command;
  switch (entry.kind) {
    case VoiceLogEntry.nearMiss:
      return command == null
          ? l10n.pick(he: 'לא הובן', en: 'Not understood', yi: 'נישט פֿאַרשטאַנען')
          : voiceNearMissMessage(l10n, command);
    case VoiceLogEntry.microphoneFailed:
      return l10n.pick(
        he: 'המיקרופון הפסיק לפעול. התוכנה ניסתה לחבר אותו מחדש.',
        en: 'The microphone stopped. The app tried to reconnect it.',
        yi: 'דער מיקראָפֿאָן האָט אױפֿגעהערט. די אַפּ האָט פּרובירט אים צוריק צו פֿאַרבינדן.',
      );
    case VoiceLogEntry.microphoneBack:
      return l10n.pick(
        he: 'המיקרופון חזר לפעול.',
        en: 'The microphone is working again.',
        yi: 'דער מיקראָפֿאָן אַרבעט ווידער.',
      );
  }
  final outcome =
      VoiceOutcome.values.where((value) => value.name == entry.kind).firstOrNull;
  if (command == null || outcome == null) {
    return l10n.pick(he: 'אירוע לא מוכר', en: 'Unknown event', yi: 'אומבאַקאַנטע געשעעניש');
  }
  return voiceOutcomeMessage(l10n, command, outcome);
}

/// The answer to a command, across the top of the timer, large enough to read
/// from the writing desk.
class VoiceAnswerBanner extends StatelessWidget {
  const VoiceAnswerBanner({super.key, required this.answer});

  final ({String text, VoiceAnswerTone tone})? answer;

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    final answer = this.answer;
    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: answer == null
                ? const SizedBox.shrink()
                : Semantics(
                    key: ValueKey(answer),
                    liveRegion: true,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(12),
                      color: switch (answer.tone) {
                        VoiceAnswerTone.done => t.positive,
                        VoiceAnswerTone.refused => t.caution,
                        VoiceAnswerTone.again => t.inkMuted,
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              switch (answer.tone) {
                                VoiceAnswerTone.done => Icons.record_voice_over,
                                VoiceAnswerTone.refused => Icons.block,
                                VoiceAnswerTone.again => Icons.hearing,
                              },
                              color: t.paper,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                answer.text,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(color: t.paper),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Whether the timer is listening, shown beside the other controls at the top.
class VoiceStatusButton extends StatelessWidget {
  const VoiceStatusButton({
    super.key,
    required this.status,
    required this.compact,
    required this.onPressed,
  });

  final ValueListenable<VoiceListenStatus> status;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final t = SoferTokens.of(context);
    return ValueListenableBuilder(
      valueListenable: status,
      builder: (context, value, _) {
        final (icon, color, label, tooltip) = switch (value) {
          VoiceListenStatus.listening => (
              Icons.mic,
              t.positive,
              l10n.pick(he: 'מקשיב', en: 'Listening', yi: 'הערט זיך צו'),
              l10n.pick(
                he: 'הפקודות הקוליות פעילות. לחצו להגדרות.',
                en: 'Voice commands are listening. Tap for settings.',
                yi: 'די קול־באַפֿעלן הערן זיך צו. דריקט פֿאַר די אײַנשטעלונגען.',
              ),
            ),
          VoiceListenStatus.processing => (
              Icons.graphic_eq,
              t.accent,
              l10n.pick(he: 'שומע', en: 'Hearing', yi: 'הערט'),
              l10n.pick(
                he: 'בודק משפט שנשמע.',
                en: 'Checking what was heard.',
                yi: 'קאָנטראָלירט וואָס מען האָט געהערט.',
              ),
            ),
          VoiceListenStatus.starting => (
              Icons.mic_none,
              t.inkMuted,
              l10n.pick(he: 'מתחבר', en: 'Starting', yi: 'הייבט אָן'),
              l10n.pick(
                he: 'פותח את המיקרופון.',
                en: 'Opening the microphone.',
                yi: 'עפֿנט דעם מיקראָפֿאָן.',
              ),
            ),
          VoiceListenStatus.unavailable => (
              Icons.mic_off,
              t.danger,
              l10n.pick(he: 'תקלה', en: 'No mic', yi: 'קיין מיקראָפֿאָן'),
              l10n.pick(
                he: 'המיקרופון לא זמין. מנסה שוב מעצמו. לחצו להגדרות.',
                en: 'The microphone is unavailable. Retrying on its own. Tap for settings.',
                yi: 'דער מיקראָפֿאָן איז נישט בנימצא. מען פּרובירט ווידער. דריקט פֿאַר די אײַנשטעלונגען.',
              ),
            ),
          VoiceListenStatus.noPermission => (
              Icons.mic_off,
              t.danger,
              l10n.pick(he: 'אין הרשאה', en: 'No access', yi: 'קיין רשות'),
              l10n.pick(
                he: 'אין הרשאה למיקרופון. לחצו כדי לאשר בהגדרות הפקודות.',
                en: 'No microphone access. Tap to allow it in voice settings.',
                yi: 'קיין רשות פֿאַרן מיקראָפֿאָן. דריקט צו דערלויבן אין די אײַנשטעלונגען.',
              ),
            ),
          VoiceListenStatus.off => (
              Icons.mic_off,
              t.inkFaint,
              l10n.pick(he: 'לא מקשיב', en: 'Not listening', yi: 'הערט נישט'),
              l10n.pick(
                he: 'הפקודות הקוליות פועלות במסך הטיימר כשנבחר פרויקט.',
                en: 'Voice commands work on the timer screen once a project is chosen.',
                yi: 'די קול־באַפֿעלן אַרבעטן אויפֿן טײַמער־עקראַן ווען מען קלײַבט אַ פּראָיעקט.',
              ),
            ),
        };
        final iconWidget = Icon(icon, color: color);
        if (t.blocks) {
          return Tooltip(
            message: tooltip,
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                  padding: EdgeInsets.symmetric(
                      horizontal: compact ? 10 : 16, vertical: 8)),
              child: compact
                  ? iconWidget
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      iconWidget,
                      const SizedBox(width: 6),
                      Text(label),
                    ]),
            ),
          );
        }
        if (compact) {
          return IconButton(
            icon: iconWidget,
            tooltip: tooltip,
            onPressed: onPressed,
          );
        }
        return Tooltip(
          message: tooltip,
          child: TextButton.icon(
            icon: iconWidget,
            label: Text(label),
            style: TextButton.styleFrom(foregroundColor: color),
            onPressed: onPressed,
          ),
        );
      },
    );
  }
}
