// The custom-distro distribution screen: `/etc/wsl-distribution.conf`,
// `.wsl` packaging, and `wsl --install --from-file`.
//
// ## Why this is a screen and not a dialog
//
// Phase 05 asks for the **L**-sized surfaces to follow `create_screen.dart`'s
// precedent — a dedicated screen for anything with long-running progress. That
// is not a formality here: packaging a distro is `wsl --export` over the whole
// root filesystem, routinely several gigabytes and several minutes, and
// installing a `.wsl` is the same amount of work in the other direction. A
// dialog hides the progress notifications behind itself and invites an
// accidental dismiss halfway through.
//
// It is also more than one step. The distribution config has to be *right*
// before the export happens, because the export is what freezes it into the
// package — so the config editor, the readiness check and the packaging button
// belong on one surface, in that order, where the user can see the checks turn
// green before spending the minutes.
//
// The findings this closes are in doc/audit/wsl-docs/features.md F-8 and the
// ordered list's P05-24.

import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/distro_package.dart';
import 'package:wsl2distromanager/api/wsl_distribution_conf.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/debounced_text_box.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/named_button.dart';
import 'package:wsl2distromanager/components/tools/package_session.dart';

export 'package:wsl2distromanager/components/tools/package_session.dart';

/// Custom-distro distribution screen.
class PackagePage extends StatefulWidget {
  const PackagePage({super.key});

  @override
  State<PackagePage> createState() => PackagePageState();
}

class PackagePageState extends State<PackagePage> {
  late final PackageSession _session = PackageSession()..addListener(_changed);

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'package');
    _session;
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    if (_session.loading) {
      return const Center(child: ProgressRing());
    }

    final theme = FluentTheme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('custompackage-text'.i18n(),
                style: theme.typography.titleLarge),
            const SizedBox(height: 4),
            Text('custompackageinfo-text'.i18n(),
                style: theme.typography.caption),
            const SizedBox(height: 16),

            // Everything on this screen needs WSL 2.4.4
            // (`build-custom-distro.md:16`). Saying so beats letting
            // `--from-file` come back as "Invalid command line option".
            if (!_session.supported)
              Padding(
                padding: const EdgeInsets.only(bottom: 16.0),
                child: InfoBar(
                  title: Text('requireswsl-text'.i18n(['2.4.4'])),
                  content: Text('custompackageunsupported-text'.i18n()),
                  severity: InfoBarSeverity.warning,
                  isLong: true,
                ),
              ),

            _distributionConfSection(theme),
            const SizedBox(height: 24),
            _readinessSection(theme),
            const SizedBox(height: 24),
            _packageSection(theme),
            const SizedBox(height: 24),
            _installSection(theme),
          ],
        ),
      ),
    );
  }

  Widget _heading(String key, String infoKey, FluentThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(key.i18n(), style: theme.typography.subtitle),
          const SizedBox(height: 2),
          Text(infoKey.i18n(), style: theme.typography.caption),
          const SizedBox(height: 8),
        ],
      );

  Widget _distributionConfSection(FluentThemeData theme) {
    final conf = _session.conf;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('distributionconf-text', 'distributionconfinfo-text', theme),
        Row(
          children: [
            Expanded(
              child: ComboBox<String>(
                key: const ValueKey('test-package-distro'),
                isExpanded: true,
                value: _session.selected,
                placeholder: Text('selectdistro-text'.i18n()),
                items: <ComboBoxItem<String>>[
                  for (final distro in _session.distros)
                    ComboBoxItem<String>(
                        value: distro, child: Text(distroLabel(distro))),
                ],
                onChanged: _session.busy ? null : _session.select,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_session.unreachable)
          InfoBar(
            title: Text('distrounreachable-text'.i18n()),
            severity: InfoBarSeverity.error,
          )
        else if (conf != null) ...[
          for (final section in distributionConfSectionLabels.entries) ...[
            Expander(
              header: Text(section.value.i18n()),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final setting in distributionConfSettings
                      .where((s) => s.section == section.key))
                    _field(conf, setting, theme),
                  if (section.key == 'oobe')
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('writeoobescriptinfo-text'.i18n(),
                              style: theme.typography.caption),
                          const SizedBox(height: 4),
                          Button(
                            key: const ValueKey('test-package-oobe'),
                            onPressed: _session.busy ? null : _session.writeSampleOobe,
                            child: Text('writeoobescript-text'.i18n()),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  /// One key, rendered as its documented value type.
  Widget _field(WslDistributionConfFile conf, DistributionConfSetting setting,
      FluentThemeData theme) {
    final value = conf.get(setting.section, setting.key);
    final isSet = value != null;

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (setting.isToggle) ...[
          Padding(
            padding: const EdgeInsets.only(top: 2.0),
            child: ToggleSwitch(
              checked: isSet
                  ? value.trim().toLowerCase() == 'true'
                  : (setting.defaultOn ?? false),
              onChanged:
                  _session.busy ? null : (v) => _session.write(setting, v ? 'true' : 'false'),
            ),
          ),
          const SizedBox(width: 8.0),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(setting.labelKey.i18n()),
              const SizedBox(height: 2.0),
              Text(setting.infoKey.i18n(), style: theme.typography.caption),
              if (!isSet)
                Text('settingunset-text'.i18n(),
                    style: theme.typography.caption
                        ?.copyWith(color: theme.accentColor)),
            ],
          ),
        ),
        // The third state: removing the line is what lets WSL's own default
        // apply again. Writing the default back is not the same thing.
        if (isSet)
          NamedIconButton(
            label: 'resettodefault-text'.i18n(),
            icon: FluentIcons.undo,
            onPressed: _session.busy ? null : () => _session.write(setting, null),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          if (!setting.isToggle) ...[
            const SizedBox(height: 4.0),
            DebouncedTextBox(
              key: ValueKey('${setting.section}-${setting.key}-${_session.selected}'),
              initialValue: value ?? '',
              placeholder: setting.placeholder,
              enabled: !_session.busy,
              // An emptied box means unset, which removes the line rather than
              // pinning the key to an empty value.
              onCommit: (text) =>
                  _session.write(setting, text.isEmpty ? null : text.trim()),
            ),
          ],
        ],
      ),
    );
  }

  Widget _readinessSection(FluentThemeData theme) {
    final conf = _session.conf;
    if (conf == null) return const SizedBox.shrink();

    final issues = _session.issues;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('packagereadiness-text', 'packagereadinessinfo-text', theme),
        if (issues.isEmpty)
          InfoBar(
            key: const ValueKey('test-package-ready'),
            title: Text('packageready-text'.i18n()),
            severity: InfoBarSeverity.success,
          )
        else
          for (final issue in issues)
            Padding(
              padding: const EdgeInsets.only(bottom: 6.0),
              child: InfoBar(
                title: Text(issue.messageKey.i18n(issue.args)),
                severity: issue.isError
                    ? InfoBarSeverity.error
                    : InfoBarSeverity.warning,
                isLong: true,
              ),
            ),
      ],
    );
  }

  Widget _packageSection(FluentThemeData theme) {
    final canPackage =
        _session.supported && !_session.busy && _session.selected != null && !_session.unreachable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('packagedistro-text', 'packagedistroinfo-text', theme),
        Row(
          children: [
            Expanded(
              child: TextBox(
                controller: _session.output,
                enabled: !_session.busy,
                placeholder: 'C:\\WSL2-Distros\\packages\\my-distro.wsl',
              ),
            ),
            const SizedBox(width: 8),
            Button(
              onPressed: _session.busy ? null : _session.pickOutput,
              child: Text('choosefolder-text'.i18n()),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            ComboBox<String>(
              value: _session.format,
              items: <ComboBoxItem<String>>[
                for (final format in kWslPackageFormats)
                  ComboBoxItem<String>(value: format, child: Text(format)),
              ],
              onChanged: _session.busy
                  ? null
                  : (value) => _session.format = value ?? _session.format,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text('packageformatinfo-text'.i18n(),
                  style: theme.typography.caption),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey('test-package-button'),
          onPressed: canPackage ? _session.pack : null,
          child: _session.busy
              ? const SizedBox.square(
                  dimension: 16, child: ProgressRing(strokeWidth: 2.0))
              : Text('createpackage-text'.i18n()),
        ),
      ],
    );
  }

  Widget _installSection(FluentThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('installfromfile-text', 'installfromfileinfo-text', theme),
        Row(
          children: [
            Expanded(
              child: Text(_session.installFile ?? 'packagenofile-text'.i18n(),
                  style: theme.typography.caption),
            ),
            const SizedBox(width: 8),
            Button(
              key: const ValueKey('test-package-pick'),
              onPressed: _session.busy ? null : _session.pickInstallFile,
              child: Text('selectfile-text'.i18n()),
            ),
          ],
        ),
        const SizedBox(height: 8),
        InfoLabel(
          label: 'name-text'.i18n(),
          child: TextBox(
            controller: _session.installName,
            enabled: !_session.busy,
            placeholder: 'my-distro',
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey('test-install-button'),
          onPressed:
              (_session.supported && !_session.busy && _session.installFile != null) ? _session.install : null,
          child: Text('installpackage-text'.i18n()),
        ),
      ],
    );
  }
}
