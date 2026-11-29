import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wsl2distromanager/theme.dart';

void main() {
  group('cjkScriptOf', () {
    test('tells simplified from traditional Chinese', () {
      expect(
          cjkScriptOf(const Locale('zh', 'CN')), CjkScript.simplifiedChinese);
      expect(cjkScriptOf(const Locale('zh')), CjkScript.simplifiedChinese);
      expect(
          cjkScriptOf(const Locale('zh', 'TW')), CjkScript.traditionalChinese);
      expect(
          cjkScriptOf(const Locale('zh', 'HK')), CjkScript.traditionalChinese);
      expect(
          cjkScriptOf(const Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hant', countryCode: 'CN')),
          CjkScript.traditionalChinese);
      expect(
          cjkScriptOf(const Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hans', countryCode: 'HK')),
          CjkScript.simplifiedChinese);
    });

    test('maps Japanese and Korean and nothing else', () {
      expect(cjkScriptOf(const Locale('ja')), CjkScript.japanese);
      expect(cjkScriptOf(const Locale('ko')), CjkScript.korean);
      expect(cjkScriptOf(const Locale('en')), isNull);
      expect(cjkScriptOf(const Locale('de')), isNull);
      expect(cjkScriptOf(null), isNull);
    });
  });

  group('cjkFontFallback', () {
    List<String> windows(Locale? locale, [Locale? system]) => cjkFontFallback(
        locale: locale, systemLocale: system, platform: TargetPlatform.windows);

    test('puts the app language first on Windows', () {
      expect(windows(const Locale('zh', 'CN')).first, 'Microsoft YaHei UI');
      expect(windows(const Locale('zh', 'TW')).first, 'Microsoft JhengHei UI');
      expect(windows(const Locale('ja')).first, 'Yu Gothic UI');
      expect(windows(const Locale('ko')).first, 'Malgun Gothic');
    });

    test('an English UI on Chinese Windows still prefers Chinese shapes', () {
      // #322: the tofu stayed after switching the UI to English, because the
      // instance names and wsl.exe messages are still Chinese there.
      final fonts = windows(
          const Locale('en'),
          const Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN'));
      expect(fonts.first, 'Microsoft YaHei UI');
    });

    test('the app language outranks the system language', () {
      expect(windows(const Locale('ja'), const Locale('zh', 'CN')).first,
          'Yu Gothic UI');
    });

    test('every script stays covered, each font once', () {
      for (final locale in [
        null,
        const Locale('en'),
        const Locale('zh', 'CN'),
        const Locale('ko'),
      ]) {
        final fonts = windows(locale, const Locale('zh', 'TW'));
        expect(fonts.toSet().length, fonts.length);
        expect(
            fonts,
            containsAll([
              'Microsoft YaHei UI',
              'Microsoft JhengHei UI',
              'Yu Gothic UI',
              'Malgun Gothic',
            ]));
      }
      expect(windows(const Locale('en'), const Locale('en')).first,
          'Microsoft YaHei UI');
    });

    test('names the system fonts on macOS and Linux too', () {
      expect(
          cjkFontFallback(
                  locale: const Locale('zh', 'CN'),
                  platform: TargetPlatform.macOS)
              .first,
          'PingFang SC');
      expect(
          cjkFontFallback(
                  locale: const Locale('ko'), platform: TargetPlatform.linux)
              .first,
          'Noto Sans CJK KR');
      expect(
          cjkFontFallback(
              locale: const Locale('zh', 'CN'),
              platform: TargetPlatform.android),
          isEmpty);
    });
  });

  group('withFontFallback', () {
    test('reaches every typography style', () {
      final typography =
          Typography.fromBrightness(brightness: Brightness.light);
      final applied =
          withFontFallback(typography, const ['Microsoft YaHei UI']);
      for (final style in [
        applied.display,
        applied.titleLarge,
        applied.title,
        applied.subtitle,
        applied.bodyLarge,
        applied.bodyStrong,
        applied.body,
        applied.caption,
      ]) {
        expect(style?.fontFamilyFallback, ['Microsoft YaHei UI']);
      }
      expect(applied.body?.fontSize, typography.body?.fontSize);
    });

    test('leaves the typography alone without fonts', () {
      final typography = Typography.fromBrightness(brightness: Brightness.dark);
      expect(identical(withFontFallback(typography, const []), typography),
          isTrue);
    });
  });

  group('CjkFontFallback', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<TextStyle> styleOf(WidgetTester tester, Locale locale) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.pumpWidget(FluentApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
        builder: (context, child) => CjkFontFallback(child: child!),
        home: const Text('概览', key: ValueKey('test-cjk-text')),
      ));
      final context =
          tester.element(find.byKey(const ValueKey('test-cjk-text')));
      return DefaultTextStyle.of(context).style;
    }

    testWidgets('gives zh_CN text the Simplified Chinese font first',
        (tester) async {
      final style = await styleOf(tester, const Locale('zh', 'CN'));
      expect(style.fontFamilyFallback?.first, 'Microsoft YaHei UI');
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('keeps CJK fonts on an English UI', (tester) async {
      final style = await styleOf(tester, const Locale('en'));
      expect(style.fontFamilyFallback, contains('Microsoft YaHei UI'));
      debugDefaultTargetPlatformOverride = null;
    });

    test('is what the app wraps its routes in', () {
      // Dialogs and the status bar are pushed below the app's builder, so
      // that is the one place that covers every screen.
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('return CjkFontFallback('));
    });
  });

  group('CJK translations', () {
    test('nothing the CJK locales show is left as an English sentence', () {
      final en = json.decode(File('lib/i18n/en.json').readAsStringSync())
          as Map<String, dynamic>;
      final sentence = RegExp(r'\b[a-z]+ [a-z]+ [a-z]+ [a-z]+\b');
      final leftovers = <String>[];
      for (final locale in ['zh_CN', 'zh_TW', 'ja', 'ko']) {
        final strings =
            json.decode(File('lib/i18n/$locale.json').readAsStringSync())
                as Map<String, dynamic>;
        strings.forEach((key, value) {
          if (en[key] is String &&
              value is String &&
              sentence.hasMatch(value)) {
            leftovers.add('$locale $key');
          }
        });
      }
      expect(leftovers, isEmpty);
    });
  });
}
