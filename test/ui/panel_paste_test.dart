import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/history/clipboard_entry.dart';
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/ui/clipboard_panel.dart';

import '../fakes.dart';

void main() {
  late ClipboardHistory history;
  late List<String> log;
  late bool oneByOneWorks;

  String texts(List<ClipboardEntry> entries) =>
      [for (final entry in entries) entry.text].join(',');

  setUp(() {
    history = historyWith(['delta', 'charlie', 'bravo', 'alpha']);
    log = [];
    oneByOneWorks = true;
  });

  Future<void> pump(WidgetTester tester, {int waiting = 0}) async {
    tester.view.physicalSize = const Size(440, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ClipboardPanel(
          history: history,
          reveal: const AlwaysStoppedAnimation(1),
          visit: 1,
          hasMaterial: false,
          onCopy: (entry) => log.add('copy ${entry.text}'),
          onCopyPlain: (entry) => log.add('plain ${entry.text}'),
          onCopyTogether: (entries) => log.add('together ${texts(entries)}'),
          onCopyOneByOne: (entries) {
            log.add('one by one ${texts(entries)}');
            return oneByOneWorks;
          },
          waiting: waiting,
          onStopWaiting: () => log.add('stop'),
          onDismiss: () => log.add('dismiss'),
          clock: () => DateTime.utc(2026, 11, 26, 9, 13),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> chord(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump(const Duration(seconds: 1));
  }

  const control = LogicalKeyboardKey.controlLeft;
  const command = LogicalKeyboardKey.metaLeft;

  testWidgets('a digit with Cmd or Ctrl copies that row', (tester) async {
    await pump(tester);
    await chord(tester, command, LogicalKeyboardKey.digit2);
    await chord(tester, control, LogicalKeyboardKey.digit4);
    // There is no ninth.
    await chord(tester, control, LogicalKeyboardKey.digit9);
    expect(log, ['copy bravo', 'copy delta']);
  });

  testWidgets('the digits show while the key is held', (tester) async {
    await pump(tester);
    expect(find.text('3'), findsNothing);
    await tester.sendKeyDownEvent(control);
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    await tester.sendKeyUpEvent(control);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('3'), findsNothing);
  });

  testWidgets('Shift copies without formatting', (tester) async {
    await pump(tester);
    await chord(tester, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.enter);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('charlie'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['plain alpha', 'plain charlie']);
  });

  testWidgets('the preview offers it for formatted text only', (tester) async {
    history.record(
      'formatted',
      formatting: const TextFormatting(html: '<i>formatted</i>'),
    );
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Copy Without Formatting'));
    expect(log, ['plain formatted']);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Copy Without Formatting'), findsNothing);
  });

  testWidgets('entries are marked with the keyboard and pasted in order', (
    tester,
  ) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await chord(tester, control, LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await chord(tester, control, LogicalKeyboardKey.enter);
    expect(find.textContaining('2 marked'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['together bravo,alpha']);
  });

  testWidgets('entries are marked with a click and pasted one by one', (
    tester,
  ) async {
    await pump(tester);
    await tester.sendKeyDownEvent(command);
    await tester.tap(find.text('delta'));
    await tester.pump();
    await tester.tap(find.text('alpha'));
    await tester.sendKeyUpEvent(command);
    await tester.pump(const Duration(seconds: 1));
    oneByOneWorks = false;
    await tester.tap(find.text('One by One'));
    await tester.pump();
    expect(log, ['one by one delta,alpha']);
    expect(find.textContaining('something else uses'), findsOneWidget);
  });

  testWidgets('Escape takes the marks away before closing', (tester) async {
    await pump(tester);
    await chord(tester, control, LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.textContaining('marked'), findsNothing);
    expect(log, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(log, ['dismiss']);
  });

  testWidgets('a picture among the marked rules out joining', (tester) async {
    history.recordImage(path: '/missing.png', width: 4, height: 4);
    await pump(tester);
    await chord(tester, control, LogicalKeyboardKey.enter);
    await chord(tester, control, LogicalKeyboardKey.enter);
    await tester.tap(find.text('Paste Together'));
    expect(log, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['one by one ,alpha']);
  });

  testWidgets('says what is still waiting, and stops it', (tester) async {
    await pump(tester, waiting: 2);
    expect(find.textContaining('2 still to paste'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    expect(log, ['stop']);
    expect(find.byIcon(CupertinoIcons.search), findsOneWidget);
  });
}
