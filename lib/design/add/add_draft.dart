import 'package:fluent_ui/fluent_ui.dart';
import 'package:wsl2distromanager/components/create_vm.dart';

/// Where a new distribution comes from.
enum AddSource { linux, file, docker, localImage, template }

/// Everything needed to add one, as it was when the button was pressed.
class AddRequest {
  const AddRequest({
    required this.source,
    required this.value,
    required this.name,
    this.ownName = false,
    this.turnkey = false,
    this.user = '',
    this.place = '',
    this.cloudInit = '',
  });

  final AddSource source;

  /// The name in the catalogue, the path, the image or the template.
  final String value;
  final bool turnkey;
  final String name;

  /// Whether the user typed the name; if not, it goes with the source.
  final bool ownName;
  final String user;

  /// The folder it goes to; empty for the usual one.
  final String place;
  final String cloudInit;
}

/// What is filled in on the Add page. It lives outside the page, so nothing
/// is lost on the way to another page, distribution or design.
class AddDraft {
  AddDraft();

  factory AddDraft.of(AddRequest request) {
    final draft = AddDraft()
      ..source = request.source
      ..turnkey = request.turnkey
      ..cloudInit = request.cloudInit
      ..nameEdited = request.ownName;
    draft.name.text = request.name;
    draft.user.text = request.user;
    draft.place.text = request.place;
    draft.more = request.place.isNotEmpty || request.cloudInit.isNotEmpty;
    switch (request.source) {
      case AddSource.linux:
        draft.linux = request.value;
        draft.showAll = request.turnkey;
      case AddSource.file:
        draft.file.text = request.value;
      case AddSource.docker:
        draft.docker.text = request.value;
      case AddSource.localImage:
        draft.localImage = request.value;
      case AddSource.template:
        draft.template = request.value;
    }
    return draft;
  }

  static AddDraft current = AddDraft();

  AddSource source = AddSource.linux;

  /// The whole catalogue instead of the best known ones only.
  bool showAll = false;
  bool turnkey = false;

  String? linux;
  String? localImage;
  String? template;
  final TextEditingController file = TextEditingController();
  final TextEditingController docker = TextEditingController();

  final TextEditingController name = TextEditingController();

  /// The name is the user's own, and stays when the source changes.
  bool nameEdited = false;
  final TextEditingController user = TextEditingController();
  final TextEditingController place = TextEditingController();
  String cloudInit = '';

  /// Whether More options is open.
  bool more = false;

  String get value => switch (source) {
        AddSource.linux => linux ?? '',
        AddSource.file => file.text.trim(),
        AddSource.docker => docker.text.trim(),
        AddSource.localImage => localImage ?? '',
        AddSource.template => template ?? '',
      };
}

/// The same for a virtual machine.
class VmDraft {
  VmDraft();

  factory VmDraft.of(VmCreateRequest request, {required bool ownName}) {
    final draft = VmDraft()
      ..macos = request.macos
      ..kind = request.bootKind
      ..recipe = request.recipeId
      ..cloudInit = request.cloudInitName
      ..nameEdited = ownName
      ..more = true;
    draft.name.text = request.name;
    draft.user.text = request.user;
    draft.restoreImage.text = request.restoreImage;
    draft.disk.text = request.diskSize;
    draft.cpus.text = request.cpus;
    draft.memory.text = request.memory;
    draft.pick(request.bootSource);
    return draft;
  }

  static VmDraft current = VmDraft();

  bool macos = false;
  VmBootKind kind = VmBootKind.cloudImage;

  /// The entry of the catalogue, for each kind.
  final Map<VmBootKind, String> chosen = {};

  /// The kinds that come from a file instead, and its path.
  final Set<VmBootKind> fromFile = {};
  final Map<VmBootKind, TextEditingController> files = {
    for (final kind in VmBootKind.values) kind: TextEditingController(),
  };

  final TextEditingController restoreImage = TextEditingController();
  final TextEditingController name = TextEditingController();
  bool nameEdited = false;
  final TextEditingController user = TextEditingController(text: 'user');
  final TextEditingController disk = TextEditingController();
  final TextEditingController cpus = TextEditingController();
  final TextEditingController memory = TextEditingController();
  String recipe = '';
  String cloudInit = '';
  bool more = false;

  bool get isFile => fromFile.contains(kind);

  /// A name of the catalogue or a path, for the current [kind].
  void pick(String source) {
    if (source.isEmpty) return;
    if (RegExp(r'[/\\]').hasMatch(source)) {
      fromFile.add(kind);
      files[kind]!.text = source;
    } else {
      fromFile.remove(kind);
      chosen[kind] = source;
    }
  }

  String get bootSource =>
      isFile ? files[kind]!.text.trim() : chosen[kind] ?? '';

  VmCreateRequest get request => VmCreateRequest(
        name: name.text,
        macos: macos,
        user: user.text,
        bootKind: kind,
        bootSource: bootSource,
        restoreImage: restoreImage.text,
        diskSize: disk.text,
        cpus: cpus.text,
        memory: memory.text,
        recipeId: recipe,
        cloudInitName:
            macos || kind == VmBootKind.installerIso ? '' : cloudInit,
      );
}
