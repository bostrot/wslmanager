import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/wsl_errors.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// Where the archive of a move is that has not finished: written before the
/// old instance is unregistered, shown at the next start of the app.
///
/// The newest note is the pair of keys the app always used. An earlier one,
/// of a move that failed, waits in [_earlier]: it is about another archive,
/// so a later move must not replace or clear it.
class MoveNote {
  const MoveNote(this.distro, this.archive);

  final String distro;
  final String archive;

  static const String _distro = 'MoveOp_Distro';
  static const String _archive = 'MoveOp_BackupPath';

  /// Name and archive in turn.
  static const String _earlier = 'MoveOp_Earlier';

  /// Every note there is, the oldest first.
  static List<MoveNote> all() {
    final earlier = prefs.getStringList(_earlier) ?? const [];
    final distro = prefs.getString(_distro);
    final archive = prefs.getString(_archive);
    return [
      for (var i = 0; i + 1 < earlier.length; i += 2)
        MoveNote(earlier[i], earlier[i + 1]),
      if (distro != null && archive != null) MoveNote(distro, archive),
    ];
  }

  Future<void> save() => _change((notes) => [...notes, this]);

  Future<void> clear() => _change((notes) =>
      notes.where((note) => note.archive != archive).toList());

  static Future<void> _last = Future.value();

  /// One change after another: each writes the whole list back, so two at the
  /// same time would lose a note.
  static Future<void> _change(
      List<MoveNote> Function(List<MoveNote> notes) change) {
    final result = _last.then((_) => _write(change(all())));
    _last = result.catchError((_) {});
    return result;
  }

  static Future<void> _write(List<MoveNote> notes) async {
    if (notes.isEmpty) {
      await prefs.remove(_distro);
      await prefs.remove(_archive);
      await prefs.remove(_earlier);
      return;
    }
    final last = notes.removeLast();
    await prefs.setStringList(_earlier, [
      for (final note in notes) ...[note.distro, note.archive]
    ]);
    await prefs.setString(_distro, last.distro);
    await prefs.setString(_archive, last.archive);
  }
}

/// A move that stopped after its export: the archive may be all there is.
class MoveArchiveKept extends WslFailure {
  const MoveArchiveKept(this.note, String details) : super(details: details);

  final MoveNote note;

  @override
  String get explanation =>
      'movearchivekept-text'.i18n([note.distro, note.archive]);

  @override
  String toString() => '$message ($details; ${note.archive})';
}

/// An import under a name that is taken.
class InstanceExists extends WslFailure {
  const InstanceExists(String name) : super(details: name);

  @override
  String get explanation => 'distroexists-text'.i18n();
}
