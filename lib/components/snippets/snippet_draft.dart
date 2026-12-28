import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:re_editor/re_editor.dart';
import 'package:wsl2distromanager/api/quick_actions.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// The distros the community repo's scripts declare.
const List<String> kKnownDistros = [
  'Debian',
  'Ubuntu',
  'Alpine',
  'Fedora',
  'Arch',
];

/// A snippet being written: the fields of the community repo's `info.yml`
/// and the script.
class SnippetDraft extends ChangeNotifier {
  SnippetDraft(this.existing) {
    final existing = this.existing;
    if (existing != null) {
      name.text = existing.name;
      description.text = existing.description;
      if (existing.version.isNotEmpty) version.text = existing.version;
      author.text = existing.author;
      if (existing.license.isNotEmpty) license.text = existing.license;
      git.text = existing.git;
      content.text = existing.content;
      final raw = existing.distro;
      if (raw is List) {
        distros.addAll(raw.map((e) => e.toString().trim()));
      } else if (raw is String && raw.trim().isNotEmpty) {
        distros.add(raw.trim());
      }
    }
    if (author.text.isEmpty) {
      author.text = prefs.getString('SnippetAuthor') ?? '';
    }
    _saved = _print();
    for (final field in _fields) {
      field.addListener(_typed);
    }
    content.addListener(_typed);
  }

  /// The snippet being edited, or null when writing a new one.
  final QuickActionItem? existing;

  final name = TextEditingController();
  final description = TextEditingController();
  final version = TextEditingController(text: '1.0.0');
  final author = TextEditingController();
  final license = TextEditingController(text: 'MIT');
  final git = TextEditingController();
  final content = CodeLineEditingController();
  final Set<String> distros = {};

  List<TextEditingController> get _fields =>
      [name, description, version, author, license, git];

  /// What Save is waiting for.
  String? error;

  late String _saved;
  late String _last = _saved;

  String _print() => '${build().toYamlString()}\n${content.text}';

  /// Whether leaving would lose something.
  bool get isDirty => _print() != _saved;

  /// Also called for a mere move of the cursor.
  void _typed() {
    final now = _print();
    if (now == _last) return;
    _last = now;
    notifyListeners();
  }

  void setDistro(String distro, bool on) {
    on ? distros.add(distro) : distros.remove(distro);
    _typed();
  }

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  QuickActionItem build() => QuickActionItem(
        name: name.text.trim(),
        description: description.text.trim(),
        version: version.text.trim(),
        author: author.text.trim(),
        license: license.text.trim(),
        git: git.text.trim(),
        distro: distros.length == 1 ? distros.first : distros.toList(),
        // Carried over rather than rebuilt: the editor has no field for the
        // `env:` block, and dropping it would cost an edited community
        // snippet the descriptions its run dialog is built from.
        env: existing?.env ?? const [],
        content: content.text,
      );

  /// What keeps [item] from being saved or shared. The name doubles as the
  /// folder name in the community repo, so it has to survive as a path
  /// segment.
  static String? problemWith(QuickActionItem item) {
    if (item.name.trim().isEmpty) return 'snippetnamerequired-text'.i18n();
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(item.name.trim())) {
      return 'snippetnameinvalid-text'.i18n();
    }
    if (item.content.trim().isEmpty) {
      return 'snippetcontentrequired-text'.i18n();
    }
    return null;
  }

  /// Stores it and hands it back, or sets [error] and answers null.
  QuickActionItem? store() {
    final item = build();
    error = problemWith(item);
    if (error == null) {
      QuickAction.addToPrefs(item);
      _saved = _print();
    }
    notifyListeners();
    return error == null ? item : null;
  }

  /// Remembered so the next snippet does not ask again.
  Future<void> rememberAuthor() async {
    final by = author.text.trim();
    if (by.isNotEmpty) await prefs.setString('SnippetAuthor', by);
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    content.dispose();
    super.dispose();
  }
}
