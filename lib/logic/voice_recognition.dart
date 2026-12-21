import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:sofer_voice_model/sofer_voice_model.dart';

import 'voice_commands.dart';

export 'package:sofer_voice_model/sofer_voice_model.dart'
    show voiceModelIncluded;

typedef RecognizedVoiceCommand = ({VoiceCommand command, bool fromModel});

/// What one phrase came to: a command, a near miss, or nothing.
typedef VoiceHearing = ({
  VoiceCommand? command,
  bool fromModel,
  VoiceCommand? near,
});

final class VoiceModelUnavailable implements Exception {
  const VoiceModelUnavailable(this.cause);

  final Object cause;
}

/// Loads the Hebrew model ahead of the first phrase, so the first command is
/// not the one that waits for it. Without the model this does nothing.
Future<void> warmUpVoiceRecognition() async {
  if (!voiceModelIncluded) return;
  try {
    await prepareVoiceModel();
  } catch (error) {
    // The next phrase tries again; the model package forgets a failed load.
    debugPrint('Hebrew voice model did not load: $error');
  }
}

Future<RecognizedVoiceCommand?> recognizeVoiceCommand(
  VoiceCommandProfile profile,
  Int16List pcm,
) async {
  final heard = await hearVoiceCommand(profile, pcm);
  final command = heard.command;
  return command == null
      ? null
      : (command: command, fromModel: heard.fromModel);
}

Future<VoiceHearing> hearVoiceCommand(
  VoiceCommandProfile profile,
  Int16List pcm,
) async {
  VoiceCommand? near;
  if (profile.ready) {
    final match = await compute(matchVoiceCommandDetailed, (profile, pcm));
    final command = match.command;
    if (command != null) return (command: command, fromModel: false, near: null);
    near = match.near;
  }
  if (!voiceModelIncluded) return (command: null, fromModel: false, near: near);
  final String transcript;
  try {
    transcript = await transcribeVoiceCommand(pcm);
  } catch (error) {
    throw VoiceModelUnavailable(error);
  }
  final command = voiceCommandFromTranscript(transcript);
  if (command != null) return (command: command, fromModel: true, near: null);
  return (
    command: null,
    fromModel: false,
    near: voiceNearMissFromTranscript(transcript) ?? near,
  );
}

String _words(String transcript) => transcript
    .replaceAll(RegExp(r'[֑-ֽֿ-ׂׄ-ׇ]'), '')
    .replaceAll(RegExp(r'[.,!?…:;״"׳]'), ' ')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

const _variants = {
  'סימתי שורה': VoiceCommand.line,
  'סיימתי את השורה': VoiceCommand.line,
  'סיום שורה': VoiceCommand.line,
  'חזרה לכתיבה': VoiceCommand.resume,
  'בטל את הפעולה': VoiceCommand.undo,
  'ביטול פעולה': VoiceCommand.undo,
};

VoiceCommand? voiceCommandFromTranscript(String transcript) {
  final words = _words(transcript);
  final variant = _variants[words];
  if (variant != null) return variant;
  for (final command in VoiceCommand.values) {
    if (words == command.phrase) return command;
  }
  return null;
}

/// A transcript that holds a command inside other words, such as
/// "סיימתי שורה אחת", is not acted on. It is worth asking again about.
VoiceCommand? voiceNearMissFromTranscript(String transcript) {
  final words = ' ${_words(transcript)} ';
  for (final command in VoiceCommand.values) {
    if (words.contains(' ${command.phrase} ')) return command;
  }
  for (final entry in _variants.entries) {
    if (words.contains(' ${entry.key} ')) return entry.value;
  }
  return null;
}
