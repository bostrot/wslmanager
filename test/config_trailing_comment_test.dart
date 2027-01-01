import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/api/wsl_conf.dart';
import 'package:wsl2distromanager/api/wslconfig.dart';
import 'package:wsl2distromanager/components/settings/wsl_config_settings.dart';

/// Both files allow a comment behind a value. The app used to read it as part
/// of the value: the settings showed `4GB # for the build`, called it invalid
/// and refused to save anything at all.
///
/// The rules are those of WSL's own parser, `ParseConfigFile` in
/// `src/shared/configfile/configfile.cpp` of microsoft/WSL.
void main() {
  group('reading', () {
    test('a comment behind a value is not part of it', () {
      final config = WslConfigFile.parse('[wsl2]\n'
          'memory=4GB # for the build\n'
          'processors=2\t# half of them\n'
          'networkingMode=mirrored#no space\n'
          'swap= # nothing\n');
      expect(config.flatten(), {
        'memory': '4GB',
        'processors': '2',
        'networkingMode': 'mirrored',
        'swap': '',
      });
    });

    test('the switches of a distribution see true and false', () {
      final conf = WslConfFile.parse('[boot]\nsystemd=true # for docker\n'
          '[user]\ndefault=me # not root\n');
      expect(conf.get('boot', 'systemd'), 'true');
      expect(conf.get('user', 'default'), 'me');
    });

    test('a # in quotes belongs to the value', () {
      final conf =
          WslConfFile.parse('[boot]\ncommand="echo # hi" # says hi\n');
      expect(conf.get('boot', 'command'), 'echo # hi');
    });

    test('an escaped quote does not open one', () {
      final conf = WslConfFile.parse('[boot]\ncommand=echo \\"a # b\n');
      expect(conf.get('boot', 'command'), r'echo \"a');
    });

    test('quotes around anything else stay as they were', () {
      final conf =
          WslConfFile.parse('[automount]\noptions = "metadata,uid=1000"\n');
      expect(conf.get('automount', 'options'), '"metadata,uid=1000"');
    });

    test('a section with a comment behind it is that section', () {
      final config = WslConfigFile.parse('[wsl2] # see [docs]\nmemory=4GB\n');
      expect(config.get('wsl2', 'memory'), '4GB');
      config.set('wsl2', 'swap', '0');
      expect(config.serialize(),
          '[wsl2] # see [docs]\nmemory=4GB\nswap = 0\n');
    });
  });

  group('writing', () {
    test('the comment stays behind the new value', () {
      final config = WslConfigFile.parse(
          '[wsl2]\r\nmemory=4GB   # for the build\r\nprocessors=2 # half\r\n');
      config.set('wsl2', 'memory', '8GB');
      expect(
          config.serialize(),
          '[wsl2]\r\nmemory = 8GB   # for the build\r\n'
          'processors=2 # half\r\n');
      expect(config.get('wsl2', 'memory'), '8GB');
    });

    test('a # in a value is quoted, or WSL would cut the value there', () {
      final conf = WslConfFile.parse('[boot]\n');
      conf.set('boot', 'command', 'echo # hi');
      expect(conf.serialize(), '[boot]\ncommand = "echo # hi"\n');
      expect(WslConfFile.parse(conf.serialize()).get('boot', 'command'),
          'echo # hi');
    });

    test('a path with a # comes back as it was typed', () {
      final config = WslConfigFile.empty();
      config.set('wsl2', 'swapFile', r'C:\C#\swap.vhdx');
      expect(config.serialize(),
          '[wsl2]\r\nswapFile = "C:\\\\C#\\\\swap.vhdx"\r\n');
      expect(WslConfigFile.parse(config.serialize()).get('wsl2', 'swapFile'),
          r'C:\C#\swap.vhdx');
    });

    test('a value that has quotes of its own is written as typed', () {
      final conf = WslConfFile.parse('[boot]\n');
      conf.set('boot', 'command', 'echo "a # b"');
      expect(conf.serialize(), '[boot]\ncommand = echo "a # b"\n');
      expect(conf.get('boot', 'command'), 'echo "a # b"');
    });
  });

  test('the settings can be saved with a commented value in the file', () {
    final file = WslConfigFile.parse('[wsl2]\nmemory=4GB # for the build\n'
        'networkingMode=mirrored # VPN\ndnsTunneling=true # VPN\n');
    final draft = WslConfigDraft();
    addTearDown(draft.dispose);
    file.flatten().forEach((key, value) => draft.controller(key).text = value);
    expect(draft.networkingMode, 'mirrored');
    expect(draft.flag('dnsTunneling'), isTrue);
    expect(
        draft.number('memory',
            type: SettingsType.size, unit: 'GB', min: 1, max: 16).value,
        4);
    expect(draft.complaint, isNull);
  });
}
