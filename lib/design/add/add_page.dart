import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/app.dart';
import 'package:wsl2distromanager/api/templates.dart';
import 'package:wsl2distromanager/api/wsl.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/file_dialogs.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/long_jobs.dart';
import 'package:wsl2distromanager/design/add/add_draft.dart';
import 'package:wsl2distromanager/design/add/add_parts.dart';
import 'package:wsl2distromanager/design/add/start_add.dart';
import 'package:wsl2distromanager/design/add/system_offer.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/note.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/instances_controller.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/backup_dialog.dart';
import 'package:wsl2distromanager/dialogs/create_dialog.dart';

/// Adds a distribution: which one, its name, and one button. The rest of the
/// questions is behind More options.
class AddPage extends StatefulWidget {
  const AddPage({super.key});

  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  late InstancesController _controller;
  AddDraft _draft = AddDraft.current;
  final TextEditingController _find = TextEditingController();

  /// Lists by their source; null while they are being fetched.
  final Map<Object, List<String>?> _lists = {};
  final Set<Object> _failed = {};
  static const _turnkey = 'turnkey';

  /// Every name WSL knows, also those the list on the left leaves out.
  List<String> _known = const [];

  WSLApi get _api {
    final api = _controller.api;
    return api is WSLApi ? api : WSLApi();
  }

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'create');
    _listen(_draft);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load(_draft.turnkey ? _turnkey : AddSource.linux);
      if (_draft.turnkey) _load(AddSource.linux);
      if (_draft.source != AddSource.linux) _load(_draft.source);
      _readNames();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = InstancesScope.of(context);
    // "Change" at one that did not work puts its own values here.
    if (!identical(_draft, AddDraft.current)) {
      _unlisten(_draft);
      _draft = AddDraft.current;
      _listen(_draft);
    }
  }

  @override
  void dispose() {
    _unlisten(_draft);
    _find.dispose();
    super.dispose();
  }

  void _listen(AddDraft draft) {
    for (final text in [draft.file, draft.docker, draft.user]) {
      text.addListener(_typed);
    }
  }

  void _unlisten(AddDraft draft) {
    for (final text in [draft.file, draft.docker, draft.user]) {
      text.removeListener(_typed);
    }
  }

  void _typed() {
    if (mounted) setState(_suggest);
  }

  Future<void> _readNames() async {
    try {
      final all = (await _api.list(true)).all;
      if (!mounted) return;
      setState(() {
        _known = all;
        _suggest();
      });
    } catch (_) {
      // Adding says so when WSL still does not answer then.
    }
  }

  Future<void> _load(Object source) async {
    if (_lists[source] != null) return;
    setState(() {
      _failed.remove(source);
      _lists[source] = null;
    });
    List<String>? found;
    try {
      found = switch (source) {
        AddSource.linux => (await App().getDistroLinks()).keys.toList(),
        _turnkey => await turnkeyCatalogue(_api),
        AddSource.localImage => await localImages(),
        AddSource.template => Templates(wslApi: _api).getTemplates(),
        _ => const [],
      };
      if (source == AddSource.linux && found.isEmpty) found = null;
    } catch (_) {
      // Said on the page, with a button to try again.
    }
    if (!mounted) return;
    setState(() {
      if (found == null) {
        _failed.add(source);
        return;
      }
      _lists[source] = found;
      if (source == AddSource.linux && !_draft.turnkey) {
        _draft.linux ??= featuredSystems(found).firstOrNull?.name;
      }
      _suggest();
    });
  }

  Iterable<String> get _taken => [
        ..._known,
        ...?_controller.names,
        for (final job in longJobs.all)
          if (!job.failed) job.item,
      ];

  /// Fills in a name that fits, unless the user has written one.
  void _suggest() {
    if (_draft.nameEdited) return;
    final value = _draft.value;
    final wish = switch (_draft.source) {
      _ when value.isEmpty => '',
      AddSource.linux => SystemOffer.parse(value).suggestion,
      AddSource.file => value
          .split(RegExp(r'[/\\]'))
          .last
          .replaceAll(RegExp(r'\.(vhdx|wsl|tar|tgz|gz|xz)$|\.tar\.\w+$'), ''),
      AddSource.docker || AddSource.localImage => value
          .replaceAll(RegExp(r'^(dockerhub|docker):'), '')
          .split('/')
          .last
          .split(':')
          .first,
      AddSource.template => value,
    };
    final name = wish.isEmpty ? '' : freeName(wish, _taken);
    if (_draft.name.text != name) _draft.name.text = name;
  }

  void _choose(AddSource source, {bool? all, bool? turnkey}) {
    setState(() {
      _draft.source = source;
      if (all != null) _draft.showAll = all;
      if (turnkey != null && turnkey != _draft.turnkey) {
        _draft.turnkey = turnkey;
        _draft.linux = turnkey
            ? null
            : featuredSystems(_lists[AddSource.linux] ?? const [])
                .firstOrNull
                ?.name;
      }
      _suggest();
    });
    _load(_draft.turnkey && source == AddSource.linux ? _turnkey : source);
  }

  CreateSourceType get _type => switch (_draft.source) {
        AddSource.linux =>
          _draft.turnkey ? CreateSourceType.turnkey : CreateSourceType.repo,
        AddSource.file =>
          _draft.file.text.trim().toLowerCase().endsWith('.vhdx')
              ? CreateSourceType.vhdx
              : CreateSourceType.local,
        AddSource.docker => CreateSourceType.docker,
        AddSource.localImage => CreateSourceType.dockerLocalImage,
        AddSource.template => CreateSourceType.vhdx,
      };

  bool get _asksUser => supportsDefaultUser(_type);

  /// Fixed for a template, and on another PC.
  bool get _asksPlace =>
      _draft.source != AddSource.template && !_controller.api.isRemote;

  bool get _asksCommands =>
      _draft.source != AddSource.template && FirstCommandsRow.isOffered;

  String? get _nameWrong {
    final name = sanitizeDistroName(_draft.name.text).toLowerCase();
    if (name.isEmpty) return null;
    return _taken.any((other) => other.toLowerCase() == name)
        ? 'distroexists-text'.i18n()
        : null;
  }

  bool get _ready =>
      _draft.value.isNotEmpty &&
      _draft.name.text.trim().isNotEmpty &&
      _nameWrong == null;

  void _add() {
    if (!_ready) return;
    final draft = _draft;
    final request = AddRequest(
      source: draft.source,
      value: draft.value,
      turnkey: draft.source == AddSource.linux && draft.turnkey,
      name: draft.name.text.trim(),
      ownName: draft.nameEdited,
      user: _asksUser ? draft.user.text.trim() : '',
      place: _asksPlace ? draft.place.text.trim() : '',
      cloudInit: _asksCommands ? draft.cloudInit : '',
    );
    AddDraft.current = AddDraft();
    startAdd(request, _api, _controller);
  }

  @override
  Widget build(BuildContext context) {
    final typography = FluentTheme.of(context).typography;
    final linux = _lists[AddSource.linux];
    final source = _draft.source;
    final fromLinux = source == AddSource.linux;
    ChipButton chip(String key, IconData icon, String label, bool selected,
            VoidCallback onPressed) =>
        ChipButton(
          key: ValueKey('test-add-from-$key'),
          icon: icon,
          label: label,
          selected: selected,
          onPressed: onPressed,
        );
    return DesignPage(children: [
      Semantics(
          header: true,
          child: Text('addwhich-text'.i18n(), style: typography.title)),
      const SizedBox(height: 20),
      if (linux != null)
        SystemGrid(
          offers: featuredSystems(linux),
          selected: fromLinux ? _draft.linux : null,
          onSelected: (offer) {
            _draft.linux = offer.name;
            _draft.turnkey = false;
            _choose(AddSource.linux);
          },
        )
      else
        _waiting(AddSource.linux),
      const SizedBox(height: 18),
      OrFrom(chips: [
        chip('file', FluentIcons.document_20_regular, 'addfile-text'.i18n(),
            source == AddSource.file, () => _choose(AddSource.file)),
        chip(
            'docker',
            FluentIcons.box_20_regular,
            'dockerimage-text'.i18n(),
            source == AddSource.docker || source == AddSource.localImage,
            () => _choose(AddSource.docker)),
        chip(
            'template',
            FluentIcons.archive_20_regular,
            'addtemplate-text'.i18n(),
            source == AddSource.template,
            () => _choose(AddSource.template)),
        chip(
            'all',
            FluentIcons.apps_list_20_regular,
            'addall-text'.i18n(['${linux?.length ?? 0}']),
            fromLinux && _draft.showAll,
            () => _choose(AddSource.linux,
                all: !(fromLinux && _draft.showAll), turnkey: false)),
      ]),
      ..._sourceParts(),
      const SizedBox(height: 22),
      _form(),
      const SizedBox(height: 22),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton(
          key: const ValueKey('test-add-start'),
          onPressed: _ready ? _add : null,
          child: ButtonLabel(
            fromLinux && !_draft.turnkey && _draft.linux != null
                ? 'addit-text'.i18n([SystemOffer.parse(_draft.linux!).family])
                : 'addplain-text'.i18n(),
            icon: FluentIcons.add_20_regular,
          ),
        ),
      ),
    ]);
  }

  /// A list on its way, or why it did not come.
  Widget _waiting(Object source) => _failed.contains(source)
      ? Note(
          'addlistfailed-text'.i18n(),
          kind: NoteKind.bad,
          action: Button(
            key: const ValueKey('test-add-retry'),
            onPressed: () => _load(source),
            child: Text('retry-text'.i18n()),
          ),
        )
      : const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: ProgressRing()),
        );

  /// What the chosen source needs to know.
  List<Widget> _sourceParts() {
    const gap = SizedBox(height: 14);
    switch (_draft.source) {
      case AddSource.linux:
        if (!_draft.showAll) return const [];
        return [
          gap,
          ChoiceChips<bool>(
            selected: _draft.turnkey,
            onSelected: (turnkey) => _choose(AddSource.linux, turnkey: turnkey),
            choices: [
              Choice(false, 'addsystems-text'.i18n(),
                  key: const ValueKey('test-add-systems')),
              Choice(true, 'turnkeylinux-text'.i18n(),
                  key: const ValueKey('test-add-turnkey')),
            ],
          ),
          if (_draft.turnkey) ...[
            gap,
            Note(
                '${'turnkeywarningtitle-text'.i18n()}. '
                '${'turnkeywarning-text'.i18n()}',
                kind: NoteKind.warning),
          ],
          gap,
          _picker(
            _draft.turnkey ? _turnkey : AddSource.linux,
            selected: _draft.linux,
            onSelected: (name) => _draft.linux = name,
          ),
        ];
      case AddSource.file:
        return [
          gap,
          DesignCard.rows([
            QuestionRow(
              label: 'addfile-text'.i18n(),
              about: 'addfileinfo-text'.i18n(),
              child: PathBox(
                boxKey: const ValueKey('test-add-file'),
                controller: _draft.file,
                label: 'addfile-text'.i18n(),
                pickLabel: 'choosefile-text'.i18n(),
                onPick: pickFilePath,
              ),
            ),
            if (!_controller.api.isRemote)
              DesignRow(
                key: const ValueKey('test-add-restore'),
                icon: FluentIcons.arrow_counterclockwise_20_regular,
                title: 'addrestore-text'.i18n(),
                subtitle: 'addrestoreinfo-text'.i18n(),
                onPressed: () => showBackupDialog(context, restore: true),
              ),
          ]),
        ];
      case AddSource.docker:
      case AddSource.localImage:
        final here = _draft.source == AddSource.localImage;
        return [
          gap,
          ChoiceChips<AddSource>(
            selected: _draft.source,
            onSelected: _choose,
            choices: [
              Choice(AddSource.docker, 'adddockerhub-text'.i18n(),
                  key: const ValueKey('test-add-docker-hub')),
              Choice(AddSource.localImage, 'adddockerhere-text'.i18n(),
                  key: const ValueKey('test-add-docker-here')),
            ],
          ),
          gap,
          if (here)
            _picker(
              AddSource.localImage,
              selected: _draft.localImage,
              onSelected: (name) => _draft.localImage = name,
              empty: 'addnoimages-text'.i18n(),
            )
          else
            DesignCard.rows([
              QuestionRow(
                label: 'dockerimage-text'.i18n(),
                about: _dockerPreview,
                child: DesignTextBox(
                  key: const ValueKey('test-add-docker'),
                  controller: _draft.docker,
                  label: 'dockerimage-text'.i18n(),
                  placeholder: 'ubuntu:latest',
                  onSubmitted: (_) => _add(),
                ),
              ),
            ]),
        ];
      case AddSource.template:
        return [
          gap,
          _picker(
            AddSource.template,
            selected: _draft.template,
            onSelected: (name) => _draft.template = name,
            empty: '${'addnotemplates-text'.i18n()}. '
                '${'addnotemplatesinfo-text'.i18n()}',
          ),
        ];
    }
  }

  /// What will be fetched, with the tag that is used when none is given.
  String get _dockerPreview {
    final image = _draft.docker.text
        .trim()
        .replaceAll(RegExp(r'^(dockerhub|docker):'), '');
    if (image.isEmpty || image.contains(':')) return '';
    return 'dockerimagepreview-text'.i18n(['$image:latest']);
  }

  /// One of [source]'s list, with a search box over a long one.
  Widget _picker(
    Object source, {
    required String? selected,
    required ValueChanged<String> onSelected,
    String empty = '',
  }) {
    final names = _lists[source];
    if (names == null) return _waiting(source);
    if (names.isEmpty) {
      return Note(
        empty.isEmpty ? 'addlistfailed-text'.i18n() : empty,
        kind: NoteKind.warning,
        action: Button(
          key: const ValueKey('test-add-retry'),
          onPressed: () {
            _lists.remove(source);
            _load(source);
          },
          child: Text('retry-text'.i18n()),
        ),
      );
    }
    final typography = FluentTheme.of(context).typography;
    final tokens = DesignTokens.from(context);
    final query = _find.text.trim().toLowerCase();
    final found = [
      for (final name in names)
        if (name.toLowerCase().contains(query)) name,
    ];
    return DesignCard(
      padding: const EdgeInsets.all(8),
      child: Column(children: [
        if (names.length > 6) ...[
          FindBox(
            boxKey: const ValueKey('test-add-find'),
            controller: _find,
            placeholder: 'find-text'.i18n(),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
        ],
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('addnothing-text'.i18n([_find.text.trim()]),
                style: typography.body?.copyWith(color: tokens.textQuiet)),
          ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 300),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: found.length,
            itemBuilder: (context, index) {
              final name = found[index];
              return Pressable(
                key: ValueKey('test-pick-$name'),
                selected: name == selected,
                color: name == selected ? tokens.soft : null,
                onPressed: () => setState(() {
                  onSelected(name);
                  _suggest();
                }),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    Expanded(child: Text(name, style: typography.body)),
                    if (name == selected)
                      Icon(FluentIcons.checkmark_20_regular,
                          size: 18 * growInRow(context), color: tokens.accent),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _form() {
    final name = _draft.name.text.trim();
    final stored = sanitizeDistroName(name);
    return DesignCard.rows([
      NameRow(
        controller: _draft.name,
        wrong: _nameWrong,
        // What `wsl` will call it, where that is not what the user typed.
        about: _draft.nameEdited && stored != name
            ? 'namewillbe-text'.i18n([stored])
            : '',
        onChanged: (text) =>
            setState(() => _draft.nameEdited = text.trim().isNotEmpty),
        onSubmitted: _add,
      ),
      if (_asksUser)
        QuestionRow(
          label: 'addyouruser-text'.i18n(),
          about: (_draft.user.text.trim().isEmpty
                  ? 'addrootuser-text'
                  : 'passwordwindowhint-text')
              .i18n(),
          child: DesignTextBox(
            key: const ValueKey('test-add-user'),
            label: 'addyouruser-text'.i18n(),
            controller: _draft.user,
            onSubmitted: (_) => _add(),
          ),
        ),
      if (_asksPlace || _asksCommands)
        DesignRow(
          key: const ValueKey('test-add-more'),
          icon: FluentIcons.options_20_regular,
          title: 'addmore-text'.i18n(),
          subtitle: (!_asksCommands
                  ? 'addplace-text'
                  : _asksPlace
                      ? 'addmoreinfo-text'
                      : 'addfirstcommands-text')
              .i18n(),
          expanded: _draft.more,
          onPressed: () => setState(() => _draft.more = !_draft.more),
        ),
      if (_draft.more && _asksPlace)
        QuestionRow(
          label: 'addplace-text'.i18n(),
          child: PathBox(
            boxKey: const ValueKey('test-add-place'),
            controller: _draft.place,
            label: 'addplace-text'.i18n(),
            pickLabel: 'choosefolder-text'.i18n(),
            placeholder:
                prefs.getString('DistroPath') ?? getDefaultStorageRootPath(),
            onPick: pickFolderPath,
            folder: true,
          ),
        ),
      if (_draft.more && _asksCommands)
        FirstCommandsRow(
          value: _draft.cloudInit,
          about: 'cloudinitwslhint-text'.i18n(),
          onChanged: (value) => setState(() => _draft.cloudInit = value),
        ),
    ]);
  }
}
