import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/history/clipboard_entry.dart';
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/ui/clipboard_panel.dart';
import 'package:pastehive/src/ui/qr_view.dart';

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
          onCopyText: (text) => log.add('text $text'),
          onSaveSnippet: (text) => log.add('snippet $text'),
          onOpenSnippets: () => log.add('snippets'),
          onOpenShelf: () => log.add('shelf'),
          shelfCount: 2,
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

  Future<void> openPreview(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    // One frame to start sliding in, one to have arrived.
    await tester.pump();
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
    await openPreview(tester);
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

  testWidgets('a text can be changed before it is copied', (tester) async {
    await pump(tester);
    await openPreview(tester);
    await tester.tap(find.text('Change Text'));
    await tester.pump();
    // Only what makes a difference is offered.
    expect(find.text('lowercase'), findsNothing);
    expect(find.text('Tidy JSON'), findsNothing);
    await tester.tap(find.text('UPPERCASE'));
    await tester.pump();
    expect(find.text('ALPHA'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['text ALPHA'], reason: 'Enter');
    await tester.tap(find.text('Copy'));
    expect(log, ['text ALPHA', 'text ALPHA'], reason: 'the button');
    expect(history.entries.first.text, 'alpha');

    await tester.tap(find.text('Undo Changes'));
    await tester.pump();
    await tester.tap(find.text('Copy'));
    expect(log.last, 'copy alpha');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a change does not stick to the next entry', (tester) async {
    await pump(tester);
    await openPreview(tester);
    await tester.tap(find.text('Change Text'));
    await tester.pump();
    await tester.tap(find.text('UPPERCASE'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['copy bravo']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('shows a text as a QR code', (tester) async {
    await pump(tester);
    await openPreview(tester);
    await tester.tap(find.text('QR Code'));
    await tester.pump();
    expect(find.byType(QrView), findsOneWidget);
    expect(find.bySemanticsLabel('QR code of the text'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves an entry as a snippet, and opens the snippets', (
    tester,
  ) async {
    await pump(tester);
    await chord(tester, control, LogicalKeyboardKey.keyS);
    await chord(tester, control, LogicalKeyboardKey.keyO);
    await tester.tap(find.bySemanticsLabel('Snippets'));
    expect(log, ['snippet alpha', 'snippets', 'snippets']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the keys still work after a click, as on a computer', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(
      find.bySemanticsLabel('Preview').first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['copy bravo']);
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('copies the words found in a picture', (tester) async {
    history
      ..recordImage(path: '/missing.png', width: 4, height: 4)
      ..setImageText('/missing.png', 'Invoice 48213');
    await pump(tester);
    await openPreview(tester);
    expect(find.text('QR Code'), findsNothing);
    await tester.tap(find.text('Copy Text in Picture'));
    expect(log, ['text Invoice 48213']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the shelf opens from its button and from the keyboard', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Shelf (2)'));
    await chord(tester, LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.keyD);
    expect(log, ['shelf', 'shelf']);
  });
}
