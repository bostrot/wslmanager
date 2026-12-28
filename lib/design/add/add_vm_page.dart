import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/apple_vm_api.dart';
import 'package:wsl2distromanager/api/apple/vm_image_catalog.dart';
import 'package:wsl2distromanager/api/recipes/recipe_catalog.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/create_vm.dart';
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

/// Adds a virtual machine on a Mac: Linux ready to use, Linux from an
/// installer, or macOS.
class AddVmPage extends StatefulWidget {
  const AddVmPage({super.key});

  @override
  State<AddVmPage> createState() => _AddVmPageState();
}

class _AddVmPageState extends State<AddVmPage> {
  late InstancesController _controller;
  VmDraft _draft = VmDraft.current;
  VmCreateProblem? _problem;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'create_vm');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = InstancesScope.of(context);
    _draft = VmDraft.current;
    _prepare();
  }

  List<SystemOffer> get _offers => sortedSystems([
        for (final entry in VmImageCatalog.entries)
          if (entry.isCloudImage == (_draft.kind == VmBootKind.cloudImage))
            entry.name,
      ]);

  /// Something is always chosen, and has a name that fits.
  void _prepare() {
    if (!_draft.macos && !_draft.isFile) {
      _draft.chosen[_draft.kind] ??= _offers.first.name;
    }
    if (_draft.nameEdited) return;
    final source = _draft.bootSource;
    final wish = _draft.macos
        ? 'macOS'
        : _draft.isFile
            ? source
                .split(RegExp(r'[/\\]'))
                .last
                .replaceAll(RegExp(r'\.\w+$'), '')
            : SystemOffer.parse(source).suggestion;
    final name = wish.isEmpty ? '' : freeName(wish, _taken);
    if (_draft.name.text != name) _draft.name.text = name;
  }

  Iterable<String> get _taken => [
        ...?_controller.names,
        for (final job in longJobs.all)
          if (!job.failed) job.item,
      ];

  /// Takes a changed answer; what was wrong before may be right now.
  void _change(VoidCallback change) => setState(() {
        change();
        _problem = null;
        _prepare();
      });

  String? _wrong(VmCreateField field) =>
      _problem?.field == field ? _problem!.message : null;

  String? get _nameWrong {
    final name = sanitizeDistroName(_draft.name.text.trim()).toLowerCase();
    if (name.isNotEmpty && _taken.any((other) => other.toLowerCase() == name)) {
      return 'distroexists-text'.i18n();
    }
    return _wrong(VmCreateField.name);
  }

  bool get _ready =>
      _draft.name.text.trim().isNotEmpty &&
      _nameWrong == null &&
      (_draft.macos || _draft.bootSource.isNotEmpty);

  Future<void> _add() async {
    if (!_ready || _checking) return;
    final backend = _controller.api;
    if (backend is! AppleVmApi) return;
    final request = _draft.request;
    setState(() => _checking = true);
    final problem = await checkVmCreate(backend, request);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _problem = problem;
    });
    if (problem != null) return;
    final ownName = _draft.nameEdited;
    VmDraft.current = VmDraft();
    startAddVm(request, backend, _controller, ownName: ownName);
  }

  @override
  Widget build(BuildContext context) {
    final typography = FluentTheme.of(context).typography;
    final draft = _draft;
    return DesignPage(children: [
      Semantics(
          header: true,
          child: Text('addvmwhich-text'.i18n(), style: typography.title)),
      const SizedBox(height: 18),
      ChoiceChips<VmBootKind?>(
        selected: draft.macos ? null : draft.kind,
        onSelected: (kind) => _change(() {
          draft.macos = kind == null;
          if (kind != null) draft.kind = kind;
        }),
        choices: [
          Choice(VmBootKind.cloudImage, 'vmbootcloudimage-text'.i18n(),
              key: const ValueKey('test-vm-boot-cloud-image')),
          Choice(VmBootKind.installerIso, 'vmbootinstalleriso-text'.i18n(),
              key: const ValueKey('test-vm-boot-installer-iso')),
          const Choice(null, 'macOS', key: ValueKey('test-vm-macos')),
        ],
      ),
      const SizedBox(height: 14),
      if (draft.macos) _macos() else ..._linux(),
      const SizedBox(height: 22),
      _form(),
      const SizedBox(height: 22),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton(
          key: const ValueKey('test-add-start'),
          onPressed: _ready && !_checking ? _add : null,
          child: ButtonLabel(
            draft.macos
                ? 'addit-text'.i18n(['macOS'])
                : draft.isFile
                    ? 'addplain-text'.i18n()
                    : 'addit-text'
                        .i18n([SystemOffer.parse(draft.bootSource).family]),
            busy: _checking,
            icon: FluentIcons.add_20_regular,
          ),
        ),
      ),
    ]);
  }

  List<Widget> _linux() {
    final iso = _draft.kind == VmBootKind.installerIso;
    final label = (iso ? 'vminstalleriso-text' : 'vmcloudimage-text').i18n();
    return [
      SystemGrid(
        offers: _offers,
        selected: _draft.isFile ? null : _draft.chosen[_draft.kind],
        onSelected: (offer) => _change(() => _draft.pick(offer.name)),
      ),
      const SizedBox(height: 18),
      OrFrom(chips: [
        ChipButton(
          key: const ValueKey('test-add-from-file'),
          icon: FluentIcons.document_20_regular,
          label: 'addfile-text'.i18n(),
          selected: _draft.isFile,
          onPressed: () => _change(() => _draft.fromFile.add(_draft.kind)),
        ),
      ]),
      const SizedBox(height: 14),
      if (_draft.isFile)
        DesignCard.rows([
          QuestionRow(
            label: label,
            wrong: _wrong(VmCreateField.bootSource),
            about: (iso ? 'vminstallerisohint-text' : 'vmcloudimagehint-text')
                .i18n(),
            child: _Typed(
              controller: _draft.files[_draft.kind]!,
              onChanged: () => _change(() {}),
              child: PathBox(
                boxKey: const ValueKey('test-add-file'),
                controller: _draft.files[_draft.kind]!,
                label: label,
                pickLabel: 'choosefile-text'.i18n(),
                onPick: () => pickFilePath(
                    extensions:
                        iso ? const ['iso'] : const ['img', 'raw', 'qcow2']),
              ),
            ),
          ),
        ])
      else
        _Quiet(
            (iso ? 'vminstallerisohint-text' : 'vmcloudimagehint-text').i18n()),
    ];
  }

  Widget _macos() => DesignCard.rows([
        QuestionRow(
          label: 'vmrestoreimage-text'.i18n(),
          about: '${'vmrestoreimagehint-text'.i18n()} '
              '${'vmmacosrequiresapplesilicon-text'.i18n()}',
          child: PathBox(
            boxKey: const ValueKey('test-vm-restore-image'),
            controller: _draft.restoreImage,
            label: 'vmrestoreimage-text'.i18n(),
            pickLabel: 'choosefile-text'.i18n(),
            onPick: () => pickFilePath(extensions: const ['ipsw']),
          ),
        ),
      ]);

  Widget _form() {
    final draft = _draft;
    final name = draft.name.text.trim();
    final stored = sanitizeDistroName(name);
    final commands = !draft.macos &&
        draft.kind == VmBootKind.cloudImage &&
        FirstCommandsRow.isOffered;
    return Column(children: [
      if (_wrong(VmCreateField.cloudInit) case final wrong?) ...[
        Note(wrong, kind: NoteKind.bad),
        const SizedBox(height: 14),
      ],
      DesignCard.rows([
        NameRow(
          controller: draft.name,
          wrong: _nameWrong,
          about: draft.nameEdited && stored != name
              ? 'namewillbe-text'.i18n([stored])
              : '',
          onChanged: (text) =>
              _change(() => draft.nameEdited = text.trim().isNotEmpty),
          onSubmitted: _add,
        ),
        if (!draft.macos)
          QuestionRow(
            label: 'addyouruser-text'.i18n(),
            wrong: _wrong(VmCreateField.user),
            wrongKey: const ValueKey('test-vm-user-error'),
            child: DesignTextBox(
              key: const ValueKey('test-add-user'),
              label: 'addyouruser-text'.i18n(),
              // Used when it is left empty.
              placeholder: 'user',
              controller: draft.user,
              onChanged: (_) => _change(() {}),
              onSubmitted: (_) => _add(),
            ),
          ),
        DesignRow(
          key: const ValueKey('test-add-more'),
          icon: FluentIcons.options_20_regular,
          title: 'addmore-text'.i18n(),
          subtitle: 'addvmmore-text'.i18n(),
          expanded: draft.more,
          onPressed: () => setState(() => draft.more = !draft.more),
        ),
        if (draft.more) ...[
          _number('disk', 'vmdisksize-text', draft.disk, draft.macos ? 64 : 32),
          _number('cpus', 'vmcpus-text', draft.cpus, draft.macos ? 4 : 2),
          _number(
              'memory', 'vmmemorygb-text', draft.memory, draft.macos ? 8 : 4),
          QuestionRow(
            label: 'vmservice-text'.i18n(),
            child: KeyedSubtree(
              key: const ValueKey('test-vm-recipe'),
              child: ChoiceList<String>(
                findLabel: 'find-text'.i18n(),
                selected: draft.recipe,
                onSelected: (recipe) => _change(() => draft.recipe = recipe),
                choices: [
                  Choice('', 'vmservicenone-text'.i18n()),
                  for (final recipe in RecipeCatalog.recipes)
                    Choice(recipe.id, recipe.name,
                        key: ValueKey('test-recipe-${recipe.id}')),
                ],
              ),
            ),
          ),
          if (commands)
            FirstCommandsRow(
              value: draft.cloudInit,
              about: 'cloudinitvmhint-text'.i18n(),
              onChanged: (value) => _change(() => draft.cloudInit = value),
            ),
        ],
      ]),
    ]);
  }

  /// [usual] is what an empty box means.
  Widget _number(String id, String label, TextEditingController controller,
          int usual) =>
      QuestionRow(
        label: label.i18n(),
        child: DesignTextBox(
          key: ValueKey('test-vm-$id'),
          label: label.i18n(),
          controller: controller,
          placeholder: '$usual',
          digitsOnly: true,
          onSubmitted: (_) => _add(),
        ),
      );
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: FluentTheme.of(context)
          .typography
          .caption
          ?.copyWith(color: DesignTokens.from(context).textQuiet));
}

/// Hears about text that is typed as well as text that is picked.
class _Typed extends StatefulWidget {
  const _Typed({
    required this.controller,
    required this.onChanged,
    required this.child,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final Widget child;

  @override
  State<_Typed> createState() => _TypedState();
}

class _TypedState extends State<_Typed> {
  late String _last = widget.controller.text;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(_Typed old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    widget.controller.addListener(_changed);
    _last = widget.controller.text;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (widget.controller.text == _last) return;
    _last = widget.controller.text;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
