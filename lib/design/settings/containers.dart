import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/containers/container_models.dart';
import 'package:wsl2distromanager/api/containers/container_service.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/api/kubernetes/kube_service.dart';
import 'package:wsl2distromanager/api/rootfs_repo.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/settings/text_preference.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/saved_field.dart';
import 'package:wsl2distromanager/design/settings/setting.dart';
import 'package:wsl2distromanager/design/settings/setting_row.dart';
import 'package:wsl2distromanager/design/settings/settings_host.dart';
import 'package:wsl2distromanager/nav/router.dart';

const _engine = Setting('engine',
    title: 'containerengine-text', more: 'containerenginehint-text');
const _showDocker = Setting('show-docker',
    title: 'showdockershort-text', about: 'showdockerlong-text');
const _mirror = Setting('docker-mirror',
    title: 'dockermirror-text', about: 'dockermirrorhint-text');
const _repo = Setting('docker-repo', title: 'dockerrepo-text');
const _extra = Setting('extra-repo', title: 'repofordistro-text');
const _kube = Setting('kubeconfig',
    title: 'kubeconfig-text', about: 'kubeconfighint-text', code: 'kubernetes');

bool get _hasEngine =>
    SettingsHost.current.drivesWsl &&
    ExperimentalFeatures.isVisible(ExperimentalFeature.containers);

bool get _hasKube =>
    ExperimentalFeatures.isVisible(ExperimentalFeature.kubernetes);

List<Setting> containersSettings() => [
      if (_hasEngine) _engine,
      if (SettingsHost.current.drivesWsl) ...const [
        _showDocker,
        _mirror,
        _repo,
        _extra,
      ],
      if (_hasKube) _kube,
    ];

String containersSummary() => [
      ContainerService().preferredEngine?.label ?? 'Docker',
      if (_hasKube) 'Kubernetes',
    ].join(', ');

/// Docker, Podman and Kubernetes.
class ContainersPage extends StatefulWidget {
  const ContainersPage({super.key, this.target});

  final String? target;

  @override
  State<ContainersPage> createState() => _ContainersPageState();
}

class _ContainersPageState extends State<ContainersPage> {
  @override
  Widget build(BuildContext context) => SettingsFrame(
        title: 'containers-text'.i18n(),
        settings: containersSettings(),
        target: widget.target,
        children: [
          if (SettingsHost.current.drivesWsl || _hasKube)
            SettingsSection(
              children: [
                if (_hasEngine)
                  SettingRow(
                    _engine,
                    control: ChoiceChips<ContainerEngine?>(
                      key: const ValueKey('test-container-engine'),
                      selected: ContainerService().preferredEngine,
                      onSelected: (engine) => setState(() {
                        ContainerService().setPreferredEngine(engine);
                      }),
                      choices: [
                        Choice(null, 'automatic-text'.i18n()),
                        for (final engine in ContainerEngine.values)
                          Choice(engine, engine.label),
                      ],
                    ),
                  ),
                if (SettingsHost.current.drivesWsl)
                  SettingRow.toggle(
                    _showDocker,
                    switchKey: const ValueKey('test-show-docker'),
                    checked: prefs.getBool('showDocker') ?? false,
                    onChanged: (value) => setState(() {
                      prefs.setBool('showDocker', value);
                    }),
                  ),
                if (_hasKube)
                  _text(
                    _kube,
                    boxKey: 'test-kubeconfig-path',
                    value: prefs.getString(kubeConfigPathPrefKey) ?? '',
                    placeholder: 'kubeconfigplaceholder-text'.i18n(),
                    onSave: KubeService().setKubeConfigPath,
                  ),
              ],
              advanced: [
                if (SettingsHost.current.drivesWsl) ...[
                  _address(_mirror, TextPreference.dockerMirror,
                      'https://mirror.gcr.io'),
                  _address(_repo, TextPreference.dockerRepoLink,
                      'https://registry-1.docker.io'),
                  _address(_extra, TextPreference.repoLink, turnkeyRepoLink),
                ],
              ],
            ),
          DesignCard.rows([
            DesignRow(
              key: const ValueKey('test-experimental-features-expander'),
              title: 'stilltested-text'.i18n(),
              subtitle: 'stilltestedinfo-text'.i18n(),
              onPressed: () => navigateGuarded('tools', path: '/tools'),
            ),
          ]),
        ],
      );

  SettingRow _address(
          Setting setting, TextPreference preference, String usual) =>
      _text(setting,
          boxKey: 'test-${setting.id}',
          value: preference.read(),
          placeholder: usual,
          onSave: preference.write);

  /// Not while typing: half an address is another one.
  SettingRow _text(
    Setting setting, {
    required String boxKey,
    required String value,
    required String placeholder,
    required ValueChanged<String> onSave,
  }) =>
      SettingRow(
        setting,
        shape: ControlShape.field,
        control: SavedField(
          boxKey: ValueKey(boxKey),
          label: setting.name,
          value: value,
          placeholder: placeholder,
          whileTyping: false,
          onSave: onSave,
        ),
      );
}
