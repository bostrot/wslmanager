import 'package:fluent_ui/fluent_ui.dart' hide FluentIcons;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:localization/localization.dart';
import 'package:wsl2distromanager/api/cloud_init.dart';
import 'package:wsl2distromanager/api/experimental_features.dart';
import 'package:wsl2distromanager/design/add/system_offer.dart';
import 'package:wsl2distromanager/design/components/basics.dart';
import 'package:wsl2distromanager/design/components/choice.dart';
import 'package:wsl2distromanager/design/components/page.dart';
import 'package:wsl2distromanager/design/components/text_box.dart';
import 'package:wsl2distromanager/design/tokens.dart';
import 'package:wsl2distromanager/nav/router.dart';

/// Systems to choose from, as cards.
class SystemGrid extends StatelessWidget {
  const SystemGrid({
    super.key,
    required this.offers,
    required this.selected,
    required this.onSelected,
    this.columns = 3,
  });

  final List<SystemOffer> offers;

  /// The name of the chosen one, or null.
  final String? selected;
  final ValueChanged<SystemOffer> onSelected;

  /// Side by side, where there is room.
  final int columns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          const gap = 12.0;
          var across = columns;
          while (across > 1 &&
              !hasRoom(context, box.maxWidth, from: across * 200)) {
            across--;
          }
          final width =
              ((box.maxWidth - gap * (across - 1)) / across).floorToDouble();
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final offer in offers)
              SizedBox(
                width: width,
                child: _SystemCard(
                  offer: offer,
                  selected: offer.name == selected,
                  onPressed: () => onSelected(offer),
                ),
              ),
          ]);
        },
      );
}

class _SystemCard extends StatelessWidget {
  const _SystemCard({
    required this.offer,
    required this.selected,
    required this.onPressed,
  });

  final SystemOffer offer;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final grow = growInRow(context);
    return Pressable(
      key: ValueKey('test-system-${offer.name}'),
      selected: selected,
      onPressed: onPressed,
      radius: DesignTokens.cardRadius,
      color: tokens.card,
      child: Container(
        // One of 3 or two of them together take the same room.
        padding: EdgeInsets.all(selected ? 14 : 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
          border: Border.all(
              color: selected ? tokens.text : tokens.line,
              width: selected ? 3 : 1),
        ),
        child: Row(children: [
          TintTile.named(offer.family, size: 46 * grow),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(offer.family,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: typography.bodyStrong?.copyWith(fontSize: 17)),
                Text(offer.about,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        typography.caption?.copyWith(color: tokens.textQuiet)),
              ],
            ),
          ),
          if (selected) ...[
            const SizedBox(width: 8),
            Icon(FluentIcons.checkmark_circle_24_filled,
                size: 24 * grow, color: tokens.text),
          ],
        ]),
      ),
    );
  }
}

/// A question of a form: its name, the field, and below it what is wrong or
/// good to know.
class QuestionRow extends StatelessWidget {
  const QuestionRow({
    super.key,
    required this.label,
    required this.child,
    this.wrong,
    this.about = '',
    this.wrongKey,
  });

  final String label;
  final Widget child;

  /// Why this cannot be used; shown instead of [about].
  final String? wrong;
  final Key? wrongKey;
  final String about;

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.from(context);
    final typography = FluentTheme.of(context).typography;
    final name =
        ExcludeSemantics(child: Text(label, style: typography.bodyStrong));
    final field = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        child,
        if (wrong != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(wrong!,
                  key: wrongKey,
                  style: typography.caption?.copyWith(color: tokens.bad)),
            ),
          )
        else if (about.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(about,
                style: typography.caption?.copyWith(color: tokens.textQuiet)),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: LayoutBuilder(
        builder: (context, box) => hasRoom(context, box.maxWidth, from: 480)
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: box.maxWidth * 0.24,
                  child: Padding(
                      padding: const EdgeInsets.only(top: 12), child: name),
                ),
                const SizedBox(width: 14),
                Expanded(child: field),
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, const SizedBox(height: 8), field],
              ),
      ),
    );
  }
}

/// A path that is typed or picked.
class PathBox extends StatelessWidget {
  const PathBox({
    super.key,
    required this.boxKey,
    required this.controller,
    required this.label,
    required this.pickLabel,
    required this.onPick,
    this.placeholder,
    this.folder = false,
  });

  final Key boxKey;
  final TextEditingController controller;
  final String label;
  final String pickLabel;
  final Future<String?> Function() onPick;
  final String? placeholder;
  final bool folder;

  @override
  Widget build(BuildContext context) => DesignTextBox(
        key: boxKey,
        controller: controller,
        label: label,
        placeholder: placeholder,
        suffix: SymbolButton(
          icon: folder
              ? FluentIcons.folder_open_20_regular
              : FluentIcons.document_add_20_regular,
          label: pickLabel,
          plain: true,
          size: 36,
          onPressed: () async {
            final path = await onPick();
            if (path != null) controller.text = path;
          },
        ),
      );
}

/// Which saved cloud-init configuration runs on the first start. Not there
/// while cloud-init is switched off in More tools.
class FirstCommandsRow extends StatelessWidget {
  const FirstCommandsRow({
    super.key,
    required this.value,
    required this.about,
    required this.onChanged,
  });

  final String value;
  final String about;
  final ValueChanged<String> onChanged;

  static bool get isOffered =>
      ExperimentalFeatures.isVisible(ExperimentalFeature.cloudInit);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CloudInitStore.instance,
        builder: (context, _) {
          final items = CloudInitStore.instance.items;
          return QuestionRow(
            label: 'addfirstcommands-text'.i18n(),
            about: about,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KeyedSubtree(
                  key: const ValueKey('test-create-cloudinit'),
                  child: ChoiceList<String>(
                    findLabel: 'find-text'.i18n(),
                    selected:
                        items.any((item) => item.name == value) ? value : '',
                    onSelected: onChanged,
                    choices: [
                      Choice('', 'cloudinitnone-text'.i18n()),
                      for (final item in items)
                        Choice(
                          item.name,
                          item.description.isEmpty
                              ? item.name
                              : '${item.name} (${item.description})',
                          key: ValueKey('test-cloudinit-${item.name}'),
                        ),
                    ],
                  ),
                ),
                ChipButton(
                  key: const ValueKey('test-create-cloudinit-new'),
                  icon: FluentIcons.add_20_regular,
                  label: 'newcloudinit-text'.i18n(),
                  onPressed: () => router.pushNamed('cloudinit-editor'),
                ),
              ],
            ),
          );
        },
      );
}

/// The name of a new one, checked while it is typed.
class NameRow extends StatelessWidget {
  const NameRow({
    super.key,
    required this.controller,
    required this.wrong,
    required this.about,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final String? wrong;
  final String about;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => QuestionRow(
        label: 'name-text'.i18n(),
        wrong: wrong,
        wrongKey: const ValueKey('test-add-name-wrong'),
        about: about,
        child: DesignTextBox(
          key: const ValueKey('test-add-name'),
          label: 'name-text'.i18n(),
          controller: controller,
          onChanged: onChanged,
          onSubmitted: (_) => onSubmitted(),
        ),
      );
}

/// "Or from", and the chips behind it.
class OrFrom extends StatelessWidget {
  const OrFrom({super.key, required this.chips});

  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: Text('addorfrom-text'.i18n(),
                style: FluentTheme.of(context)
                    .typography
                    .body
                    ?.copyWith(color: DesignTokens.from(context).textQuiet)),
          ),
          ...chips,
        ],
      );
}
