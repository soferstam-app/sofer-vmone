import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../logic/save_user_file.dart';
import '../storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/sofer_widgets.dart';
import '../widgets/feedback.dart';
import 'room_models.dart';
import 'scribe_room_backup.dart';
import 'scribe_room_repository.dart';
import 'scribe_room_runtime.dart';

/// Settings for the shared computer. Enabling creates the primary profile
/// from the current installation's data; managing profiles is primary-only.
class ScribeRoomSettingsScreen extends StatefulWidget {
  final ScribeRoomRepository? repository;
  final ScribeRoomConfig? initialConfig;

  const ScribeRoomSettingsScreen({
    super.key,
    this.repository,
    this.initialConfig,
  });

  @override
  State<ScribeRoomSettingsScreen> createState() =>
      _ScribeRoomSettingsScreenState();
}

class _ScribeRoomSettingsScreenState extends State<ScribeRoomSettingsScreen> {
  late Future<ScribeRoomConfig> _configFuture;
  ScribeRoomRepository? _repository;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialConfig != null) {
      _configFuture = Future.value(widget.initialConfig);
    } else {
      _load();
    }
  }

  void _load() {
    _configFuture = (widget.repository != null
            ? Future.value(widget.repository!)
            : ScribeRoomRuntime.repositoryForSettings())
        .then((repo) async {
      _repository = repo;
      return repo.load();
    });
  }

  Future<ScribeRoomRepository> _repo() async {
    final current = _repository ?? widget.repository;
    if (current != null) return current;
    return ScribeRoomRuntime.repositoryForSettings();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    setState(_load);
  }

  Future<String?> _askName({
    required String title,
    required String confirmLabel,
    String initial = '',
    String? hint,
    String? note,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (note != null) ...[
              Text(note, style: const TextStyle(height: 1.5)),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 40,
              decoration: InputDecoration(hintText: hint),
              textInputAction: TextInputAction.done,
              onSubmitted: (value) => Navigator.pop(dialogContext, value),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return null;
    final clean = result.trim();
    if (clean.isEmpty) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'יש להזין שם סופר',
            en: 'Enter a scribe name',
            yi: 'מען אַרייַנשרייַבן אַ סופר־נאָמען',
          ),
        );
      }
      return null;
    }
    return clean;
  }

  Future<void> _showEnableSetup() async {
    if (_busy) return;
    final repo = await _repo();
    final existing = await repo.load();
    if (existing.enabled) {
      await _reload();
      return;
    }
    final primaryDefault = (await StorageService().getSoferName()).trim();
    if (!mounted) return;
    final names = await showDialog<({String primary, List<String> others})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EnableRoomDialog(
        initialPrimaryName: primaryDefault.isEmpty ? '' : primaryDefault,
      ),
    );
    if (names == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final recovery = await StorageService().exportRecoveryData();
      final raw = recovery['preferences'];
      final snapshot = <String, Object?>{};
      if (raw is Map) {
        for (final entry in raw.entries) {
          if (entry.key is String) snapshot[entry.key as String] = entry.value;
        }
      }
      await repo.enableRoom(
        primaryName: names.primary,
        additionalNames: names.others,
        legacySnapshot: snapshot,
      );
      if (!mounted) return;
      showAppSuccess(
        context,
        context.l10n.pick(
          he: 'חדר הסופרים הופעל. התוכנה תיפתח מחדש עם החלונות של כל הסופרים.',
          en: 'Scribe Room is enabled. The app will reopen with every scribe’s window.',
          yi: 'חדר סופרים איז אַקטיווירט. די אַפּ וועט ווידער עפענען מיט יעדנס פֿענצטער.',
        ),
      );
      await ScribeRoomRuntime.relaunch();
    } catch (error) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'הפעלת חדר הסופרים לא הושלמה: $error',
            en: 'Could not enable Scribe Room: $error',
            yi: 'חדר סופרים איז נישט אַקטיווירט געוואָרן: $error',
          ),
        );
      }
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backupWholeRoom() async {
    if (_busy || !ScribeRoomRuntime.isPrimary) return;
    setState(() => _busy = true);
    try {
      final repo = await _repo();
      final bytes = await ScribeRoomBackup.exportZip(repo);
      if (!mounted) return;
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(RegExp(r'[^0-9]'), '')
          .substring(0, 12);
      final path = await saveUserFile(
        dialogTitle: context.l10n.pick(
          he: 'שמירת גיבוי חדר סופרים',
          en: 'Save Scribe Room backup',
          yi: 'אויפֿהיטן חדר־סופרים־באַקאַפּ',
        ),
        fileName: 'sofer-vmone-scribe-room-$stamp.zip',
        bytes: bytes,
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (!mounted) return;
      if (path != null) {
        showAppSuccess(
          context,
          context.l10n.pick(
            he: 'גיבוי חדר הסופרים נשמר. בקובץ יש גיבוי תקני לכל סופר.',
            en: 'Scribe Room backup saved. The file contains a standard backup for every scribe.',
            yi: 'חדר־סופרים־באַקאַפּ איז אָפּגעהיט. די טעקע האָט אַ נאָרמאַל באַקאַפּ פֿאַר יעדן סופר.',
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'גיבוי חדר הסופרים לא נוצר: $error',
            en: 'Could not create the Scribe Room backup: $error',
            yi: 'חדר־סופרים־באַקאַפּ איז נישט געשאַפֿן געוואָרן: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addProfile() async {
    if (_busy || !ScribeRoomRuntime.isPrimary) return;
    final name = await _askName(
      title: context.l10n
          .pick(he: 'הוספת סופר', en: 'Add scribe', yi: 'צולייגן אַ סופר'),
      confirmLabel: context.l10n.pick(he: 'הוסף', en: 'Add', yi: 'צולייגן'),
      hint: context.l10n
          .pick(he: 'שם הסופר', en: 'Scribe name', yi: 'סופר־נאָמען'),
    );
    if (name == null) return;
    setState(() => _busy = true);
    try {
      final repo = await _repo();
      await repo.addProfile(name,
          asPrimary: true, openStore: ScribeRoomRuntime.profileStore);
      await ScribeRoomRuntime.arrangeTiles();
      await _reload();
    } catch (error) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'לא ניתן להוסיף את הסופר: $error',
            en: 'Could not add the scribe: $error',
            yi: 'דער סופר קען נישט ווערן צוגעגעבן: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renameProfile(ScribeRoomProfile profile) async {
    if (_busy || !ScribeRoomRuntime.isPrimary) return;
    final name = await _askName(
      title: context.l10n.pick(
          he: 'שינוי שם סופר', en: 'Rename scribe', yi: 'ענדערן סופר־נאָמען'),
      confirmLabel: context.l10n.pick(he: 'שמור', en: 'Save', yi: 'אויפֿהיטן'),
      initial: profile.name,
    );
    if (name == null || name == profile.name) return;
    setState(() => _busy = true);
    try {
      final repo = await _repo();
      await repo.renameProfile(profile.id, name,
          asPrimary: true, openStore: ScribeRoomRuntime.profileStore);
      if (ScribeRoomRuntime.currentProfile?.id == profile.id) {
        await ScribeRoomRuntime.updateCurrentProfileName(name);
      }
      await _reload();
    } catch (error) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'שינוי השם לא הושלם: $error',
            en: 'Could not rename the scribe: $error',
            yi: 'דער נאָמען איז נישט געביטן געוואָרן: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setAutoOpen(ScribeRoomProfile profile, bool value) async {
    if (_busy || !ScribeRoomRuntime.isPrimary || profile.id == _primaryId) {
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = await _repo();
      await repo.setAutoOpen(profile.id, value, asPrimary: true);
      if (!value) {
        await ScribeRoomRuntime.closeProfileWindow(profile.id);
      }
      await _reload();
    } catch (error) {
      if (mounted) {
        showAppError(
          context,
          context.l10n.pick(
            he: 'לא ניתן לשנות את מצב הסופר: $error',
            en: 'Could not change the scribe status: $error',
            yi: 'דעם סופר־מצב קען מען נישט ענדערן: $error',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _primaryId;

  @override
  Widget build(BuildContext context) {
    final t = SoferTokens.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n
            .pick(he: 'חדר סופרים', en: 'Scribe Room', yi: 'חדר סופרים')),
      ),
      body: FutureBuilder<ScribeRoomConfig>(
        future: _configFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(context.l10n.pick(
                  he: 'לא ניתן לקרוא את הגדרות החדר: ${snapshot.error}',
                  en: 'Could not read the room settings: ${snapshot.error}',
                  yi: 'די חדר־אײַנשטעלונגען קענען נישט געלייענט ווערן: ${snapshot.error}',
                )),
              ),
            );
          }
          final config = snapshot.data;
          if (config == null) {
            return const Center(child: CircularProgressIndicator());
          }
          _primaryId = config.primaryId;
          final body = config.enabled
              ? _enabledBody(context, t, config)
              : _disabledBody(context, t);
          return t.blocks ? SoferPage(child: body) : body;
        },
      ),
    );
  }

  Widget _disabledBody(BuildContext context, SoferTokens t) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          context.l10n.pick(
            he: 'חדר סופרים',
            en: 'Scribe Room',
            yi: 'חדר סופרים',
          ),
          style: TextStyle(
            fontFamily: t.numeralFamily,
            fontSize: 30,
            fontWeight: FontWeight.w700,
            color: t.ink,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          context.l10n.pick(
            he: 'כמה סופרים על מחשב אחד, כל אחד עם מסד נתונים נפרד, הגדרות אישיות משלו, שם גדול משלו וחלון נפרד. הנתונים הקיימים יועברו לסופר הראשי, ושאר הסופרים יתחילו ריקים.',
            en: 'Several scribes on one computer, each with a separate database, personal settings, a large name, and a separate window. Existing data moves to the primary scribe; other scribes start empty.',
            yi: 'עטלעכע סופרים אויף איין קאָמפּיוטער, יעדער מיט אַ באַזונדער דאַטנבאַזע, פּערזענלעכע אײַנשטעלונגען, אַ גרויסער נאָמען און אַ באַזונדער פֿענצטער. די ביזיקע דאַטן ווערן איבערגעגעבן צום הויפּט־סופר; די איבעריקע סופרים הייבן אָן ליידיק.',
          ),
          style: TextStyle(fontSize: 16, height: 1.6, color: t.ink),
        ),
        const SizedBox(height: 16),
        Text(
          context.l10n.pick(
            he: 'לפני ההפעלה נשמר עותק של הנתונים הקיימים. אין צורך בקוד או בסיסמה — זה מחשב משותף.',
            en: 'Before enabling, a copy of the current data is kept. No password is needed — this is a shared computer.',
            yi: 'פֿאַר דער אַקטיווירונג ווערט אַ קאָפּיע פֿון די ביזיקע דאַטן געהיט. קיין פּאַראָל פעלט נישט — דאָס איז אַ געמיינזאַמער קאָמפּיוטער.',
          ),
          style: TextStyle(fontSize: 14, height: 1.5, color: t.inkMuted),
        ),
        const SizedBox(height: 12),
        Text(
          context.l10n.pick(
            he: 'פקודות קוליות אינן פועלות בחדר סופרים.',
            en: 'Voice commands do not work in a Scribe Room.',
            yi: 'קול־באַפֿעלן אַרבעטן נישט אין אַ חדר סופרים.',
          ),
          style: TextStyle(fontSize: 14, height: 1.5, color: t.inkMuted),
        ),
        const SizedBox(height: 28),
        FilledButton.icon(
          key: const ValueKey('scribe-room-enable'),
          onPressed: _busy ? null : _showEnableSetup,
          icon: const Icon(Icons.groups_outlined),
          label: Text(context.l10n.pick(
            he: 'הפעלת חדר סופרים',
            en: 'Enable Scribe Room',
            yi: 'אַקטיווירן חדר סופרים',
          )),
        ),
      ],
    );
  }

  Widget _enabledBody(
      BuildContext context, SoferTokens t, ScribeRoomConfig config) {
    final isPrimary = ScribeRoomRuntime.isPrimary;
    final primary = config.primary;
    final profiles = config.profiles;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                context.l10n.pick(
                  he: 'חדר סופרים פעיל',
                  en: 'Scribe Room is active',
                  yi: 'חדר סופרים איז אַקטיוו',
                ),
                style: TextStyle(
                  fontFamily: t.numeralFamily,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
            ),
            Text(
              context.l10n.pick(
                he: '${profiles.length} סופרים',
                en: '${profiles.length} scribes',
                yi: '${profiles.length} סופרים',
              ),
              style: TextStyle(fontSize: 15, color: t.inkMuted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          isPrimary
              ? context.l10n.pick(
                  he: 'אתה הסופר הראשי. הגדרות העבודה של כל סופר נפרדות לגמרי; כאן מנהלים רק מי פתוח ומי מושהה.',
                  en: 'You are the primary scribe. Every scribe’s work settings are completely separate; here you only manage who is open and who is paused.',
                  yi: 'דו ביסט דער הויפּט־סופר. יעדנס אַרבעט־אײַנשטעלונגען זענען צו גאַנץ באַזונדערט; דאָ פֿירט מען בלויז ווער עס איז אָפֿן און ווער איז אָפּגעשטעלט.',
                )
              : context.l10n.pick(
                  he: 'רק הסופר הראשי (${primary?.name ?? ''}) מנהל את חדר הסופרים. אפשר לראות כאן מי פעיל ומי מושהה.',
                  en: 'Only the primary scribe (${primary?.name ?? ''}) manages the Scribe Room. Here you can see who is active and who is paused.',
                  yi: 'נאָר דער הויפּט־סופר (${primary?.name ?? ''}) פֿירט דעם חדר סופרים. דאָ קען מען זען ווער איז אַקטיוו און ווער איז אָפּגעשטעלט.',
                ),
          style: TextStyle(fontSize: 14, height: 1.5, color: t.inkMuted),
        ),
        if (isPrimary) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('scribe-room-open-all'),
                onPressed: _busy
                    ? null
                    : () async {
                        await ScribeRoomRuntime.restoreAll();
                      },
                icon: const Icon(Icons.grid_view_outlined, size: 19),
                label: Text(context.l10n.pick(
                    he: 'הצג את כל הסופרים',
                    en: 'Show all scribes',
                    yi: 'ווײַזן אַלע סופרים')),
              ),
              OutlinedButton.icon(
                key: const ValueKey('scribe-room-arrange'),
                onPressed: _busy
                    ? null
                    : () async {
                        await ScribeRoomRuntime.arrangeTiles();
                      },
                icon: const Icon(Icons.dashboard_customize_outlined, size: 19),
                label: Text(context.l10n.pick(
                    he: 'סדר מחדש לאריחים',
                    en: 'Retile windows',
                    yi: 'צוריק אָרדענען אין קעסטעלעך')),
              ),
              OutlinedButton.icon(
                key: const ValueKey('scribe-room-only-me'),
                onPressed: _busy
                    ? null
                    : () async {
                        final hidden = await ScribeRoomRuntime.minimizeOthers();
                        if (!context.mounted) return;
                        showAppNote(
                          context,
                          hidden == 0
                              ? context.l10n.pick(
                                  he: 'אין חלונות פתוחים של סופרים אחרים',
                                  en: 'No other scribe windows are open',
                                  yi: 'קיין אַנדערע סופר־פֿענצטער זענען נישט אָפֿן',
                                )
                              : context.l10n.pick(
                                  he: '$hidden חלונות הוסתרו. הטיימרים שלהם ממשיכים לרוץ.',
                                  en: '$hidden windows were hidden. Their timers keep running.',
                                  yi: '$hidden פֿענצטער זענען פֿאַרבאָרגן געוואָרן. זייערע טיימערס לויפֿן ווײַטער.',
                                ),
                        );
                      },
                icon: const Icon(Icons.visibility_off_outlined, size: 19),
                label: Text(context.l10n.pick(
                    he: 'הצג רק אותי',
                    en: 'Show only me',
                    yi: 'ווײַזן נאָר מיר')),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        for (final profile in profiles) ...[
          _profileCard(context, t, config, profile, isPrimary),
          const SizedBox(height: 10),
        ],
        if (isPrimary) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                key: const ValueKey('scribe-room-add-profile'),
                onPressed: _busy ? null : _addProfile,
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: Text(context.l10n.pick(
                  he: 'הוסף סופר',
                  en: 'Add scribe',
                  yi: 'צולייגן אַ סופר',
                )),
              ),
              OutlinedButton.icon(
                key: const ValueKey('scribe-room-backup-all'),
                onPressed: _busy ? null : _backupWholeRoom,
                icon: const Icon(Icons.folder_zip_outlined),
                label: Text(context.l10n.pick(
                  he: 'גיבוי כל החדר',
                  en: 'Back up all scribes',
                  yi: 'באַקאַפּ פֿון גאַנצן חדר',
                )),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.pick(
              he: 'הגיבוי המלא הוא קובץ ZIP אחד עם קובץ גיבוי תקני לכל סופר ועם הגדרות החדר. אפשר לשחזר כל סופר בנפרד דרך „שחזור מקובץ גיבוי”.',
              en: 'The full backup is one ZIP with a standard backup for each scribe and the room settings. Each scribe can be restored separately through “Restore from backup file”.',
              yi: 'דער גאַנצער באַקאַפּ איז איין ZIP־טעקע מיט אַ נאָרמאַל באַקאַפּ פֿאַר יעדן סופר און די חדר־אײַנשטעלונגען. יעדער סופר קען ווערן באַזונדער צוריקגעשטעלט דורך „צוריקשטעלן פֿון באַקאַפּ־טעקע”.',
            ),
            style: TextStyle(fontSize: 12, height: 1.4, color: t.inkMuted),
          ),
        ],
      ],
    );
  }

  Widget _profileCard(
    BuildContext context,
    SoferTokens t,
    ScribeRoomConfig config,
    ScribeRoomProfile profile,
    bool isPrimary,
  ) {
    final isRoomPrimary = config.isPrimary(profile.id);
    final paused = !isRoomPrimary && profile.isPaused;
    return Container(
      decoration: BoxDecoration(
        color: t.paper,
        border: Border.all(color: t.rule),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  profile.name,
                  style: TextStyle(
                    fontFamily: t.numeralFamily,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: paused ? t.inkMuted : t.ink,
                  ),
                ),
              ),
              if (isRoomPrimary)
                _badge(context, t,
                    context.l10n.pick(he: 'ראשי', en: 'Primary', yi: 'הויפּט')),
              if (paused)
                _badge(
                    context,
                    t,
                    context.l10n
                        .pick(he: 'מושהה', en: 'Paused', yi: 'אָפּגעשטעלט')),
            ],
          ),
          const SizedBox(height: 8),
          if (isPrimary) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _renameProfile(profile),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(context.l10n
                      .pick(he: 'שנה שם', en: 'Rename', yi: 'ענדערן נאָמען')),
                ),
                if (!isRoomPrimary)
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => ScribeRoomRuntime.openProfile(profile.id),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(context.l10n.pick(
                        he: 'פתח חלון',
                        en: 'Open window',
                        yi: 'עפֿענען פֿענצטער')),
                  ),
                if (!isRoomPrimary)
                  Switch(
                    value: profile.autoOpen,
                    onChanged:
                        _busy ? null : (value) => _setAutoOpen(profile, value),
                  ),
                if (!isRoomPrimary)
                  Text(
                    context.l10n.pick(
                      he: profile.autoOpen
                          ? 'נפתח אוטומטית'
                          : 'מושהה — לא ייפתח אוטומטית',
                      en: profile.autoOpen
                          ? 'Opens automatically'
                          : 'Paused — will not open automatically',
                      yi: profile.autoOpen
                          ? 'עפֿנט זיך אויטאָמאַטיש'
                          : 'אָפּגעשטעלט — עפֿנט זיך נישט אויטאָמאַטיש',
                    ),
                    style: TextStyle(fontSize: 13, color: t.inkMuted),
                  ),
              ],
            ),
          ] else
            Text(
              context.l10n.pick(
                he: 'ההגדרות האישיות של הסופר נשמרות במסד הנתונים שלו.',
                en: 'This scribe’s personal settings live in their own database.',
                yi: 'דעם סופר׳ס פּערזענלעכע אײַנשטעלונגען געפֿינען זיך אין זײַן אייגענער דאַטנבאַזע.',
              ),
              style: TextStyle(fontSize: 13, color: t.inkMuted),
            ),
        ],
      ),
    );
  }

  Widget _badge(BuildContext context, SoferTokens t, String text) => Container(
        margin: const EdgeInsetsDirectional.only(start: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          border: Border.all(color: t.rule),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: TextStyle(fontSize: 12, color: t.inkMuted)),
      );
}

class _EnableRoomDialog extends StatefulWidget {
  final String initialPrimaryName;
  const _EnableRoomDialog({required this.initialPrimaryName});

  @override
  State<_EnableRoomDialog> createState() => _EnableRoomDialogState();
}

class _EnableRoomDialogState extends State<_EnableRoomDialog> {
  late final TextEditingController _primary;
  final List<TextEditingController> _others = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _primary = TextEditingController(text: widget.initialPrimaryName);
  }

  @override
  void dispose() {
    _primary.dispose();
    for (final controller in _others) {
      controller.dispose();
    }
    super.dispose();
  }

  void _addField() {
    setState(() => _others.add(TextEditingController()));
  }

  void _removeField(int index) {
    setState(() {
      _others.removeAt(index).dispose();
    });
  }

  void _submit() {
    final primary = _primary.text.trim();
    final others = <String>[];
    for (final controller in _others) {
      final value = controller.text.trim();
      if (value.isNotEmpty) others.add(value);
    }
    if (primary.isEmpty) {
      setState(() => _error = context.l10n.pick(
          he: 'יש להזין שם לסופר הראשי',
          en: 'Enter the primary scribe’s name',
          yi: 'אַרייַנשרייַבן אַ נאָמען פֿאַר דעם הויפּט־סופר'));
      return;
    }
    final seen = <String>{primary.toLowerCase()};
    for (final name in others) {
      if (!seen.add(name.toLowerCase())) {
        setState(() => _error = context.l10n.pick(
            he: 'שם הסופר "$name" חוזר על עצמו',
            en: 'The scribe name "$name" is repeated',
            yi: 'דער סופר־נאָמען "$name" איז איבערגעחזרט'));
        return;
      }
    }
    Navigator.pop(context, (primary: primary, others: others));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.pick(
          he: 'הפעלת חדר סופרים',
          en: 'Enable Scribe Room',
          yi: 'אַקטיווירן חדר סופרים')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  context.l10n.pick(
                    he: 'הסופר הראשי מנהל את החדר בלבד; כל סופר יקבל מסד נתונים נפרד וההגדרות האישיות שלו יישמרו בנפרד. אפשר להוסיף סופרים גם אחר כך.',
                    en: 'The primary scribe only manages the room; every scribe gets a separate database and personal settings. More scribes can be added later.',
                    yi: 'דער הויפּט־סופר פֿירט נאָר דעם חדר; יעדער סופר באַקומט אַ באַזונדערע דאַטנבאַזע און זײַנע פּערזענלעכע אײַנשטעלונגען. מער סופרים קען מען שפּעטער צולייגן.',
                  ),
                  style: const TextStyle(height: 1.5)),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('scribe-room-primary-name'),
                controller: _primary,
                autofocus: true,
                maxLength: 40,
                decoration: InputDecoration(
                  labelText: context.l10n.pick(
                      he: 'שם הסופר הראשי',
                      en: 'Primary scribe name',
                      yi: 'נאָמען פֿון הויפּט־סופר'),
                ),
              ),
              for (var i = 0; i < _others.length; i++)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _others[i],
                        maxLength: 40,
                        decoration: InputDecoration(
                          labelText: context.l10n.pick(
                              he: 'שם סופר ${i + 2}',
                              en: 'Scribe ${i + 2} name',
                              yi: 'נאָמען פֿון סופר ${i + 2}'),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _removeField(i),
                      tooltip: context.l10n
                          .pick(he: 'הסר', en: 'Remove', yi: 'אַראָפּנעמען'),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(
                    _error!,
                    style: TextStyle(
                        color: SoferTokens.of(context).danger, fontSize: 13),
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('scribe-room-add-another'),
                  onPressed: _addField,
                  icon: const Icon(Icons.add),
                  label: Text(context.l10n.pick(
                      he: 'הוסף סופר נוסף',
                      en: 'Add another scribe',
                      yi: 'צולייגן נאָך אַ סופר')),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('scribe-room-enable-confirm'),
          onPressed: _submit,
          child: Text(context.l10n.pick(
              he: 'הפעל והפעל מחדש',
              en: 'Enable and restart',
              yi: 'אַקטיווירן און ווידער אָנהייבן')),
        ),
      ],
    );
  }
}
