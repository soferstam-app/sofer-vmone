import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../logic/voice_commands.dart';
import '../logic/voice_microphone.dart';
import '../logic/voice_recognition.dart';

enum VoiceTimerMode {
  idle,
  paused,
  writing,
  writingByWord;

  bool allows(VoiceCommand command) => switch (command) {
        VoiceCommand.start => this == idle || this == paused,
        VoiceCommand.resume => this == paused,
        VoiceCommand.line => this == writing,
        VoiceCommand.takeBreak => this == writing || this == writingByWord,
        // Whether there is anything to undo is the timer's to say.
        VoiceCommand.undo => true,
      };
}

/// What the microphone is doing, for the indicator on the timer screen.
enum VoiceListenStatus {
  /// Voice commands are off, or this screen cannot use them now.
  off,
  starting,
  listening,
  processing,

  /// The microphone failed. Another attempt is scheduled.
  unavailable,
  noPermission,
}

/// Owns the microphone only while the timer screen can use voice commands.
///
/// Every command heard is passed on, including ones the timer cannot take in
/// its current state, so the writer always hears an answer. A phrase that
/// arrives while the previous one is still being recognized waits its turn
/// instead of being dropped. A failed microphone is retried.
class VoiceCommandListener extends StatefulWidget {
  const VoiceCommandListener({
    super.key,
    required this.profile,
    required this.mode,
    required this.projectId,
    this.inputDeviceId,
    this.microphone,
    this.status,
    required this.onCommand,
    this.onHeard,
    this.onNearMiss,
    required this.onMicrophoneError,
    this.onMicrophoneRecovered,
    required this.child,
  });

  final VoiceCommandProfile profile;
  final VoiceTimerMode? mode;
  final String? projectId;
  final String? inputDeviceId;
  final VoiceMicrophone? microphone;
  final ValueNotifier<VoiceListenStatus>? status;
  final Future<void> Function(VoiceCommand) onCommand;

  /// Which recognizer heard the command passed to [onCommand] next.
  final void Function(VoiceCommand command, {required bool fromModel})?
      onHeard;
  final void Function(VoiceCommand)? onNearMiss;
  final VoidCallback onMicrophoneError;
  final VoidCallback? onMicrophoneRecovered;
  final Widget child;

  /// Answers are played through the speaker while the microphone is open.
  /// Audio this soon after one is not taken as a new phrase.
  static const answerQuiet = Duration(milliseconds: 900);

  static const retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  @override
  State<VoiceCommandListener> createState() => _VoiceCommandListenerState();
}

class _VoiceCommandListenerState extends State<VoiceCommandListener>
    with WidgetsBindingObserver {
  late final _microphone = widget.microphone ?? VoiceMicrophone();
  VoiceSegments _segments = VoiceSegments();
  late bool _foreground;
  bool _wanted = false;
  int _captureVersion = 0;
  int _phraseVersion = 0;
  bool _processing = false;
  (Int16List, int)? _queued;
  StreamSubscription<Uint8List>? _subscription;
  Future<void> _pending = Future<void>.value();

  /// Failures since the microphone last delivered audio.
  int _failures = 0;
  bool _permissionMissing = false;
  bool _heardAudio = false;
  Timer? _retry;
  final _quiet = Stopwatch()..start();
  Duration _quietUntil = Duration.zero;
  VoiceListenStatus _status = VoiceListenStatus.off;

  bool _canListen(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      (defaultTargetPlatform == TargetPlatform.windows &&
          state == AppLifecycleState.inactive);

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    final lifecycle = binding.lifecycleState;
    _foreground = _canListen(lifecycle);
    binding.addObserver(this);
    _updateCapture();
  }

  @override
  void didUpdateWidget(VoiceCommandListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode != oldWidget.mode ||
        widget.projectId != oldWidget.projectId ||
        widget.profile != oldWidget.profile) {
      _phraseVersion++;
      _queued = null;
      _segments = VoiceSegments();
    }
    final inputChanged = widget.inputDeviceId != oldWidget.inputDeviceId;
    if (inputChanged) _resetFailures();
    _updateCapture(restart: inputChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = _canListen(state);
    // Coming back is a good moment to try again, for instance after the
    // writer granted the microphone in the system settings.
    if (foreground && !_foreground) _resetFailures();
    _foreground = foreground;
    _updateCapture();
  }

  bool get _eligible =>
      _foreground && widget.profile.enabled && widget.mode != null;

  void _resetFailures() {
    _retry?.cancel();
    _retry = null;
    _failures = 0;
    _permissionMissing = false;
  }

  void _updateCapture({bool restart = false}) {
    final eligible = _eligible;
    if (!eligible) _resetFailures();
    final waiting = _retry != null;
    _setCapture(eligible && !waiting, restart: restart);
    if (!eligible) {
      _publish(VoiceListenStatus.off);
    } else if (waiting) {
      _publish(_permissionMissing
          ? VoiceListenStatus.noPermission
          : VoiceListenStatus.unavailable);
    }
  }

  void _publish(VoiceListenStatus status) {
    _status = status;
    final notifier = widget.status;
    if (notifier == null) return;
    // Often reached during a build. The indicator rebuilds after it.
    scheduleMicrotask(() {
      if (mounted) notifier.value = _status;
    });
  }

  void _setCapture(bool wanted, {bool restart = false}) {
    if (wanted == _wanted && (!wanted || !restart)) return;
    _wanted = wanted;
    _phraseVersion++;
    _queued = null;
    _segments = VoiceSegments();
    final version = ++_captureVersion;
    final inputDeviceId = widget.inputDeviceId;
    if (wanted) _publish(VoiceListenStatus.starting);
    _pending = _pending.then((_) async {
      try {
        await _subscription?.cancel();
        _subscription = null;
        await _microphone.close();
        if (!wanted || version != _captureVersion || !mounted) return;
        final granted = await _microphone.hasPermission(request: false);
        if (version != _captureVersion || !mounted) return;
        if (!granted) {
          _captureFailed(version, permission: true);
          return;
        }
        final stream = await _microphone.open(deviceId: inputDeviceId);
        if (version != _captureVersion || !mounted) return;
        _heardAudio = false;
        _subscription = stream.listen(
          (chunk) => _onAudio(chunk, version),
          onError: (Object _) => _captureFailed(version),
          onDone: () => _captureFailed(version),
        );
        _publish(VoiceListenStatus.listening);
        unawaited(warmUpVoiceRecognition());
      } catch (_) {
        _captureFailed(version);
      }
    });
  }

  void _onAudio(Uint8List chunk, int version) {
    if (version != _captureVersion) return;
    if (!_heardAudio && chunk.isNotEmpty) {
      _heardAudio = true;
      if (_failures > 0) {
        _failures = 0;
        widget.onMicrophoneRecovered?.call();
      }
    }
    if (_quiet.elapsed < _quietUntil) {
      // The answer just played. Start the next phrase after it.
      _segments = VoiceSegments();
      return;
    }
    for (final phrase in _segments.add(chunk)) {
      unawaited(_recognize(phrase, _phraseVersion));
    }
  }

  void _captureFailed(int version, {bool permission = false}) {
    if (version != _captureVersion || !mounted) return;
    _failures++;
    _permissionMissing = permission;
    _setCapture(false);
    _publish(permission
        ? VoiceListenStatus.noPermission
        : VoiceListenStatus.unavailable);
    // Once per run of failures. A microphone that keeps failing is reported
    // by the indicator, not by an error message every few seconds.
    if (_failures == 1) widget.onMicrophoneError();
    final delays = VoiceCommandListener.retryDelays;
    _retry?.cancel();
    _retry = Timer(delays[math.min(_failures - 1, delays.length - 1)], () {
      _retry = null;
      if (mounted) _updateCapture();
    });
  }

  Future<void> _recognize(Int16List phrase, int version) async {
    if (_processing) {
      // Only the latest phrase waits. An older one has been overtaken.
      _queued = (phrase, version);
      return;
    }
    _processing = true;
    _publish(VoiceListenStatus.processing);
    try {
      (Int16List, int)? next = (phrase, version);
      while (next != null) {
        await _hear(next.$1, next.$2);
        next = _queued;
        _queued = null;
        if (!mounted || !_wanted) break;
      }
    } finally {
      _processing = false;
      if (mounted && _wanted && _status == VoiceListenStatus.processing) {
        _publish(VoiceListenStatus.listening);
      }
    }
  }

  Future<void> _hear(Int16List phrase, int version) async {
    try {
      final heard = await hearVoiceCommand(widget.profile, phrase);
      if (!mounted || !_wanted || version != _phraseVersion) return;
      final command = heard.command;
      final near = heard.near;
      if (command != null) {
        widget.onHeard?.call(command, fromModel: heard.fromModel);
        await widget.onCommand(command);
        _segments = VoiceSegments();
        _quietUntil = _quiet.elapsed + VoiceCommandListener.answerQuiet;
      } else if (near != null && widget.onNearMiss != null) {
        widget.onNearMiss!(near);
        _quietUntil = _quiet.elapsed + VoiceCommandListener.answerQuiet;
      }
    } catch (error) {
      debugPrint('Voice command failed: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _setCapture(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
