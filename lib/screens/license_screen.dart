import 'package:fluent_ui/fluent_ui.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/purchase_routes.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/helpers.dart';
import 'package:wsl2distromanager/components/license/license_session.dart';
import 'package:wsl2distromanager/dialogs/license_devices_dialog.dart';
import 'package:provider/provider.dart';

class LicenseScreen extends StatefulWidget {
  const LicenseScreen({Key? key, this.appleHost, this.storeSellsPro})
      : super(key: key);

  /// Test seam. Which host's purchase routes to render; defaults to this
  /// machine's. Only tests pass it — the Windows layout has two buy cards
  /// where the Mac has one, and neither dev host can pump the other's.
  @visibleForTesting
  final bool? appleHost;

  /// Test seam. Whether the Store listing still sells Pro; defaults to what
  /// [LicenseManager.storeSellsPro] says, which is "yes" only until the
  /// scheduled flip has happened.
  @visibleForTesting
  final bool? storeSellsPro;

  @override
  State<LicenseScreen> createState() => _LicenseScreenState();
}

class _LicenseScreenState extends State<LicenseScreen> {
  late final LicenseSession _session = LicenseSession(
    host: () => mounted ? context : null,
    apple: widget.appleHost,
    storeSellsPro: widget.storeSellsPro,
  );

  @override
  void initState() {
    super.initState();
    // Reported like every other screen's. This one was the exception, which
    // left the number of people who reach the paywall — the denominator for
    // every conversion question about it — unknowable.
    plausible.event(page: 'license');
    _session.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // .value(), not create(): Provider must not dispose() this app-wide
    // singleton when the screen unmounts.
    return ChangeNotifierProvider.value(
      value: LicenseManager(),
      child: Consumer<LicenseManager>(
        builder: (context, manager, _) {
          if (_session.loading) {
            return const Center(child: ProgressRing());
          }

          return Column(
            mainAxisSize: MainAxisSize.max,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24.0),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildHeader(manager),
                          const SizedBox(height: 24),

                          if (manager.licenseKey != null &&
                              manager.keyIssue != LicenseKeyIssue.none) ...[
                            _buildKeyIssue(manager),
                            const SizedBox(height: 20),
                          ],

                          if (manager.isPro) ...[
                            _buildStatusCard(manager),
                            const SizedBox(height: 20),
                            if (manager.isKeyLicensed) ...[
                              _buildDevicesCard(manager),
                              const SizedBox(height: 20),
                            ],
                            // The feature list used to live only in the
                            // non-Pro branch, so a paying user could never
                            // see what their plan includes (audit PS-04).
                            Card(
                              padding: const EdgeInsets.all(20),
                              borderRadius: BorderRadius.circular(10),
                              child: _buildComparisonTable(),
                            ),
                          ] else ...[
                            // Not Pro: lead with the pitch, status after.
                            // Windows offers two routes while the Store sells
                            // Pro — the Store, and the website for buyers who
                            // would rather skip it — so this is a list, not a
                            // single card.
                            for (final entry in _session.routes.asMap().entries) ...[
                              _buildBuySection(entry.value,
                                  leading: entry.key == 0),
                              const SizedBox(height: 20),
                            ],
                            // Key entry belongs on every host now: a licence
                            // bought on the website has to be redeemable
                            // wherever it was bought.
                            _buildActivationSection(),
                            const SizedBox(height: 20),
                            // Shown once, under whichever buy cards this host
                            // offers, rather than repeated inside each.
                            Card(
                              padding: const EdgeInsets.all(20),
                              borderRadius: BorderRadius.circular(10),
                              child: _buildComparisonTable(),
                            ),
                            const SizedBox(height: 20),
                            _buildStatusCard(manager),
                            const SizedBox(height: 12),
                            _buildRestoreRow(),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildKeyIssue(LicenseManager manager) {
    final issue = manager.keyIssue;
    final (title, body) = licenseIssueText(issue);
    final action = switch (issue) {
      LicenseKeyIssue.paused => Button(
          key: const ValueKey('test-license-paused-recheck'),
          onPressed: _session.recheck,
          child: Text('restore-check-text'.i18n()),
        ),
      LicenseKeyIssue.deviceLimit => Button(
          key: const ValueKey('test-license-issue-devices'),
          onPressed: () => showLicenseDevicesDialog(context,
              key: manager.licenseKey, limitReached: true),
          child: Text('licensedevices-manage-btn'.i18n()),
        ),
      _ => null,
    };
    return InfoBar(
      key: ValueKey('test-license-issue-${issue.name}'),
      title: Text(title),
      content: Text(body),
      severity: issue == LicenseKeyIssue.paused
          ? InfoBarSeverity.warning
          : InfoBarSeverity.error,
      isLong: true,
      action: action,
    );
  }

  /// "Devices: 2 of 3" with the way into the list, for a key-licensed Pro
  /// install.
  Widget _buildDevicesCard(LicenseManager manager) {
    return Card(
      padding: const EdgeInsets.all(20),
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          const Icon(FluentIcons.t_v_monitor, size: 20),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('licensedevices-title'.i18n(),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  licenseDevicesText(manager),
                  key: const ValueKey('test-license-devices-count'),
                  style: TextStyle(
                      fontSize: 13, color: secondaryTextColor(context)),
                ),
              ],
            ),
          ),
          Button(
            key: const ValueKey('test-license-manage-devices'),
            onPressed: () => showLicenseDevicesDialog(context),
            child: Text('licensedevices-manage-btn'.i18n()),
          ),
        ],
      ),
    );
  }

  /// "Already bought Pro but the app shows Free?" — the entitlement probe is
  /// a single package-identity check with, before this, no way to re-run it
  /// visibly and no support path when it is wrong (audit PS-05).
  Widget _buildRestoreRow() {
    return Row(
      children: [
        // Flexible, not bare: the hint is a full sentence and in several
        // locales it is long enough to push the two controls off the row.
        Flexible(
          child: Text('restore-hint-text'.i18n(),
              style: TextStyle(
                  fontSize: 12, color: secondaryTextColor(context))),
        ),
        const SizedBox(width: 8),
        Button(
          key: const ValueKey('test-license-recheck'),
          onPressed: _session.restore,
          child: Text('restore-check-text'.i18n()),
        ),
        const SizedBox(width: 8),
        HyperlinkButton(
          onPressed: _session.openSupport,
          child: Text('restore-support-text'.i18n()),
        ),
      ],
    );
  }

  Widget _buildHeader(LicenseManager manager) {
    final accent = FluentTheme.of(context).accentColor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withValues(alpha: 0.25),
                accent.withValues(alpha: 0.08),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(FluentIcons.crown, size: 22, color: accent),
        ),
        const SizedBox(width: 14),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The nav item and the page it opens now share a name — the nav
            // said "Upgrade to Pro" and the page said "License" (audit PS-06).
            Text(
              manager.isPro
                  ? 'license-text'.i18n()
                  : 'upgrade-pro-text'.i18n(),
              style: FluentTheme.of(context).typography.titleLarge,
            ),
            const SizedBox(height: 2),
            Text(
              'store-buy-info-text'.i18n(),
              style: FluentTheme.of(context).typography.bodyStrong?.copyWith(
                    color: secondaryTextColor(context),
                    fontWeight: FontWeight.normal,
                  ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatusCard(LicenseManager manager) {
    final isPro = manager.isPro;
    final color = isPro
        ? FluentTheme.of(context).accentColor
        : secondaryTextColor(context);
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: isDark ? 0.16 : 0.12),
            color.withValues(alpha: isDark ? 0.04 : 0.03),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isPro ? FluentIcons.crown : FluentIcons.info,
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isPro ? 'plan-pro'.i18n() : 'plan-free'.i18n(),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  licensePlanDetailKey(manager, apple: isAppleHost).i18n(),
                  style: const TextStyle(fontSize: 14, height: 1.4),
                ),
                if (manager.isKeyLicensed && manager.licenseKey != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    manager.licenseKey!,
                    key: const ValueKey('test-license-key-display'),
                    style: TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      color: secondaryTextColor(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One purchase route as a card. The Store card leads on Windows while the
  /// Store still sells Pro and the website card follows it; everywhere else
  /// the website card is the only one, and leads.
  ///
  /// [leading] is whether this is the first card on the screen. The first
  /// card keeps the original test keys whichever route it happens to be, so
  /// what the rest of the suite looks for is always the CTA the screen leads
  /// with.
  Widget _buildBuySection(PurchaseRoute route, {required bool leading}) {
    final isStore = route.id == PurchaseRouteId.store;
    final salePrice = _session.salePrice(route);
    return Card(
      padding: const EdgeInsets.all(20),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            route.titleKey.i18n(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            route.detailKey.i18n(),
            style: TextStyle(fontSize: 13, color: secondaryTextColor(context)),
          ),
          const SizedBox(height: 8),
          // The one question every buyer has first was the one thing the
          // screen never answered (audit PS-02). A website card quotes the
          // live price in this machine's currency; a Store page shows the
          // buyer's own currency itself.
          if (salePrice != null) ...[
            Text(
              _session.saleLine,
              key: const ValueKey('test-license-sale'),
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: FluentTheme.of(context).accentColor),
            ),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: _session.quotedPrice(route)?.text ?? '',
                  style: TextStyle(
                      fontWeight: FontWeight.normal,
                      color: secondaryTextColor(context),
                      decoration: TextDecoration.lineThrough),
                ),
                const TextSpan(text: '  '),
                TextSpan(text: route.priceKey.i18n([salePrice.text])),
              ]),
              key: ValueKey(
                  leading ? 'test-license-price' : 'test-license-web-price'),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ] else
            Text(
              _session.priceLine(route),
              key: ValueKey(
                  leading ? 'test-license-price' : 'test-license-web-price'),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: ValueKey(leading
                  ? 'test-license-store-button'
                  : 'test-license-web-buy-button'),
              onPressed: () => _session.openBuyPage(route),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(isStore ? FluentIcons.shop : FluentIcons.globe,
                        size: 16),
                    const SizedBox(width: 8),
                    Text(route.buttonKey.i18n()),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Key entry, on every host. Two ways in: the browser hands the key over
  /// through `wslmanager://` right after checkout — macOS only for now, since
  /// it is the only runner that registers the scheme — or the user pastes it
  /// here, which is also the path for a second machine, where no purchase
  /// just happened.
  Widget _buildActivationSection() {
    return Card(
      padding: const EdgeInsets.all(20),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'activate-title'.i18n(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            activateDetailKeyFor(
                    apple: _session.apple,
                    storeSellsPro: _session.storeSellsPro)
                .i18n(),
            style: TextStyle(fontSize: 13, color: secondaryTextColor(context)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextBox(
                  key: const ValueKey('test-license-key-field'),
                  controller: _session.key,
                  placeholder: 'WSLM-XXXXX-XXXXX-XXXXX-XXXXX',
                  onSubmitted: (_) => _session.activate(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('test-license-activate'),
                onPressed: _session.activating ? null : _session.activate,
                child: _session.activating
                    ? const SizedBox(
                        width: 16, height: 16, child: ProgressRing(strokeWidth: 2))
                    : Text('activate-btn'.i18n()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'license-device-privacy-text'.i18n(),
            key: const ValueKey('test-license-device-privacy'),
            style: TextStyle(fontSize: 12, color: secondaryTextColor(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonTable() {
    final accent = FluentTheme.of(context).accentColor;
    const columnWidth = 64.0;
    Widget cell(bool included) => SizedBox(
          width: columnWidth,
          child: Semantics(
            label: included
                ? 'included-text'.i18n()
                : 'notincluded-text'.i18n(),
            child: Icon(
              included ? FluentIcons.check_mark : FluentIcons.cancel,
              size: 14,
              color: included ? accent : secondaryTextColor(context),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'compare-plans-text'.i18n(),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: surfaceBorderColor(context)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: subtleFillColor(context),
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(8)),
                ),
                child: Row(
                  children: [
                    const Expanded(child: SizedBox.shrink()),
                    SizedBox(
                      width: columnWidth,
                      child: Text('plan-free-short'.i18n(),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11,
                              color: secondaryTextColor(context))),
                    ),
                    SizedBox(
                      width: columnWidth,
                      child: Text('plan-pro-short'.i18n(),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: accent)),
                    ),
                  ],
                ),
              ),
              for (final (feature, free) in planFeatures(apple: isAppleHost))
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(feature.i18n(),
                            style: const TextStyle(fontSize: 12)),
                      ),
                      cell(free),
                      cell(true),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('* ',
                style: TextStyle(
                    fontSize: 11, color: secondaryTextColor(context))),
            Expanded(
              child: Text(
                'byok-required-note'.i18n(),
                style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: secondaryTextColor(context)),
              ),
            ),
          ],
        ),
      ],
    );
  }

}
