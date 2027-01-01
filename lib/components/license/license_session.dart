import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:localization/localization.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wsl2distromanager/api/deep_link.dart';
import 'package:wsl2distromanager/api/license_manager.dart';
import 'package:wsl2distromanager/api/number_format.dart';
import 'package:wsl2distromanager/api/pricing.dart';
import 'package:wsl2distromanager/api/purchase_routes.dart';
import 'package:wsl2distromanager/api/vm/vm_platform.dart';
import 'package:wsl2distromanager/components/analytics.dart';
import 'package:wsl2distromanager/components/constants.dart';
import 'package:wsl2distromanager/components/notify.dart';
import 'package:wsl2distromanager/dialogs/license_devices_dialog.dart';

/// One visit to the licence page: the entitlement, the prices and the key
/// being entered.
class LicenseSession extends ChangeNotifier {
  /// [host] is asked for the place of a dialog, and answers null once the
  /// page is gone.
  LicenseSession({
    required BuildContext? Function() host,
    bool? apple,
    bool? storeSellsPro,
  })  : _host = host,
        _apple = apple,
        _storeSells = storeSellsPro {
    // Defer init to avoid setState during build (LicenseManager
    // ChangeNotifier triggers rebuilds that cascade into the page's own).
    SchedulerBinding.instance.addPostFrameCallback((_) => load());

    // Listened for on every host: a key bought on the website unlocks Pro
    // anywhere, and only macOS registers the scheme today, so on Windows and
    // Linux the channel simply has nothing on the other end and both calls
    // are inert rather than wrong.
    _deepLinks.listen(_handleLink);
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      final pending = await _deepLinks.takePendingLink();
      if (pending != null) _handleLink(pending);
    });
  }

  final BuildContext? Function() _host;
  final bool? _apple;
  final bool? _storeSells;
  final DeepLinkService _deepLinks = DeepLinkService();
  final TextEditingController key = TextEditingController();
  bool _disposed = false;

  bool get apple => _apple ?? isAppleHost;

  /// Whether the Microsoft Store listing still sells Pro. Asked again for
  /// every build, so that every part of the page tells the same story on the
  /// day the listing flips.
  bool get storeSellsPro => _storeSells ?? LicenseManager.storeSellsPro;

  /// The ways this host can buy Pro today.
  List<PurchaseRoute> get routes =>
      purchaseRoutesFor(apple: apple, storeSellsPro: storeSellsPro);

  bool loading = false;
  bool activating = false;

  /// What the website cards quote. Starts on the compiled-in US dollar
  /// amounts so the first frame has a price, and moves to the live prices
  /// in this machine's currency once the catalogue and the OS region have
  /// been read. A Store card never uses it: the Store page has its own.
  PricingQuote _quote = PricingQuote.bundled();

  /// The running sale's last day, written out ("6 January"); empty until
  /// the quote with the sale in it has loaded.
  String _saleLastDay = '';

  void _change(VoidCallback change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    key.dispose();
    super.dispose();
  }

  /// A `wslmanager://license?key=...` link from the browser after checkout.
  /// Fills the field as well as activating, so a failure leaves the user
  /// with something to retry rather than an empty box.
  void _handleLink(Uri link) {
    final linked = DeepLinkService.licenseKeyOf(link);
    if (linked == null || _disposed) return;
    key.text = linked;
    activate();
  }

  Future<void> activate() async {
    final entered = key.text.trim();
    if (entered.isEmpty || activating) return;

    _change(() => activating = true);
    final result = await LicenseManager().activate(entered);
    if (_disposed) return;
    _change(() => activating = false);

    switch (result) {
      case LicenseActivation.success:
        _activated();
        break;
      case LicenseActivation.invalid:
      case LicenseActivation.deactivated:
        Notify.message('activate-invalid-text'.i18n(),
            severity: InfoBarSeverity.error);
        break;
      case LicenseActivation.network:
        _tellOffline();
        break;
      case LicenseActivation.deviceLimit:
        // The key is good, the slots are taken: show which, so one can be
        // freed and this device activated without leaving the dialog.
        final context = _host();
        if (context == null || !context.mounted) return;
        final activated = await showLicenseDevicesDialog(context,
            key: entered, limitReached: true);
        if (activated && !_disposed) _activated();
        break;
    }
  }

  void _activated() {
    key.clear();
    Notify.message('activate-success-text'.i18n(),
        severity: InfoBarSeverity.success);
  }

  void _tellOffline() => Notify.message('activate-network-text'.i18n(),
      severity: InfoBarSeverity.warning);

  /// Asks the service again now, for the "Check again" on a paused licence.
  Future<void> recheck() async {
    final result = await LicenseManager().revalidate();
    if (!_disposed && result == LicenseActivation.network) _tellOffline();
  }

  /// Re-reads the entitlement. With [askStore], also asks the Store when
  /// this user acquired the app — the only evidence a reinstalled Store copy
  /// has — and waits for the answer, so "Check again" reports what the
  /// Store said rather than what it said a day ago.
  Future<void> load({bool askStore = false}) async {
    if (_disposed) return;
    _change(() => loading = true);
    await LicenseManager().init();
    if (askStore) await LicenseManager().restoreFromStore(force: true);
    if (_disposed) return;
    _change(() => loading = false);
    // Only once the entitlement is known: a Pro user is shown no buy card,
    // so there is no price to quote and nothing to fetch for them.
    if (!LicenseManager().isPro) await _loadQuote();
  }

  /// "Already bought Pro but the app shows Free?"
  Future<void> restore() async {
    await load(askStore: true);
    if (_disposed) return;
    final found = LicenseManager().isPro;
    Notify.message(
        found
            ? 'restore-found-text'.i18n()
            : restoreNotFoundKeyFor(storeSellsPro: storeSellsPro).i18n(),
        severity: found ? InfoBarSeverity.success : InfoBarSeverity.warning);
  }

  Future<void> openSupport() async {
    try {
      await launchUrl(Uri.parse(githubIssues),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// Whether the quote has been asked for; once is enough per visit, and
  /// "Check again" re-reads the entitlement without re-asking for prices.
  bool _quoteRequested = false;

  /// The live prices, in this machine's currency. Never throws and never
  /// leaves the card empty: the service answers with the last document it
  /// fetched, or the compiled-in dollars, when the website is unreachable.
  Future<void> _loadQuote() async {
    if (_quoteRequested) return;
    _quoteRequested = true;
    final quote = await PricingService().quote();
    final lastDay = await quote.sale?.finalDayText(numberLocale) ?? '';
    _change(() {
      _quote = quote;
      _saleLastDay = lastDay;
    });
  }

  /// What a website route is sold at right now: the live quote, or the
  /// compiled-in dollars until one arrives. Null for the Store, whose own
  /// page shows the price.
  LocalizedPrice? quotedPrice(PurchaseRoute route) {
    final lookupKey = route.lookupKey;
    if (lookupKey == null) return null;
    return _quote[lookupKey] ?? PricingQuote.bundled()[lookupKey];
  }

  /// The price line for one card: the live quote for a website route, the
  /// fixed copy for the Store.
  String priceLine(PurchaseRoute route) {
    if (route.lookupKey == null) return route.priceKey.i18n();
    return route.priceKey.i18n([quotedPrice(route)?.text ?? '']);
  }

  /// What a website route costs while a sale covers it, or null. The
  /// website's buy page applies the discount at checkout on its own.
  LocalizedPrice? salePrice(PurchaseRoute route) {
    final lookupKey = route.lookupKey;
    if (lookupKey == null) return null;
    return _quote.salePriceOf(lookupKey);
  }

  /// What the sale is and when it ends. Only with a [salePrice].
  String get saleLine => [
        'sale-applied-text'.i18n(
            [_quote.sale!.nameIn(numberLocale), _quote.sale!.percentText]),
        if (_saleLastDay.isNotEmpty) 'sale-ends-text'.i18n([_saleLastDay]),
      ].join(' ');

  Future<void> openBuyPage(PurchaseRoute route) async {
    // Before the launch, not after: the Store and the website are counted
    // the same way whether or not the handover works, and a throw below
    // must not lose the click.
    final price = salePrice(route) ?? quotedPrice(route);
    plausible.event(name: 'license_buy_clicked', props: {
      'route': route.id.name,
      'host': apple ? 'macos' : 'windows',
      // What the buyer was quoted, so a click can be set against the
      // price and the currency it was made at — and a price change can be
      // read off the clicks rather than guessed from the calendar.
      if (price != null) 'currency': price.currency,
      if (price != null) 'amount': '${price.amount}',
      if (salePrice(route) != null) 'sale': _quote.sale!.id,
    });

    // No canLaunchUrl gate: on Windows it reports false for perfectly
    // launchable https URLs, which silently disabled the one thing this
    // screen asks the user to do (audit PS-07).
    try {
      await launchUrl(Uri.parse(route.url),
          mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

/// Why a stored key stopped unlocking Pro, and the one thing to do about it.
/// Pausing after the offline grace is never presented as a loss: nothing the
/// user made goes anywhere, Pro simply waits for a check-in.
(String title, String body) licenseIssueText(LicenseKeyIssue issue) =>
    switch (issue) {
      LicenseKeyIssue.paused => (
          'license-paused-title'.i18n(),
          'license-paused-text'.i18n(['${LicenseManager.offlineGrace.inDays}']),
        ),
      LicenseKeyIssue.deviceLimit => (
          'licensedevices-limit-title'.i18n(),
          'license-limit-lost-text'.i18n(),
        ),
      LicenseKeyIssue.deactivated => (
          'license-deactivated-title'.i18n(),
          'license-deactivated-text'.i18n(),
        ),
      LicenseKeyIssue.invalid || LicenseKeyIssue.none => (
          'license-invalid-title'.i18n(),
          'license-invalid-text'.i18n(),
        ),
    };

/// "Active on 2 of 3 devices."
String licenseDevicesText(LicenseManager manager) => manager.deviceLimit > 0
    ? 'licensedevices-count-text'
        .i18n(['${manager.devicesUsed}', '${manager.deviceLimit}'])
    : 'licensedevices-hint-text'.i18n();

/// The key of what the plan is, in a sentence.
String licensePlanDetailKey(LicenseManager manager, {required bool apple}) =>
    manager.isPro
        ? (manager.isKeyLicensed ? 'plan-key-detail' : 'plan-store-detail')
        : (apple ? 'plan-free-detail-vm' : 'plan-free-detail');

/// What the app can do, and whether that is free. Everything is in Pro.
List<(String key, bool free)> planFeatures({required bool apple}) => [
      // On macOS the free tier manages native VMs.
      (
        apple ? 'core-vm-management-feature' : 'core-wsl-management-feature',
        true
      ),
      ('ai-config-assistant-feature', false),
      // "Smart Recommendations" and "Script Generation" are gone: the first
      // ships in the free tier and the second does not exist anywhere in the
      // app, so both rows were selling something other than what Pro is
      // (audit PS-01).
      ('error-diagnosis-feature', false),
      // Listed on every host: AppleVmApi sets `aiWorkspace: true`, so the Mac
      // build does ship it. Hiding the row here sold macOS buyers a Pro tier
      // with a feature missing that they were in fact paying for.
      ('ai-workspace-feature', false),
      ('mcp-server-feature', false),
      ('web-dashboard-feature', false),
    ];
