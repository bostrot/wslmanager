import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/apple/vm_image_catalog.dart';
import 'package:wsl2distromanager/components/helpers.dart';

/// One system of a catalogue, taken apart for a card: "Ubuntu" and "26.04".
class SystemOffer {
  const SystemOffer(this.name, this.family, this.version);

  /// "Ubuntu 26.04", "OpenSUSE Tumbleweed" and "Arch Linux" have their
  /// version in three different places.
  factory SystemOffer.parse(String name) {
    final parts =
        RegExp(r'^(.*?)\s*(?:\(([^)]*)\))?$').firstMatch(name.trim())!;
    final plain = parts[1]!;
    final variant =
        parts[2] == null || parts[2] == 'cloud image' ? '' : parts[2]!;
    var (family, version) =
        switch (RegExp(r'^(.*?)\s+((?:Leap\s+)?\d.*)$').firstMatch(plain)) {
      final numbered? => (numbered[1]!, numbered[2]!),
      null => switch (plain.split(' ')) {
          [final first, ...final rest] when rest.join() != 'Linux' => (
              first,
              rest.join(' ')
            ),
          _ => (plain, ''),
        },
    };
    // "Rocky Linux" is Rocky, but nobody says Amazon to Amazon Linux.
    if (!family.startsWith('Amazon')) {
      family = family.replaceAll(RegExp(r' Linux$'), '');
    }
    version = [version, variant].where((part) => part.isNotEmpty).join(', ');
    return SystemOffer(name, family, version);
  }

  /// As the catalogue has it.
  final String name;
  final String family;

  /// Empty for one that has none, because it is always the newest.
  final String version;

  String get about => version.isEmpty ? 'addnewest-text'.i18n() : version;

  /// A name to add it under.
  String get suggestion => [family, if (version.isNotEmpty) version]
      .join('-')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
}

const _known = [
  'ubuntu',
  'debian',
  'fedora',
  'opensuse',
  'alpine',
  'arch',
];

int _rank(String family) {
  final index = _known.indexOf(family.toLowerCase().split(' ').first);
  return index < 0 ? _known.length : index;
}

/// All of them, the best known ones first and otherwise as they come.
List<SystemOffer> sortedSystems(Iterable<String> names) {
  final offers = [for (final name in names) SystemOffer.parse(name)];
  // One rank after the other: a sort would not keep the order within one.
  return [
    for (var rank = 0; rank <= _known.length; rank++)
      for (final offer in offers)
        if (_rank(offer.family) == rank) offer,
  ];
}

/// The newest of each family, the best known ones first.
List<SystemOffer> featuredSystems(Iterable<String> names, {int count = 6}) {
  final newest = <String, SystemOffer>{};
  for (final offer in sortedSystems(names)) {
    final key = offer.family.toLowerCase();
    final other = newest[key];
    if (other == null || _isNewer(offer, other)) newest[key] = offer;
  }
  return newest.values.take(count).toList();
}

/// A name in words (Tumbleweed) is a rolling one and stays as listed first.
bool _isNewer(SystemOffer a, SystemOffer b) =>
    a.version.startsWith(RegExp(r'\d')) &&
    b.version.startsWith(RegExp(r'\d')) &&
    VmImageCatalog.compareVersionish(a.version, b.version) > 0;

/// [wish], or with a number behind it when that is [taken]. Compared the way
/// WSL will store it.
String freeName(String wish, Iterable<String> taken) {
  final used = {for (final name in taken) name.toLowerCase()};
  bool isFree(String name) =>
      !used.contains(sanitizeDistroName(name).toLowerCase());
  if (isFree(wish)) return wish;
  var number = 2;
  while (!isFree('$wish-$number')) {
    number++;
  }
  return '$wish-$number';
}
