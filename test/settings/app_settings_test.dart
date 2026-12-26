import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:pastehive/src/settings/accelerator.dart';
import 'package:pastehive/src/settings/app_settings.dart';

KeyDownEvent _press(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) =>
    KeyDownEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

void main() {
  group('settings', () {
    const changed = AppSettings(
      edge: PanelEdge.left,
      openShortcut: 'Cmd+Shift+C',
      maxEntries: 500,
      maxImages: 10,
      keepDays: 30,
      pastePlain: true,
      readPictures: false,
    );

    test('survive being saved and loaded', () async {
      final folder = Directory.systemTemp.createTempSync('settings_test');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File(path.join(folder.path, 'new', 'settings.json'));

      final first = SettingsController(file: file);
      await first.load();
      expect(first.value, const AppSettings());
      await first.update(changed);

      final second = SettingsController(file: file);
      await second.load();
      expect(second.value, changed);
    });

    test('fall back one by one when the file makes no sense', () {
      final settings = AppSettings.fromJson(const {
        'edge': 'diagonal',
        'maxEntries': 0,
        'maxImages': 'many',
        'keepDays': -4,
        'openShortcut': '',
      });
      expect(settings, const AppSettings(openShortcut: ''));
      expect(settings.maxAge, isNull);
    });

    test('a damaged file leaves the defaults', () async {
      final folder = Directory.systemTemp.createTempSync('settings_test');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File(path.join(folder.path, 'settings.json'))
        ..writeAsStringSync('{oops');
      final settings = SettingsController(file: file);
      await settings.load();
      expect(settings.value, const AppSettings());
    });
  });

  group('shortcuts', () {
    test('are written with the modifiers first', () {
      expect(
        acceleratorFor(
          _press(PhysicalKeyboardKey.keyC, LogicalKeyboardKey.keyC),
          {LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.shiftRight},
        ),
        'Shift+Cmd+C',
      );
    });

    test('need more than Shift, except for F-keys', () {
      final c = _press(PhysicalKeyboardKey.keyC, LogicalKeyboardKey.keyC);
      expect(acceleratorFor(c, {}), isNull);
      expect(acceleratorFor(c, {LogicalKeyboardKey.shiftLeft}), isNull);
      expect(
        acceleratorFor(
          _press(PhysicalKeyboardKey.f8, LogicalKeyboardKey.f8),
          {},
        ),
        'F8',
      );
    });

    test('are not made of modifiers alone', () {
      expect(
        acceleratorFor(
          _press(PhysicalKeyboardKey.altLeft, LogicalKeyboardKey.altLeft),
          {LogicalKeyboardKey.altLeft},
        ),
        isNull,
      );
    });

    test('go by place on a Mac, where Option changes what is typed', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      expect(
        acceleratorFor(
          _press(PhysicalKeyboardKey.keyV, const LogicalKeyboardKey(0x221a)),
          {LogicalKeyboardKey.altLeft, LogicalKeyboardKey.controlLeft},
        ),
        'Ctrl+Alt+V',
      );
      expect(describeAccelerator('Ctrl+Alt+V'), '⌃⌥V');
    });

    test('go by what is typed on Windows', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      expect(
        acceleratorFor(
          _press(PhysicalKeyboardKey.keyQ, LogicalKeyboardKey.keyA),
          {LogicalKeyboardKey.controlLeft},
        ),
        'Ctrl+A',
      );
      expect(describeAccelerator('Cmd+V'), 'Win+V');
    });

    test('know the digits by their place', () {
      int? digit(PhysicalKeyboardKey key) =>
          digitOf(_press(key, LogicalKeyboardKey.ampersand));
      expect(digit(PhysicalKeyboardKey.digit1), 1);
      expect(digit(PhysicalKeyboardKey.digit9), 9);
      expect(digit(PhysicalKeyboardKey.digit0), isNull);
      expect(digit(PhysicalKeyboardKey.keyA), isNull);
    });
  });
}
