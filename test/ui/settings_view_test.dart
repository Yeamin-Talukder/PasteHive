import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/settings/app_settings.dart';
import 'package:pastehive/src/ui/settings_view.dart';

import '../fakes.dart';

void main() {
  late SettingsController settings;
  late ClipboardHistory history;
  late List<bool> recording;
  late int done;

  setUp(() {
    settings = SettingsController();
    history = historyWith([for (var i = 0; i < 60; i++) 'entry $i']);
    recording = [];
    done = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    bool taken = false,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(440, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: SettingsView(
            settings: settings,
            history: history,
            hasMaterial: false,
            onDone: () => done++,
            shortcutTaken: taken,
            onRecordingShortcut: recording.add,
            encrypted: true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.pump();
    await tester.tap(find.text(text).first);
    await tester.pump();
  }

  testWidgets('chooses the edge that opens the panel', (tester) async {
    await pump(tester);
    await tapText(tester, 'Right');
    expect(settings.value.edge, PanelEdge.right);
  });

  testWidgets('takes the next keys pressed as the new shortcut', (
    tester,
  ) async {
    await pump(tester);
    await tapText(tester, 'Ctrl+Alt+V');
    expect(recording, [true]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(settings.value.openShortcut, 'Ctrl+Shift+B');
    expect(recording, [true, false]);
  });

  testWidgets('Escape gives up on a new shortcut, and then closes', (
    tester,
  ) async {
    await pump(tester);
    await tapText(tester, 'Ctrl+Alt+V');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(done, 0);
    expect(settings.value.openShortcut, 'Ctrl+Alt+V');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(done, 1);
  });

  testWidgets('says so when the keys are taken', (tester) async {
    await pump(tester, taken: true);
    expect(find.textContaining('something else uses'), findsOneWidget);
  });

  testWidgets('applies a larger limit at once', (tester) async {
    await pump(tester);
    await tapText(tester, '500');
    expect(settings.value.maxEntries, 500);
  });

  testWidgets('asks before a smaller limit deletes anything', (tester) async {
    await pump(tester);
    await tapText(tester, '50');
    expect(settings.value.maxEntries, 200);
    expect(find.textContaining('deletes 10 entries'), findsOneWidget);

    await tapText(tester, 'Cancel');
    expect(settings.value.maxEntries, 200);
    expect(find.textContaining('deletes'), findsNothing);

    await tapText(tester, '50');
    await tapText(tester, 'Delete and Apply');
    expect(settings.value.maxEntries, 50);
  });

  testWidgets('fits with large text', (tester) async {
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
