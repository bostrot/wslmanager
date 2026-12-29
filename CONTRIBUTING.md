## Contribute

You are very welcome to contribute to this project in order to make it better.

### Missing distributions

If you find any missing distribution that you think should be added please open a [Distro request](https://github.com/bostrot/wslmanager/issues/new?assignees=&labels=distro+request&template=distro-request.md&title=Add+a+new+distribution).

### Docs

Currently generated API docs are available. You can find the documentation [here](https://wslmanager.bostrot.com/doc/api/index.html).

### Code contributions

If you have made a code contribution feel free to open a PR and/or an issue.

### Two designs, one app

The app has two designs, New and Classic. They share the logic, the settings, the keys and most dialogs; a design only decides how a page is laid out. While the new one is being built, only Classic is in the releases. To see the new one, run the app with `--dart-define=NEW_DESIGN=true`.

A new feature needs:

1. Its logic in `lib/api/` or `lib/components/`, with nothing about layout in it. What a distribution can do goes into `InstanceActions`.
2. A way to reach it in Classic (`lib/screens/`, or a button in `lib/components/list_item.dart`).
3. A way to reach it in New (`lib/design/`), built from the parts in `lib/design/components/` and the colours in `lib/design/tokens.dart`.
4. New words in every file in `lib/i18n/`.
5. A line in `test/design/functions_test.dart`, which opens each function in both designs.

`test/design/` also opens every page in both designs, light and dark, and compares pictures. After a change that is meant, draw the pictures again on a Mac with `flutter test --update-goldens test/design/pictures_test.dart` and look at each one that changed.

### Language contributions

Localizations are saved in `/lib/i18n/` as json files. New languages can be added either directly in the appropriate json file (e.g. `en.json`) or via the localizations [windows/mac application](https://github.com/Flutterando/localization/releases) which provides a GUI.

As of some restrictions with fluent_ui package currently it is easier not to use the country code in the file name so instead of `en_US.json` just `en.json`.

Feel free to publish a PR :)
