import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/purchase_routes.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/license/license_session.dart';
import 'package:wsl2distromanager/components/script_editor.dart';
import 'package:wsl2distromanager/design/components/ask_card.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/cards.dart';
import 'package:wsl2distromanager/design/components/fold_line.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/page_head.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/dialogs/license_devices_dialog.dart';

/// `/license`: what Pro is and what it costs, or that one has it.
class NextProPage extends StatefulWidget {
  const NextProPage({super.key});

  /// Another host's ways to buy, for tests.
  @visibleForTesting
  static bool? appleOverride;
  @visibleForTesting
  static bool? storeSellsProOverride;

  @override
  State<NextProPage> createState() => _NextProPageState();
}

class _NextProPageState extends State<NextProPage> {
  late final LicenseSession _session = LicenseSession(
    host: () => mounted ? context : null,
    apple: NextProPage.appleOverride,
    storeSellsPro: NextProPage.storeSellsProOverride,
  );
  late final Listenable _changes =
      Listenable.merge([_session, LicenseManager()]);

  @override
  void initState() {
    super.initState();
    plausible.event(page: 'license');
    // The first thing that asks for it would be a build.
    _session;
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          if (_session.loading) return const Center(child: ProgressRing());
          final manager = LicenseManager();
          return DesignPage(children: [
            manager.isPro
                ? PageHead('license-text'.i18n(), tag: const ProTag())
                : PageHead('upgrade-pro-text'.i18n(),
                    about: 'store-buy-info-text'.i18n()),
            const SizedBox(height: 20),
            if (manager.licenseKey != null &&
                manager.keyIssue != LicenseKeyIssue.none) ...[
              _issue(manager),
              const SizedBox(height: 12),
            ],
            if (manager.isPro) ..._licensed(manager) else ..._offer(),
          ]);
        },
      );

  Widget _issue(LicenseManager manager) {
    final issue = manager.keyIssue;
    final (title, about) = licenseIssueText(issue);
    return AskCard(
      key: ValueKey('test-license-issue-${issue.name}'),
      bad: issue != LicenseKeyIssue.paused,
      icon: issue == LicenseKeyIssue.paused
          ? FluentIcons.pause_circle_20_regular
          : FluentIcons.error_circle_20_regular,
      title: title,
      about: about,
      button: switch (issue) {
        LicenseKeyIssue.paused => FilledButton(
            key: const ValueKey('test-license-paused-recheck'),
            onPressed: _session.recheck,
            child: Text('restore-check-text'.i18n()),
          ),
        LicenseKeyIssue.deviceLimit => FilledButton(
            key: const ValueKey('test-license-issue-devices'),
            onPressed: () => showLicenseDevicesDialog(context,
                key: manager.licenseKey, limitReached: true),
            child: Text('licensedevices-manage-btn'.i18n()),
          ),
        // The field for the key is on this page.
        _ => null,
      },
    );
  }

  List<Widget> _licensed(LicenseManager manager) {
    final typography = FluentTheme.of(context).typography;
    final tokens = DesignTokens.from(context);
    final key = manager.licenseKey;
    return [
      DesignCard.rows([
        DesignRow(
          leading: const TintTile(
              icon: FluentIcons.checkmark_20_regular, tint: Tint.green),
          title: 'plan-pro'.i18n(),
          subtitle: licensePlanDetailKey(manager, apple: _session.apple).i18n(),
        ),
        if (manager.isKeyLicensed) ...[
          if (key != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: Row(children: [
                Icon(FluentIcons.key_20_regular,
                    size: 22 * growInRow(context), color: tokens.text),
                const SizedBox(width: 16),
                Expanded(
                  child: SelectableText(
                    key,
                    key: const ValueKey('test-license-key-display'),
                    style: typography.body?.copyWith(
                        fontFamily: kScriptFont,
                        fontFamilyFallback: kScriptFontFallback),
                  ),
                ),
              ]),
            ),
          DesignRow(
            key: const ValueKey('test-license-manage-devices'),
            icon: FluentIcons.laptop_20_regular,
            title: 'licensedevices-title'.i18n(),
            subtitle: licenseDevicesText(manager),
            onPressed: () => showLicenseDevicesDialog(context),
          ),
        ],
      ]),
      const SizedBox(height: 12),
      DesignCard(child: _Features(apple: _session.apple)),
    ];
  }

  List<Widget> _offer() {
    final routes = _session.routes;
    return [
      DesignCard(
        padding: const EdgeInsets.all(24),
        child: LayoutBuilder(builder: (context, box) {
          final issue = LicenseManager().licenseKey == null
              ? LicenseKeyIssue.none
              : LicenseManager().keyIssue;
          final offer = _Offer(
            session: _session,
            route: routes.first,
            leading: true,
            // Not next to the one that mends the key somebody has.
            filled: issue != LicenseKeyIssue.paused &&
                issue != LicenseKeyIssue.deviceLimit,
          );
          return hasRoom(context, box.maxWidth, from: 620)
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 6, child: _Features(apple: _session.apple)),
                  const SizedBox(width: 32),
                  Expanded(flex: 5, child: offer),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    offer,
                    const SizedBox(height: 24),
                    _Features(apple: _session.apple),
                  ],
                );
        }),
      ),
      for (final route in routes.skip(1)) ...[
        const SizedBox(height: 12),
        DesignCard(
          padding: const EdgeInsets.all(24),
          child: _Offer(session: _session, route: route, leading: false),
        ),
      ],
      const SizedBox(height: 12),
      _keyCard(),
      const SizedBox(height: 12),
      DesignCard.rows([
        DesignRow(
          key: const ValueKey('test-license-recheck'),
          icon: FluentIcons.arrow_clockwise_20_regular,
          title: 'restore-hint-text'.i18n(),
          subtitle: 'restore-check-text'.i18n(),
          onPressed: _session.restore,
        ),
        DesignRow(
          key: const ValueKey('test-license-support'),
          icon: FluentIcons.question_circle_20_regular,
          title: 'restore-support-text'.i18n(),
          onPressed: _session.openSupport,
        ),
      ]),
    ];
  }

  Widget _keyCard() {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    final field = DesignTextBox(
      key: const ValueKey('test-license-key-field'),
      controller: _session.key,
      label: 'activate-title'.i18n(),
      placeholder: 'WSLM-XXXXX-XXXXX-XXXXX-XXXXX',
      onSubmitted: (_) => _session.activate(),
    );
    final button = Button(
      key: const ValueKey('test-license-activate'),
      onPressed: _session.activating ? null : _session.activate,
      child: ButtonLabel('activate-btn'.i18n(),
          icon: FluentIcons.key_20_regular, busy: _session.activating),
    );
    return DesignCard(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('activate-title'.i18n(), style: typography.subtitle),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) => hasRoom(context, box.maxWidth, from: 440)
              ? Row(children: [
                  Expanded(child: field),
                  const SizedBox(width: 10),
                  button,
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [field, const SizedBox(height: 10), button],
                ),
        ),
        const SizedBox(height: 14),
        Text('license-device-privacy-text'.i18n(),
            key: const ValueKey('test-license-device-privacy'), style: quiet),
        const SizedBox(height: 6),
        FoldLine(
          key: const ValueKey('test-license-where-key'),
          title: 'prowherekey-text'.i18n(),
          text: activateDetailKeyFor(
                  apple: _session.apple, storeSellsPro: _session.storeSellsPro)
              .i18n(),
        ),
      ]),
    );
  }
}

/// One way to buy: its price, and the button that goes there.
class _Offer extends StatelessWidget {
  const _Offer({
    required this.session,
    required this.route,
    required this.leading,
    this.filled = false,
  });

  final LicenseSession session;
  final PurchaseRoute route;

  /// The first of them.
  final bool leading;

  /// The main button of the page.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final onSale = session.salePrice(route) != null;
    final label = ButtonLabel(route.buttonKey.i18n(),
        icon: route.id == PurchaseRouteId.store
            ? FluentIcons.building_shop_20_regular
            : FluentIcons.globe_20_regular);
    final key = ValueKey(
        leading ? 'test-license-store-button' : 'test-license-web-buy-button');
    void buy() => session.openBuyPage(route);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(route.titleKey.i18n(), style: typography.subtitle),
      if (onSale) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: tokens.proFill,
            borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
            border: tokens.proFill == tokens.card
                ? Border.all(color: tokens.line)
                : null,
          ),
          child: Text(session.saleLine,
              key: const ValueKey('test-license-sale'),
              style: typography.caption
                  ?.copyWith(color: tokens.onPro, fontWeight: FontWeight.w600)),
        ),
      ],
      const SizedBox(height: 10),
      _price(context),
      // The first says only what the list beside it says already.
      if (!leading) ...[
        const SizedBox(height: 8),
        Text(route.detailKey.i18n(),
            style: typography.caption?.copyWith(color: tokens.textQuiet)),
      ],
      const SizedBox(height: 18),
      filled
          ? FilledButton(key: key, onPressed: buy, child: label)
          : Button(key: key, onPressed: buy, child: label),
    ]);
  }

  /// The amount large, the rest of its sentence as text.
  Widget _price(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final key =
        ValueKey(leading ? 'test-license-price' : 'test-license-web-price');
    final before = session.quotedPrice(route);
    if (before == null) {
      return Text(session.priceLine(route),
          key: key, style: typography.bodyStrong);
    }
    final now = session.salePrice(route);
    const mark = '\u0001';
    final sentence = route.priceKey.i18n([mark]).split(mark);
    return Text.rich(
      TextSpan(style: typography.body, children: [
        if (now != null) ...[
          TextSpan(
            text: before.text,
            style: TextStyle(
                color: tokens.textQuiet,
                decoration: TextDecoration.lineThrough),
          ),
          const TextSpan(text: '  '),
        ],
        TextSpan(text: sentence.first),
        TextSpan(text: (now ?? before).text, style: typography.title),
        TextSpan(text: sentence.skip(1).join()),
      ]),
      key: key,
    );
  }
}

/// What the app can do, and what of it is free.
class _Features extends StatelessWidget {
  const _Features({required this.apple});

  final bool apple;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final quiet = typography.caption?.copyWith(color: tokens.textQuiet);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (feature, free) in planFeatures(apple: apple))
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: Row(children: [
              Icon(FluentIcons.checkmark_circle_20_regular,
                  size: 21 * growInRow(context), color: tokens.good),
              const SizedBox(width: 12),
              Expanded(child: Text(feature.i18n(), style: typography.body)),
              if (free) ...[
                const SizedBox(width: 10),
                Text('plan-free-short'.i18n(), style: quiet),
              ],
            ]),
          ),
        ),
      const SizedBox(height: 4),
      Text('* ${'byok-required-note'.i18n()}', style: quiet),
    ]);
  }
}
