# UI, i18n, navigation and widgets

Moved word for word from `AGENTS.md`, which links here.

## i18n
- JSON files in `lib/i18n/`, loaded at runtime
- New language = add a JSON file + run `dart run scripts/check_translations.dart` to validate keys
- Do not hardcode user-facing strings
- **README translations live in `readme/README_<lang>.md`** and must mirror `README.md`: same headings, images, links, feature bullets, `<details>` blocks, and byte-identical code blocks (commands are never translated). Editing `README.md` means editing all eight — `dart run scripts/check_readme_translations.dart` (and `test/check_readme_translations_test.dart`) fails the moment one drifts. Screenshots are checked in under `readme/images/`, so a new one is referenced as `./images/x.png` from a translation and `./readme/images/x.png` from the root README

## Two designs
- `DesignChoice` (`lib/design/design_choice.dart`) picks New (`lib/design/`) or Classic (`lib/screens/`). New is what people get; both settings pages have the switch. `--dart-define=NEW_DESIGN=false` hides New and the switch completely. Tests that click through Classic's pages set the preference `Design` to `classic`. What a feature needs in each design is in `CONTRIBUTING.md`.
- Never put logic into a page of one design. `InstanceActions` is what a row does, `InstancesController` and `InstanceFeed` are how the list is loaded, and `RootPage` owns window, tray, chat, messages and shortcuts for both frames.
- One router: `perDesign(classic:, next:)` picks the page for an address, so a link works in both. `navigateGuarded` as before.
- Page tests set `ProcessShell.testShell`; many pages build their own `WSLApi()`, and without it they would start a real `wsl`.

## Navigation
- **Pane destinations replace the page; only real sub-pages push.** `navigateGuarded()` in `lib/nav/router.dart` is a `go`, and every nav pane item, in-screen "upgrade" link and the Stop-WSL return to Home goes through it. A pushed page stays `mounted` underneath the next one, so a `pushNamed` here kept every Home page the user had ever left alive with its 5 s instance poll — after an hour of clicking around, dozens of `wsl.exe` spawns per tick and multi-second tab switches (ai-tasks#26). Push only for a step *into* something that pops back out (snippet editor, community browser, "add instance" from the list), and expect the covered page's timers to keep running while it is covered.

## fluent_ui Gotchas
- **Icons:** `FluentIcons.sparkle` does not exist — use `FluentIcons.flag` or `FluentIcons.star` instead
- **`_solid`/`_fill` icon variants are risky:** e.g. `crown_solid`, `lightbulb_solid` are declared in the Dart bindings but may not exist in the bundled `FluentIcons.ttf` subset, rendering as a blank/tofu glyph. Before using a `_solid`/`_fill` variant, grep the codebase for existing usage as proof it renders — as of this writing there is none anywhere in `lib/` (the only prior example, `heart_fill`, lived in the dead `lib/components/navbar.dart`, deleted 2026-08-28). Prefer the base variant (`crown`, `lightbulb`, …) unless you can visually confirm the solid one renders.
- **`PaneItem.title` must be a literal `Text` widget**, never a `Row`/composite. fluent_ui extracts the label via a `Text`-only property getter (`getProperty<String>()`); a non-`Text` title silently renders as an empty box — icon only, in *every* display mode, no error. Put badges/pills (e.g. a "NEW" tag) in `PaneItem.infoBadge`, not inside the title widget.
- **`PaneDisplayMode.auto` only shows labels (open mode) at window width ≥ 1008 logical px** — below that it's compact (icon-only + tooltip-on-hover). The app's default launch size must clear this or the nav pane looks perpetually broken. (`main.dart` sets `windowManager.setSize(...)` — keep it ≥ ~1180 wide.)
- **In compact mode, the nav item title is carried by `Tooltip.richMessage`, not a `Text` widget** — `find.textContaining()` won't find it there. For display-mode-independent integration tests, prefer asserting on the icon (`find.byIcon`) over the title text.
- **IconButton:** Does not support `tooltip` parameter — wrap in `Tooltip()` widget manually
- **ButtonSize:** `ButtonSize.small` is invalid — use default sizing only
- **ProgressRing:** No `width`/`height` params — wrap in `SizedBox.square(dimension: N)` instead
- **ToggleSwitch:** Exists in app bar but may be obscured by `WindowCaption` drag layer in tests — use `warnIfMissed: false` when tapping
- **NavigationPane:** May not be directly findable via `find.byType()` in integration tests due to widget tree structure — prefer `find.byType(NavigationView)` or text-based finders instead
- **The title bar is ours:** `ShellTitleBar` (`lib/nav/root_screen.dart`) extends fluent_ui's `TitleBar` only so `NavigationView` can ask it for its height. Do not switch to `TitleBar.onDoubleTap`: it listens across the whole bar and delays every click on the buttons in it by 300 ms.
- **`ScaffoldPage.padding` covers header, content and footer** (24 px sides by default). The pages here bring their own side margins, so they pass `EdgeInsets.only(top: kPageDefaultVerticalPadding)`.
- **FilledButton:** Imported from both `fluent_ui` and `material` — avoid importing `flutter/material.dart`; use `flutter/foundation.dart` if needed

## Widget Structure Notes
- App root: `WSLManager` → `FluentApp.router` with go_router shell route
- Shell: `RootPage` wraps content in `NavigationView` with `NavigationPane` sidebar + `ShellTitleBar`
- Home page uses `LayoutBuilder` → `Row` (main content + optional AI panel) → `Column` (recommendations + distro list)
- `DistroList` returns `Expanded` internally — **never** wrap it in another flex widget or Flutter throws "Competing ParentDataWidgets" error
- Navigation items use text-based i18n labels (`'homepage-text'.i18n()`, etc.) — tap via `find.textContaining()` for navigation
- Dialogs are shown via top-level functions (`createDialog()`, `showMountDialog()`) rather than route navigation
