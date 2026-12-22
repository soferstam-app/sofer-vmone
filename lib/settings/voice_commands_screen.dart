import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../widgets/sofer_widgets.dart';
import '../theme/app_theme.dart';
import '../home/voice_feedback.dart';
import '../l10n/app_localizations.dart';
import '../logic/voice_commands.dart';
import '../logic/voice_microphone.dart';
import '../logic/voice_recognition.dart';
import '../widgets/confirm.dart';
import '../widgets/feedback.dart';

class VoiceCommandsScreen extends StatefulWidget {
  const VoiceCommandsScreen({super.key, this.microphone});

  final VoiceMicrophone? microphone;

  @override
  State<VoiceCommandsScreen> createState() => _VoiceCommandsScreenState();
}

class _VoiceCommandsScreenState extends State<VoiceCommandsScreen>
    with WidgetsBindingObserver {
  final _store = VoiceProfileStore();
  late final _microphone = widget.microphone ?? VoiceMicrophone();
  VoiceCommandProfile? _profile;
  String? _inputDeviceId;
  List<InputDevice> _inputDevices = const [];
  bool _loadingInputs = false;
  bool _inputListFailed = false;
  bool _busy = false;
  bool _listening = false;
  String? _result;
  Completer<void>? _resumed;
  List<VoiceLogEntry> _log = const [];

  bool _canRecord(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed ||
      (defaultTargetPlatform == TargetPlatform.windows &&
          (state == null || state == AppLifecycleState.inactive));

  bool get _foreground => _canRecord(WidgetsBinding.instance.lifecycleState);
  bool get _chooseInput =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _locked => _busy || _loadingInputs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final profile = await _store.load();
      final inputDeviceId =
          _chooseInput ? await _store.loadInputDevice() : null;
      final log = await _loadLog();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _inputDeviceId = inputDeviceId;
        _log = log;
      });
      if (_chooseInput) await _refreshInputs();
    } catch (_) {
      if (mounted) {
        setState(() => _result = context.l10n.pick(
            he: 'לא הצלחתי לטעון את דוגמאות הקול.',
            en: 'Could not load the voice samples.',
            yi: 'די קול־ביישפּילן האָבן זיך נישט געלאָדן.'));
      }
    }
  }

  Future<List<VoiceLogEntry>> _loadLog() async {
    try {
      return await _store.loadLog();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _clearLog() async {
    try {
      await _store.clearLog();
      if (mounted) setState(() => _log = const []);
    } catch (_) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'היומן לא נמחק.',
            en: 'The log could not be cleared.',
            yi: 'דער זשורנאַל איז נישט אויסגעמעקט געוואָרן.',
          ),
        );
      }
    }
  }

  Future<void> _refreshInputs() async {
    if (_locked) return;
    setState(() {
      _loadingInputs = true;
      _inputListFailed = false;
    });
    try {
      final devices = await _microphone.listInputDevices();
      if (!mounted) return;
      setState(() {
        _inputDevices = {
          for (final device in devices)
            if (device.id.isNotEmpty) device.id: device,
        }.values.toList();
      });
    } catch (_) {
      if (mounted) setState(() => _inputListFailed = true);
    } finally {
      if (mounted) setState(() => _loadingInputs = false);
    }
  }

  Future<void> _selectInput(String value) async {
    if (_locked) return;
    final id = value.isEmpty ? null : value;
    if (id == _inputDeviceId) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      await _store.saveInputDevice(id);
      if (mounted) setState(() => _inputDeviceId = id);
    } catch (_) {
      if (!mounted) return;
      showAppError(
        context,
        context.l10n.pick(
          he: 'בחירת המיקרופון לא נשמרה.',
          en: 'The microphone selection could not be saved.',
          yi: 'די אויסוואַל פון מיקראָפאָן איז נישט אויפגעהיט געוואָרן.',
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(VoiceCommandProfile profile) async {
    await _store.save(profile);
    if (mounted) setState(() => _profile = profile);
  }

  Future<void> _changeProfile(VoiceCommandProfile profile,
      {String? message}) async {
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      await _save(profile);
      if (mounted && message != null) setState(() => _result = message);
    } catch (_) {
      if (mounted) {
        showAppError(
            context,
            context.l10n.pick(
                he: 'הגדרת הפקודות לא נשמרה.',
                en: 'Voice settings could not be saved.',
                yi: 'די קול־אײַנשטעלונגען זענען נישט אָפּגעהיט געוואָרן.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetCommand(VoiceCommand command) async {
    final profile = _profile;
    if (_locked || profile == null) return;
    final l10n = context.l10n;
    final phrase = command.phrase;
    final confirmed = await confirmAction(
      context,
      title: l10n.pick(
          he: 'איפוס דוגמאות', en: 'Reset examples', yi: 'אויסמעקן ביישפּילן'),
      message: l10n.pick(
        he: 'למחוק את דוגמאות הקול של ״$phrase״?',
        en: 'Delete the voice examples for “$phrase”?',
        yi: 'אויסמעקן די קול־ביישפּילן פֿון ״$phrase״?',
      ),
      confirmLabel:
          l10n.pick(he: 'אפס דוגמאות', en: 'Reset examples', yi: 'מעקט אויס'),
      danger: true,
    );
    if (!confirmed || !mounted) return;
    final remaining = {...profile.samples}..remove(command);
    await _changeProfile(
      // An optional command does not hold the others back, so resetting one
      // leaves the timer switch as it was.
      command.optional
          ? VoiceCommandProfile(remaining, enabled: profile.enabled)
          : VoiceCommandProfile(remaining),
      message: command.optional
          ? l10n.pick(
              he: 'הדוגמאות של ״$phrase״ אופסו. שאר הפקודות ממשיכות לפעול.',
              en: 'Examples for “$phrase” were reset. The other commands keep working.',
              yi: 'די ביישפּילן פֿון ״$phrase״ זענען אויסגעמעקט. די אַנדערע באַפֿעלן אַרבעטן ווײַטער.',
            )
          : l10n.pick(
              he: 'הדוגמאות של ״$phrase״ אופסו. הקליטו את הפקודה מחדש כדי להפעיל את הזיהוי בטיימר.',
              en: 'Examples for “$phrase” were reset. Record the phrase again to enable recognition on the timer.',
              yi: 'די ביישפּילן פֿון ״$phrase״ זענען אויסגעמעקט. נעמט אויף דעם באַפֿעל ווידער כּדי צו ניצן אים בײַם טײַמער.',
            ),
    );
  }

  Future<void> _capture([VoiceCommand? command]) async {
    final profile = _profile;
    if (_locked || profile == null) return;
    setState(() {
      _busy = true;
      _result = context.l10n.pick(
          he: 'פותח את המיקרופון…',
          en: 'Opening the microphone…',
          yi: 'עפֿנט דעם מיקראָפֿאָן…');
    });
    var receivedAudio = false;
    var receivedPhrase = false;
    try {
      final granted = await _microphone.hasPermission(request: true);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (!granted) {
        setState(() => _result = context.l10n.pick(
            he: 'נדרשת הרשאת מיקרופון.',
            en: 'Microphone access is required.',
            yi: 'מען דאַרף רשות פֿאַרן מיקראָפֿאָן.'));
        return;
      }
      // Android can report the permission result before the dialog lets the
      // activity resume. Wait for the screen before activating the microphone.
      if (!_foreground) {
        final resumed = _resumed = Completer<void>();
        await resumed.future
            .timeout(const Duration(seconds: 3), onTimeout: () {});
        _resumed = null;
      }
      if (!_checkRecordingScreen()) return;
      final stream = await _microphone.open(deviceId: _inputDeviceId);
      if (!_checkRecordingScreen()) return;
      setState(() {
        _listening = true;
        _result = context.l10n.pick(
            he: 'מחכה לשמע מהמיקרופון…',
            en: 'Waiting for microphone audio…',
            yi: 'וואַרט אויף קול פֿונעם מיקראָפֿאָן…');
      });
      final segments = VoiceSegments();
      final phrases = stream.expand((chunk) {
        if (!mounted || !_listening) return const <Int16List>[];
        if (!receivedAudio && chunk.isNotEmpty) {
          receivedAudio = true;
          setState(() => _result = context.l10n.pick(
                he: command == null
                    ? 'מקשיב… אמרו את הפקודה.'
                    : 'מקשיב… אמרו ״${command.phrase}״.',
                en: command == null
                    ? 'Listening… Say the command.'
                    : 'Listening… Say “${command.phrase}”.',
                yi: command == null
                    ? 'הערט זיך צו… זאָגט דעם באַפֿעל.'
                    : 'הערט זיך צו… זאָגט ״${command.phrase}״.',
              ));
        }
        return segments.add(chunk);
      });
      const timeLimit = Duration(seconds: 9);
      if (command == null) {
        final recognized = await phrases
            .asyncMap((pcm) async {
              receivedPhrase = true;
              final heard = await hearVoiceCommand(profile, pcm);
              final near = heard.near;
              if (heard.command == null && near != null && mounted) {
                // The same answer the timer gives, so it can be tried here.
                setState(
                    () => _result = voiceNearMissMessage(context.l10n, near));
              }
              return heard;
            })
            .firstWhere((candidate) => candidate.command != null)
            .timeout(timeLimit);
        if (!mounted || !_listening) return;
        final phrase = recognized.command!.phrase;
        final l10n = context.l10n;
        final source = !voiceModelIncluded
            ? ''
            : recognized.fromModel
                ? l10n.pick(
                    he: ' · המודל העברי',
                    en: ' · Hebrew model',
                    yi: ' · העברעישער מאָדעל')
                : l10n.pick(
                    he: ' · דוגמאות הקול',
                    en: ' · Voice samples',
                    yi: ' · קול־ביישפּילן');
        setState(() => _result = l10n.pick(
            he: 'זוהתה הפקודה ״$phrase״$source',
            en: 'Detected “$phrase”$source',
            yi: 'דערקענט דער באַפֿעל ״$phrase״$source'));
      } else {
        final pcm = await phrases.first.timeout(timeLimit);
        await _microphone.close();
        if (!mounted || !_listening) return;
        setState(() {
          _listening = false;
          _result = context.l10n.pick(
              he: 'מעבד את הדוגמה…',
              en: 'Processing…',
              yi: 'באַאַרבעט דעם ביישפּיל…');
        });
        final sample = await compute(extractVoiceTemplate, pcm);
        if (!mounted) return;
        if (sample.isEmpty) {
          setState(() => _result = context.l10n.pick(
              he: 'אמרו את המשפט המלא ונסו שוב.',
              en: 'Say the entire phrase and try again.',
              yi: 'זאָגט דעם גאַנצן זאַץ און פּרובירט ווידער.'));
          return;
        }
        final examples = [...?profile.samples[command]];
        if (examples.length == VoiceCommandProfile.samplesPerCommand) {
          examples[voiceExampleToReplace(examples)] = sample;
        } else {
          examples.add(sample);
        }
        await _save(VoiceCommandProfile(
          {...profile.samples, command: examples},
          enabled: profile.enabled,
        ));
        if (mounted) {
          setState(() => _result = context.l10n.pick(
              he: 'דוגמת הקול נשמרה.',
              en: 'Voice example saved.',
              yi: 'דער קול־ביישפּיל איז אָפּגעהיט.'));
        }
      }
    } on VoiceModelUnavailable catch (error) {
      if (mounted) {
        debugPrint('Voice model failed: ${error.cause}');
        setState(() => _result = context.l10n.pick(
            he: 'המודל העברי לא זמין. נסו שוב בעוד רגע.',
            en: 'The Hebrew model is unavailable. Try again in a moment.',
            yi: 'דער העברעישער מאָדעל איז נישט בנימצא. פּרובירט ווידער אין אַ רגע.'));
      }
    } on TimeoutException {
      if (mounted) {
        setState(
            () => _result = _timeoutMessage(receivedAudio, receivedPhrase));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _result = context.l10n.pick(
            he: 'לא הצלחתי להשלים את ההקלטה. בדקו את המיקרופון ונסו שוב.',
            en: 'Could not complete recording. Check the microphone and try again.',
            yi: 'די אויפֿנאַמע האָט זיך נישט געענדיקט. קאָנטראָלירט דעם מיקראָפֿאָן און פּרובירט ווידער.'));
      }
    } finally {
      await _closeMicrophone();
      if (mounted) {
        setState(() {
          _listening = false;
          _busy = false;
        });
      }
    }
  }

  String _timeoutMessage(bool receivedAudio, bool receivedPhrase) {
    final l10n = context.l10n;
    if (receivedPhrase) {
      return l10n.pick(
        he: 'לא זוהתה פקודה. אפשר להחליף דוגמה במיקרופון או לאפס את הדוגמאות של אותה פקודה.',
        en: 'No command detected. Replace an example with the microphone button or reset that command’s examples.',
        yi: 'קיין באַפֿעל נישט דערקענט. בײַט אַ ביישפּיל מיטן מיקראָפֿאָן־קנעפּל, אָדער מעקט אויס די ביישפּילן פֿון יענעם באַפֿעל.',
      );
    }
    if (receivedAudio) {
      return l10n.pick(
          he: 'לא נקלט משפט קצר. נסו שוב.',
          en: 'No short phrase was captured. Try again.',
          yi: 'קיין קורצער זאַץ איז נישט אויפֿגעכאַפּט. פּרובירט ווידער.');
    }
    return l10n.pick(
        he: 'לא התקבל שמע מהמיקרופון. בדקו את התקן הקלט ואת ההרשאות.',
        en: 'No microphone audio received. Check the input device and permissions.',
        yi: 'קיין קול איז נישט אָנגעקומען פֿונעם מיקראָפֿאָן. קאָנטראָלירט דעם מיקראָפֿאָן און די רשות.');
  }

  bool _checkRecordingScreen() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    if (_foreground) return true;
    setState(() => _result = context.l10n.pick(
        he: 'חזרו לחלון התוכנה ולחצו שוב על ההקלטה.',
        en: 'Return to the app window and start recording again.',
        yi: 'קומט צוריק צום פֿענצטער פֿון דער אַפּ און דריקט ווידער אויף דער אויפֿנאַמע.'));
    return false;
  }

  Future<void> _closeMicrophone() async {
    try {
      await _microphone.close();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_canRecord(state)) {
      _finishPermissionDialog();
    } else if (_listening) {
      setState(() => _listening = false);
      unawaited(_closeMicrophone());
    }
  }

  void _finishPermissionDialog() {
    final resumed = _resumed;
    if (resumed != null && !resumed.isCompleted) resumed.complete();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _finishPermissionDialog();
    unawaited(_closeMicrophone());
    super.dispose();
  }

  Widget _commandTile(VoiceCommandProfile profile, VoiceCommand command) {
    final l10n = context.l10n;
    final count = profile.samples[command]?.length ?? 0;
    return ListTile(
      title: Text(command.phrase),
      subtitle: Text(command.optional
          ? l10n.pick(
              he: '$count מתוך 3 · רשות',
              en: '$count of 3 · optional',
              yi: '$count פֿון 3 · ברירה')
          : l10n.pick(
              he: '$count מתוך 3', en: '$count of 3', yi: '$count פֿון 3')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: count == VoiceCommandProfile.samplesPerCommand
                ? l10n.pick(
                    he: 'החלף דוגמה',
                    en: 'Replace an example',
                    yi: 'בײַט אַ ביישפּיל')
                : l10n.pick(
                    he: 'הקלט דוגמה',
                    en: 'Record example',
                    yi: 'נעמט אויף אַ ביישפּיל'),
            icon: const Icon(Icons.mic_none),
            onPressed: _locked ? null : () => _capture(command),
          ),
          IconButton(
            tooltip: l10n.pick(
                he: 'אפס דוגמאות של ${command.phrase}',
                en: 'Reset examples for ${command.phrase}',
                yi: 'מעקט אויס די ביישפּילן פֿון ${command.phrase}'),
            icon: const Icon(Icons.restart_alt),
            onPressed:
                _locked || count == 0 ? null : () => _resetCommand(command),
          ),
        ],
      ),
    );
  }

  Widget _inputPicker() {
    final l10n = context.l10n;
    final selected = _inputDeviceId ?? '';
    final title = l10n.pick(
      he: 'מיקרופון לפקודות קוליות',
      en: 'Voice command microphone',
      yi: 'מיקראָפאָן פֿאַר קול־באַפֿעלן',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: title,
                child: DropdownButton<String>(
                  value: selected,
                  isExpanded: true,
                  onChanged: _locked
                      ? null
                      : (value) {
                          if (value != null) unawaited(_selectInput(value));
                        },
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(l10n.pick(
                        he: 'ברירת המחדל של Windows',
                        en: 'Windows default',
                        yi: 'Windows סטאַנדאַרט',
                      )),
                    ),
                    for (final device in _inputDevices)
                      DropdownMenuItem(
                        value: device.id,
                        child:
                            Text(device.label, overflow: TextOverflow.ellipsis),
                      ),
                    if (selected.isNotEmpty &&
                        !_inputDevices.any((device) => device.id == selected))
                      DropdownMenuItem(
                        value: selected,
                        enabled: false,
                        child: Text(
                          l10n.pick(
                            he: 'המיקרופון שנבחר לא נמצא ברשימה',
                            en: 'The selected microphone is missing from the list',
                            yi: 'דער אויסגעקליבענער מיקראָפאָן איז נישט אין דער ליסטע',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.pick(
                he: 'רענן רשימת מיקרופונים',
                en: 'Refresh microphone list',
                yi: 'באַנײַ די מיקראָפאָן־ליסטע',
              ),
              icon: const Icon(Icons.refresh),
              onPressed: _locked ? null : _refreshInputs,
            ),
          ],
        ),
        if (_inputListFailed)
          Text(l10n.pick(
            he: 'לא ניתן לטעון את רשימת המיקרופונים. נסו לרענן.',
            en: 'Could not load the microphone list. Try refreshing it.',
            yi: 'די מיקראָפאָן־ליסטע האָט זיך נישט געלאָדן. פּרוּווט זי באַנײַען.',
          )),
        Text(l10n.pick(
          he: 'כדי לשמוע באוזניות בלוטוס בזמן השימוש בפקודות, בחרו כאן את מיקרופון המחשב או מיקרופון USB, והשאירו את האוזניות כיציאת השמע ב־Windows.',
          en: 'To keep listening on Bluetooth headphones while using commands, select the computer’s microphone or a USB microphone here and keep the headphones as your Windows audio output.',
          yi: 'צו הערן ווייטער אין בלוטוט־אויערהערער בשעת איר ניצט באַפֿעלן, קלייבט דאָ דעם קאָמפּיוטערס מיקראָפאָן אָדער אַ USB־מיקראָפאָן. לאָזט די אויערהערער פֿאַרן קול אין Windows.',
        )),
      ],
    );
  }

  Widget _logSection() {
    final l10n = context.l10n;
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    String when(DateTime at) {
      final local = at.toLocal();
      final time =
          '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
      final today = local.year == now.year &&
          local.month == now.month &&
          local.day == now.day;
      return today ? time : '${local.day}.${local.month} $time';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!SoferTokens.of(context).blocks) const Divider(height: 32),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.pick(
                    he: 'יומן זיהוי',
                    en: 'Recognition log',
                    yi: 'דערקענונג־זשורנאַל'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            TextButton(
              onPressed: _log.isEmpty || _locked ? null : _clearLog,
              child: Text(
                  l10n.pick(he: 'נקה יומן', en: 'Clear log', yi: 'מעקט אויס')),
            ),
          ],
        ),
        Text(l10n.pick(
          he: 'מה נשמע בטיימר ומה נעשה בו, עד 50 שורות. השמע עצמו לא נשמר.',
          en: 'What the timer heard and what it did, up to 50 lines. No audio is kept.',
          yi: 'וואָס דער טײַמער האָט געהערט און וואָס ער האָט געטאָן, ביז 50 שורות. דער קול אַליין ווערט נישט אָפּגעהיט.',
        )),
        if (_log.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(l10n.pick(
              he: 'עוד לא נשמעו פקודות בטיימר.',
              en: 'No commands heard on the timer yet.',
              yi: 'מען האָט נאָך נישט געהערט קיין באַפֿעלן בײַם טײַמער.',
            )),
          )
        else
          for (final entry in _log.reversed)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (entry.kind) {
                final kind when kind == VoiceOutcome.applied.name =>
                  Icons.check_circle_outline,
                VoiceLogEntry.nearMiss => Icons.hearing,
                VoiceLogEntry.microphoneFailed => Icons.mic_off,
                VoiceLogEntry.microphoneBack => Icons.mic,
                _ => Icons.block,
              }),
              title: Text(voiceLogMessage(l10n, entry)),
              subtitle: Text([
                when(entry.at),
                if (entry.command case final command?) '״${command.phrase}״',
                if (voiceModelIncluded &&
                    entry.command != null &&
                    entry.kind != VoiceLogEntry.nearMiss)
                  entry.fromModel
                      ? l10n.pick(
                          he: 'המודל העברי',
                          en: 'Hebrew model',
                          yi: 'העברעישער מאָדעל')
                      : l10n.pick(
                          he: 'דוגמאות הקול',
                          en: 'Voice samples',
                          yi: 'קול־ביישפּילן'),
              ].join(' · ')),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(
          title: Text(l10n.pick(
              he: 'פקודות קוליות (ניסוי)',
              en: 'Voice commands (experimental)',
              yi: 'קול־באַפֿעלן (פּרוּוו)'))),
      body: SoferPage(
          maxWidth: SoferTokens.of(context).blocks ? 760 : double.infinity,
          child: ListView(
            padding: SoferTokens.of(context).blocks
                ? const EdgeInsets.symmetric(vertical: 8)
                : const EdgeInsets.all(16),
            children: soferGroups(
                context,
                [
                  Text(voiceModelIncluded
                      ? l10n.pick(
                          he: 'המודל העברי עובד במכשיר. אפשר לבדוק פקודה מיד. להפעלה בטיימר הקליטו שלוש דוגמאות לכל אחת משלוש הפקודות הראשונות.',
                          en: 'The Hebrew model runs on this device. You can test a command now. Record three examples of each of the first three phrases to use commands on the timer.',
                          yi: 'דער העברעישער מאָדעל אַרבעט אויפֿן מכשיר. מען קען גלײַך פּרובירן אַ באַפֿעל. כּדי צו ניצן באַפֿעלן בײַם טײַמער, נעמט אויף דרײַ ביישפּילן פֿון יעדן פֿון די ערשטע דרײַ זאַצן.')
                      : l10n.pick(
                          he: 'הקליטו שלוש דוגמאות לכל אחת משלוש הפקודות הראשונות, ואז בדקו את הזיהוי. '
                              'דוגמאות הקול והזיהוי נשארים במכשיר.',
                          en: 'Record three examples of each of the first three phrases, then try recognition. '
                              'Voice samples and recognition stay on this device.',
                          yi: 'נעמט אויף דרײַ ביישפּילן פֿון יעדן פֿון די ערשטע דרײַ זאַצן, און דערנאָך פּרובירט די דערקענונג. '
                              'די קול־ביישפּילן און די דערקענונג בלײַבן אויפֿן מכשיר.')),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(l10n.pick(
                      he: 'כל פקודה בטיימר נענית בצליל ובשורה בראש המסך: צלילים עולים להתחלת כתיבה, צלצול אחד לשורה, צלילים יורדים להפסקה, ושני צלילים נמוכים לביטול. צליל נמוך אומר שהפקודה נשמעה ולא בוצעה, וצליל רך אחד מבקש לומר אותה שוב. סמל המיקרופון בראש מסך הבית מראה אם התוכנה מקשיבה. באנדרואיד המסך נשאר דולק כל עוד הפקודות פעילות.',
                      en: 'Every command on the timer is answered with a sound and a line at the top of the screen: rising notes to start writing, one bell for a line, falling notes for a break, and two low notes for undo. A low tone means the command was heard and not carried out, and one soft note asks you to say it again. The microphone icon at the top of the home screen shows whether the app is listening. On Android the screen stays on while commands are on.',
                      yi: 'יעדער באַפֿעל בײַם טײַמער באַקומט אַ ענטפֿער מיט אַ קלאַנג און אַ שורה אויבן אויפֿן עקראַן: אַרויפֿגייענדיקע טענער צום אָנהייבן שרײַבן, איין גלעקל פֿאַר אַ שורה, אַראָפּגייענדיקע טענער פֿאַר אַ הפּסקה, און צוויי נידעריקע טענער פֿאַר בטל מאַכן. אַ נידעריקער טאָן מיינט אַז מען האָט געהערט דעם באַפֿעל און נישט דורכגעפֿירט, און איין ווייכער טאָן בעט אים צו זאָגן נאָכאַמאָל. דער מיקראָפֿאָן־צייכן אויבן אויפֿן הויפּט־עקראַן ווײַזט צי די אַפּ הערט זיך צו. אויף אַנדרויד בלײַבט דער עקראַן אָנגעצונדן ווען די באַפֿעלן זענען אָן.',
                    )),
                  ),
                  if (_result case final result?)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Semantics(liveRegion: true, child: Text(result)),
                    ),
                  if (SoferTokens.of(context).blocks) const Divider(),
                  if (profile == null && _result == null)
                    const Center(child: CircularProgressIndicator()),
                  if (profile != null) ...[
                    if (_chooseInput)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: _inputPicker(),
                      ),
                    for (final command in VoiceCommand.core)
                      _commandTile(profile, command),
                    if (SoferTokens.of(context).blocks) const Divider(),
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        l10n.pick(
                          he: 'פקודות נוספות (רשות)',
                          en: 'More commands (optional)',
                          yi: 'נאָך באַפֿעלן (ברירה)',
                        ),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    Text(voiceModelIncluded
                        ? l10n.pick(
                            he: '״${VoiceCommand.resume.phrase}״ מחזירה מהפסקה. ״${VoiceCommand.undo.phrase}״ מבטלת בתוך דקה את הפעולה הקולית האחרונה. המודל העברי מזהה אותן גם בלי הקלטות. דוגמאות משפרות את הזיהוי בקולכם.',
                            en: '“${VoiceCommand.resume.phrase}” returns from a break. “${VoiceCommand.undo.phrase}” undoes the last voice action within a minute. The Hebrew model recognizes both with no recordings; examples improve recognition of your voice.',
                            yi: '״${VoiceCommand.resume.phrase}״ ברענגט צוריק פֿון אַ הפּסקה. ״${VoiceCommand.undo.phrase}״ מאַכט בטל די לעצטע קול־פּעולה אין משך פֿון אַ מינוט. דער העברעישער מאָדעל דערקענט זיי אויך אָן אויפֿנאַמעס; ביישפּילן פֿאַרבעסערן די דערקענונג פֿון אײַער קול.',
                          )
                        : l10n.pick(
                            he: '״${VoiceCommand.resume.phrase}״ מחזירה מהפסקה. ״${VoiceCommand.undo.phrase}״ מבטלת בתוך דקה את הפעולה הקולית האחרונה. כל אחת פועלת אחרי שלוש דוגמאות.',
                            en: '“${VoiceCommand.resume.phrase}” returns from a break. “${VoiceCommand.undo.phrase}” undoes the last voice action within a minute. Each works once it has three examples.',
                            yi: '״${VoiceCommand.resume.phrase}״ ברענגט צוריק פֿון אַ הפּסקה. ״${VoiceCommand.undo.phrase}״ מאַכט בטל די לעצטע קול־פּעולה אין משך פֿון אַ מינוט. יעדער אַרבעט נאָך דרײַ ביישפּילן.',
                          )),
                    for (final command
                        in VoiceCommand.values.where((c) => c.optional))
                      _commandTile(profile, command),
                    if (SoferTokens.of(context).blocks) const Divider(),
                    FilledButton.tonalIcon(
                      onPressed:
                          !_locked && (profile.ready || voiceModelIncluded)
                              ? () => _capture()
                              : null,
                      icon: const Icon(Icons.hearing),
                      label: Text(l10n.pick(
                          he: 'בדוק פקודה',
                          en: 'Test a command',
                          yi: 'פּרובירט אַ באַפֿעל')),
                    ),
                    SwitchListTile(
                      value: profile.enabled,
                      onChanged: !_locked && profile.ready
                          ? (value) =>
                              _changeProfile(profile.withEnabled(value))
                          : null,
                      title: Text(l10n.pick(
                          he: 'הפעל פקודות במסך הטיימר',
                          en: 'Enable on the timer screen',
                          yi: 'ניצט באַפֿעלן אויפֿן טײַמער־עקראַן')),
                    ),
                    TextButton(
                      onPressed: !_locked &&
                              profile.samples.values
                                  .any((samples) => samples.isNotEmpty)
                          ? () => _changeProfile(VoiceCommandProfile.empty)
                          : null,
                      child: Text(l10n.pick(
                          he: 'מחק את דוגמאות הקול',
                          en: 'Delete voice samples',
                          yi: 'מעקט אויס אַלע קול־ביישפּילן')),
                    ),
                    if (SoferTokens.of(context).blocks) const Divider(),
                    _logSection(),
                  ],
                ],
                padding: const EdgeInsets.all(16)),
          )),
    );
  }
}
