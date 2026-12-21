import 'dart:math' as math;
import 'dart:typed_data';

/// The sounds that answer a voice command.
///
/// Each action has its own, and none of them is the timer's alert, so a writer
/// who is looking at the parchment knows from the sound alone what was done:
/// rising notes start writing, falling ones begin a break, one bell marks a
/// line, and two low notes undo. A low tone says the command was heard but not
/// carried out, and a single soft note asks for it again.
enum VoiceCue {
  writing([523.25, 659.25, 783.99], 0.085),
  line([1046.5], 0.2),
  takeBreak([783.99, 659.25, 523.25], 0.085),
  undo([392.0, 392.0], 0.09),
  refused([207.65, 196.0], 0.16),
  again([440.0], 0.12);

  const VoiceCue(this.notes, this.noteSeconds);

  final List<double> notes;
  final double noteSeconds;

  /// How long the sound lasts, so the metronome does not cut it short.
  Duration get length => Duration(
      microseconds: ((notes.length * (noteSeconds + _gap)) * 1e6).round());
}

const _gap = 0.035;

/// A mono 16-bit WAV of [cue]. Soft attack, gentle decay, no clicks.
Uint8List buildVoiceCueWav(VoiceCue cue, {int sampleRate = 44100}) {
  final noteSamples = (cue.noteSeconds * sampleRate).round();
  final gapSamples = (_gap * sampleRate).round();
  final samples = cue.notes.length * (noteSamples + gapSamples);
  final dataLength = samples * 2;
  final bytes = ByteData(44 + dataLength);

  void ascii(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      bytes.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataLength, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bytes.setUint32(40, dataLength, Endian.little);

  // The answers to refusals and near misses are quieter than confirmations:
  // they ask for attention without startling.
  final loudness = switch (cue) {
    VoiceCue.refused || VoiceCue.again => 0.32,
    _ => 0.5,
  };
  var at = 44;
  for (final frequency in cue.notes) {
    for (var i = 0; i < noteSamples; i++) {
      final t = i / sampleRate;
      final attack = math.min(1.0, t / 0.008);
      final release = math.min(1.0, (noteSamples - i) / (sampleRate * 0.02));
      final decay = cue == VoiceCue.line ? math.exp(-t * 9) : 1.0;
      // A little of the octave makes a small speaker sound like a bell
      // rather than a test tone.
      final wave = math.sin(2 * math.pi * frequency * t) * 0.82 +
          math.sin(4 * math.pi * frequency * t) * 0.18;
      final value = wave * attack * release * decay * loudness * 32767;
      bytes.setInt16(at, value.round().clamp(-32768, 32767), Endian.little);
      at += 2;
    }
    at += gapSamples * 2;
  }
  return bytes.buffer.asUint8List();
}
