// What the user wrote about an instance, as opposed to what the backend
// reports about it. Today that is a free-text note ("work VPN box, do not
// update"); groups and tags are the obvious next fields, which is why this is
// one JSON object per instance and not a bare string under a `Note_` key.
//
// Keyed by the instance's real name, not its label: a rename only changes
// `DistroName_` (see `renameInstanceDialog`), so the note stays with the
// instance it was written about.

import 'dart:convert';

import 'package:wsl2distromanager/api/wsl_host.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Preference key prefix. Listed in [distroPrefKeyPrefixes] so deleting an
/// instance drops its note with everything else.
const String instanceMetaPrefix = 'InstanceMeta_';

/// Longest note the editor accepts. A note is a reminder, not a document,
/// and the whole map is rewritten to the preferences file on every save.
const int instanceNoteMaxLength = 2000;

class InstanceMeta {
  const InstanceMeta({this.note = '', this.extra = const {}});

  /// Free text, possibly several lines. Empty means "no note".
  final String note;

  /// Keys this version does not know, kept so a newer app's fields (tags,
  /// a group) survive a round trip through this one.
  final Map<String, dynamic> extra;

  bool get isEmpty => note.trim().isEmpty && extra.isEmpty;

  /// The note's first non-empty line, for places with room for one line.
  String get noteSummary => note
      .split('\n')
      .map((line) => line.trim())
      .firstWhere((line) => line.isNotEmpty, orElse: () => '');

  InstanceMeta copyWith({String? note}) =>
      InstanceMeta(note: note ?? this.note, extra: extra);

  Map<String, dynamic> toJson() => {
        ...extra,
        if (note.trim().isNotEmpty) 'note': note,
      };

  /// Lenient: anything that is not a map reads as empty, and a non-string
  /// note is dropped rather than failing the whole object.
  static InstanceMeta fromJson(Object? raw) {
    if (raw is! Map) return const InstanceMeta();
    final map = Map<String, dynamic>.from(raw);
    final note = map.remove('note');
    return InstanceMeta(note: note is String ? note : '', extra: map);
  }

  static String _key(String instance, WslHost? host) =>
      (host ?? WslHost.current).key('$instanceMetaPrefix$instance');

  /// What is stored for [instance] on [host], or on the PC chosen now.
  static InstanceMeta read(String instance, [WslHost? host]) {
    final raw = prefs.getString(_key(instance, host));
    if (raw == null || raw.isEmpty) return const InstanceMeta();
    try {
      return fromJson(json.decode(raw));
    } catch (_) {
      return const InstanceMeta();
    }
  }

  /// Store [meta] for [instance]; an empty one removes the key, so clearing
  /// a note leaves nothing behind.
  static Future<void> write(String instance, InstanceMeta meta,
      [WslHost? host]) async {
    final key = _key(instance, host);
    if (meta.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, json.encode(meta.toJson()));
    }
  }

  /// Set just the note of [instance], keeping whatever else is stored.
  static Future<void> writeNote(String instance, String note,
      [WslHost? host]) {
    final trimmed = note.trim();
    return write(
        instance, read(instance, host).copyWith(note: trimmed), host);
  }
}
