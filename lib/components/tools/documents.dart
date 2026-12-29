import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/api/provisioning.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/components/tools/tool_session.dart';
import 'package:wsl2distromanager/dialogs/base_dialog.dart';

/// A named text the user keeps and gives to an instance.
typedef SavedDocument = ({String name, String description, String content});

/// One kind of them: where they are stored, and what is a valid one.
abstract class DocumentKind {
  const DocumentKind();

  /// In front of the words and the keys: `new<id>-text`, `test-<id>-name`.
  String get id;
  String get plural;

  /// Tells when the stored ones change.
  Listenable get changes;
  List<SavedDocument> get items;

  /// What a new one starts with.
  String get starter;

  bool isValidName(String name);

  /// The word for what is wrong with [content], and what it is about.
  (String, String)? problemWith(String content);

  Future<void> save(SavedDocument document, {String? previousName});
  Future<void> remove(String name);

  bool isTaken(String name) => items.any((item) => item.name == name);

  /// A copy under a free name, so a working one can be varied without
  /// retyping it.
  Future<void> duplicate(SavedDocument item) async {
    var name = '${item.name}-copy';
    for (var n = 2; isTaken(name); n++) {
      name = '${item.name}-copy$n';
    }
    await save(
        (name: name, description: item.description, content: item.content));
  }

  /// [host] is the page's own context: these pages are not the home screen
  /// (audit ST-04).
  void askDelete(BuildContext host, SavedDocument item) {
    dialog(
      item: item.name,
      hostContext: host,
      title: 'delete${id}question-text'.i18n([item.name]),
      body: 'delete${id}body-text'.i18n(),
      submitText: 'delete-text'.i18n(),
      submitInput: false,
      submitStyle: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(Colors.red),
        foregroundColor: WidgetStateProperty.all(Colors.white),
      ),
      onSubmit: (_) => remove(item.name),
    );
  }
}

class CloudInitKind extends DocumentKind {
  const CloudInitKind();

  static CloudInitStore get _store => CloudInitStore.instance;

  static SavedDocument documentOf(CloudInitConfig config) => (
        name: config.name,
        description: config.description,
        content: config.content
      );

  static CloudInitConfig configOf(SavedDocument document) => CloudInitConfig(
        name: document.name,
        description: document.description,
        content: document.content,
      );

  @override
  String get id => 'cloudinit';
  @override
  String get plural => 'cloudinit';
  @override
  Listenable get changes => _store;
  @override
  List<SavedDocument> get items => [..._store.items.map(documentOf)];
  @override
  String get starter => kCloudInitStarter;
  @override
  bool isValidName(String name) => isValidCloudInitName(name);
  @override
  (String, String)? problemWith(String content) {
    final problem = validateCloudInitUserData(content);
    return problem == null ? null : (problem.key, problem.detail);
  }

  @override
  Future<void> save(SavedDocument document, {String? previousName}) =>
      _store.save(configOf(document), previousName: previousName);
  @override
  Future<void> remove(String name) => _store.remove(name);
}

class PlaybookKind extends DocumentKind {
  const PlaybookKind();

  static PlaybookStore get _store => PlaybookStore.instance;

  static SavedDocument documentOf(Playbook playbook) => (
        name: playbook.name,
        description: playbook.description,
        content: playbook.content
      );

  static Playbook playbookOf(SavedDocument document) => Playbook(
        name: document.name,
        description: document.description,
        content: document.content,
      );

  @override
  String get id => 'playbook';
  @override
  String get plural => 'playbooks';
  @override
  Listenable get changes =>
      Listenable.merge([_store, PlaybookRunStore.instance]);
  @override
  List<SavedDocument> get items => [..._store.items.map(documentOf)];
  @override
  String get starter => kPlaybookStarter;
  @override
  bool isValidName(String name) => isValidPlaybookName(name);
  @override
  (String, String)? problemWith(String content) {
    final problem = validatePlaybook(content);
    return problem == null ? null : (problem.key, problem.detail);
  }

  @override
  Future<void> save(SavedDocument document, {String? previousName}) =>
      _store.save(playbookOf(document), previousName: previousName);
  @override
  Future<void> remove(String name) => _store.remove(name);
}

/// One of them being written.
class DocumentDraft extends ToolSession {
  DocumentDraft(this.kind, this.existing) {
    name.text = existing?.name ?? '';
    description.text = existing?.description ?? '';
    content.text = existing?.content ?? kind.starter;
    _saved = _last = document;
    for (final field in [name, description, content]) {
      field.addListener(_typed);
    }
  }

  final DocumentKind kind;

  /// Null when writing a new one.
  final SavedDocument? existing;

  final TextEditingController name = TextEditingController();
  final TextEditingController description = TextEditingController();
  final CodeLineEditingController content = CodeLineEditingController();

  /// What Save is waiting for.
  String? error;
  bool saving = false;

  /// The name it is stored under by now.
  late String? _storedName = existing?.name;

  late SavedDocument _saved;
  late SavedDocument _last;

  SavedDocument get document => (
        name: name.text,
        description: description.text,
        content: content.text,
      );

  /// Whether leaving would lose something.
  bool get isDirty => document != _saved;

  /// Cloud-init also takes `#!` scripts; the colours follow the first line.
  Map<String, CodeHighlightThemeMode> get languages =>
      content.text.trimLeft().startsWith('#!')
          ? {'bash': CodeHighlightThemeMode(mode: langBash)}
          : {'yaml': CodeHighlightThemeMode(mode: langYaml)};

  /// Also called for a mere move of the cursor, and by the editor while it
  /// builds.
  void _typed() {
    final now = document;
    if (now == _last) return;
    if (now.name != _last.name) error = null;
    _last = now;
    change();
  }

  String? _problem() {
    final id = kind.id;
    final typed = name.text.trim();
    if (typed.isEmpty) return '${id}namerequired-text'.i18n();
    if (!kind.isValidName(typed)) return '${id}nameinvalid-text'.i18n();
    if (typed != _storedName && kind.isTaken(typed)) {
      return '${id}nametaken-text'.i18n();
    }
    return switch (kind.problemWith(content.text)) {
      null => null,
      (final key, '') => key.i18n(),
      (final key, final detail) => key.i18n([detail]),
    };
  }

  /// False, with [error] set, when something is not right.
  Future<bool> save() async {
    final problem = _problem();
    if (problem != null) {
      change(() => error = problem);
      return false;
    }
    change(() {
      error = null;
      saving = true;
    });
    final now = document;
    final typed = now.name.trim();
    await kind.save(
      (
        name: typed,
        description: now.description.trim(),
        content: now.content,
      ),
      previousName: _storedName,
    );
    _storedName = typed;
    _saved = now;
    change(() => saving = false);
    Notify.message('${kind.id}saved-text'.i18n(),
        severity: InfoBarSeverity.success);
    return true;
  }

  @override
  void dispose() {
    super.dispose();
    name.dispose();
    description.dispose();
    content.dispose();
  }
}
