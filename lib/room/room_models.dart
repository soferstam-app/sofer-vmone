import 'dart:convert';
import 'dart:ui' show Offset, Rect, Size;

/// One scribe in a shared-computer Scribe Room.
///
/// The name lives here rather than only inside the profile database so the
/// launcher and every window title can show it before the database is opened.
class ScribeRoomProfile {
  final String id;
  final String name;

  /// Whether this profile opens automatically when the room starts.
  ///
  /// Turning this off pauses the profile without deleting any data. The
  /// primary profile is never paused: it owns the room controls.
  final bool autoOpen;
  final DateTime createdAt;

  const ScribeRoomProfile({
    required this.id,
    required this.name,
    this.autoOpen = true,
    required this.createdAt,
  });

  bool get isPaused => !autoOpen;

  ScribeRoomProfile copyWith({String? name, bool? autoOpen}) =>
      ScribeRoomProfile(
        id: id,
        name: name ?? this.name,
        autoOpen: autoOpen ?? this.autoOpen,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'autoOpen': autoOpen,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ScribeRoomProfile.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final created = json['createdAt'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Scribe profile id is missing');
    }
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('Scribe profile name is missing');
    }
    final createdAt =
        created is String ? DateTime.tryParse(created) : null;
    if (createdAt == null) {
      throw const FormatException('Scribe profile date is missing');
    }
    return ScribeRoomProfile(
      id: id,
      name: name.trim(),
      autoOpen: json['autoOpen'] is bool ? json['autoOpen'] as bool : true,
      createdAt: createdAt,
    );
  }
}

/// Room-level management only: which scribes exist, who is primary, and who
/// opens automatically. Every work and preference setting belongs to the
/// individual scribe database.
class ScribeRoomConfig {
  static const int schemaVersion = 1;

  final bool enabled;
  final String? primaryId;
  final List<ScribeRoomProfile> profiles;

  const ScribeRoomConfig({
    required this.enabled,
    required this.primaryId,
    required this.profiles,
  });

  static const ScribeRoomConfig disabled = ScribeRoomConfig(
    enabled: false,
    primaryId: null,
    profiles: [],
  );

  ScribeRoomProfile? get primary {
    final id = primaryId;
    if (id == null) return null;
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  ScribeRoomProfile? byId(String id) {
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  bool isPrimary(String profileId) => primaryId == profileId;

  /// Profiles that should have a window now. A paused profile is skipped,
  /// except for the primary profile, which always keeps its room controls.
  List<ScribeRoomProfile> get autoOpenProfiles => [
        for (final profile in profiles)
          if (profile.id == primaryId || profile.autoOpen) profile,
      ];

  List<ScribeRoomProfile> get pausedProfiles =>
      [for (final profile in profiles) if (profile.isPaused) profile];

  ScribeRoomConfig copyWith({
    bool? enabled,
    String? primaryId,
    List<ScribeRoomProfile>? profiles,
  }) =>
      ScribeRoomConfig(
        enabled: enabled ?? this.enabled,
        primaryId: primaryId ?? this.primaryId,
        profiles: profiles ?? this.profiles,
      );

  ScribeRoomConfig normalized() {
    final primary = this.primary;
    if (!enabled) {
      return ScribeRoomConfig(
        enabled: false,
        primaryId: primaryId,
        profiles: profiles,
      );
    }
    if (primary == null) {
      throw const FormatException('Room primary profile is missing');
    }
    final seenIds = <String>{};
    final seenNames = <String>{};
    final fixed = <ScribeRoomProfile>[];
    for (final profile in profiles) {
      if (!seenIds.add(profile.id)) {
        throw const FormatException('Duplicate scribe profile id');
      }
      if (!seenNames.add(profile.name.trim().toLowerCase())) {
        throw const FormatException('Duplicate scribe profile name');
      }
      fixed.add(profile.id == primary.id && !profile.autoOpen
          ? profile.copyWith(autoOpen: true)
          : profile);
    }
    return ScribeRoomConfig(
      enabled: true,
      primaryId: primary.id,
      profiles: fixed,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'enabled': enabled,
        'primaryId': primaryId,
        'profiles': [for (final p in profiles) p.toJson()],
      };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory ScribeRoomConfig.fromJson(Map<String, dynamic> json) {
    final rawProfiles = json['profiles'];
    if (rawProfiles is! List) {
      throw const FormatException('Room profiles are missing');
    }
    final profiles = <ScribeRoomProfile>[];
    for (final item in rawProfiles) {
      if (item is! Map) throw const FormatException('Bad room profile');
      profiles.add(
          ScribeRoomProfile.fromJson(Map<String, dynamic>.from(item)));
    }
    final primaryId = json['primaryId'];
    return ScribeRoomConfig(
      enabled: json['enabled'] == true,
      primaryId: primaryId is String && primaryId.isNotEmpty ? primaryId : null,
      profiles: profiles,
    ).normalized();
  }

  factory ScribeRoomConfig.decode(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) throw const FormatException('Bad room config');
    return ScribeRoomConfig.fromJson(Map<String, dynamic>.from(decoded));
  }
}

/// Pure tile arithmetic for the shared desktop. Two profiles sit side by side;
/// four prefer a 2x2 grid over four narrow columns; a display too small to
/// satisfy the comfort floor still gets complete non-overlapping rectangles.
class ScribeRoomLayout {
  const ScribeRoomLayout._();

  static const double comfortableTileWidth = 420;
  static const double comfortableTileHeight = 520;

  static List<Rect> tiles({
    required Size available,
    required int count,
    Offset origin = Offset.zero,
    double gap = 0,
  }) {
    if (count <= 0 || available.width <= 0 || available.height <= 0) {
      return const [];
    }
    final usableWidth = (available.width - gap * (count - 1)).clamp(1.0, double.infinity);
    var bestColumns = 1;
    var bestRows = count;
    var bestScore = -1.0;
    for (var columns = 1; columns <= count; columns++) {
      final rows = (count / columns).ceil();
      final tileWidth = (available.width - gap * (columns - 1)) / columns;
      final tileHeight = (available.height - gap * (rows - 1)) / rows;
      if (tileWidth <= 0 || tileHeight <= 0) continue;
      final fits = tileWidth >= comfortableTileWidth &&
          tileHeight >= comfortableTileHeight;
      // A layout that meets the comfort floor always wins. Inside that set,
      // maximise the smaller dimension so a 2x2 grid beats four thin columns.
      final score = (fits ? 100000.0 : 0.0) +
          (tileWidth < tileHeight ? tileWidth : tileHeight);
      if (score > bestScore) {
        bestScore = score;
        bestColumns = columns;
        bestRows = rows;
      }
    }
    if (bestScore < 0) {
      // Degenerate gap: fall back to a plain grid with no gap.
      final columns = count == 1 ? 1 : (available.width / comfortableTileWidth).floor().clamp(1, count);
      bestColumns = columns;
      bestRows = (count / columns).ceil();
      final tileWidth = available.width / bestColumns;
      final tileHeight = available.height / bestRows;
      return [
        for (var i = 0; i < count; i++)
          Rect.fromLTWH(
            origin.dx + (i % bestColumns) * tileWidth,
            origin.dy + (i ~/ bestColumns) * tileHeight,
            tileWidth,
            tileHeight,
          ),
      ];
    }
    final tileWidth = usableWidth / bestColumns;
    final tileHeight = (available.height - gap * (bestRows - 1)) / bestRows;
    return [
      for (var i = 0; i < count; i++)
        Rect.fromLTWH(
          origin.dx + (i % bestColumns) * (tileWidth + gap),
          origin.dy + (i ~/ bestColumns) * (tileHeight + gap),
          tileWidth,
          tileHeight,
        ),
    ];
  }
}
