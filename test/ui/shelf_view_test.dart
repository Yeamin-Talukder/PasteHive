import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/shelf/shelf.dart';
import 'package:pastehive/src/ui/shelf_view.dart';

void main() {
  late Shelf shelf;
  late ValueNotifier<bool> dropping;
  late List<String> log;
  late bool dragStarts;

  Future<void> pumpView(WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ShelfView(
          shelf: shelf,
          dropping: dropping,
          hasMaterial: false,
          onDragOut: (items) {
            log.add('drag ${items.map((item) => item.title).join(', ')}');
            return dragStarts;
          },
          onPick: (items) =>
              log.add('pick ${items.map((item) => item.title).join(', ')}'),
          onShare: (items) =>
              log.add('share ${items.map((item) => item.title).join(', ')}'),
          onDone: () => log.add('done'),
        ),
      ),
    );
    await tester.pump();
  }

  // Looking for files is real work, which a widget test's clock would hold up.
  Future<void> put(
    WidgetTester tester, {
    List<String> files = const [],
    String? text,
  }) => tester.runAsync(() => shelf.add(files: files, text: text));

  /// Something that is there on any computer that runs this.
  final here = Directory.current.path;

  setUp(() {
    shelf = Shelf();
    dropping = ValueNotifier(false);
    log = [];
    dragStarts = true;
  });

  testWidgets('says what to do while it is empty, and shows a drop', (
    tester,
  ) async {
    await pumpView(tester);
    expect(find.textContaining('Drag files or text here'), findsOneWidget);
    dropping.value = true;
    await tester.pump();
    expect(find.text('Let go to put it here.'), findsOneWidget);
  });

  testWidgets('dragging a row takes it out; a click pastes it', (tester) async {
    await put(tester, text: 'hello');
    await pumpView(tester);
    await tester.drag(
      find.text('hello'),
      const Offset(40, 10),
      kind: PointerDeviceKind.mouse,
    );
    expect(log, ['drag hello']);
    // Let go where it started, a drag is still not a click.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('hello')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(9, 0));
    await gesture.moveBy(const Offset(-9, 0));
    await gesture.up();
    expect(log, ['drag hello', 'drag hello']);
    await tester.tap(find.text('hello'), kind: PointerDeviceKind.mouse);
    expect(log.last, 'pick hello');
  });

  testWidgets('a click with a wobble is still a click', (tester) async {
    await put(tester, text: 'hello');
    await pumpView(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('hello')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(3, 2));
    await gesture.up();
    expect(log, ['pick hello']);
  });

  testWidgets('drags all, or only the files when there are texts too', (
    tester,
  ) async {
    await put(tester, text: 'one');
    await pumpView(tester);
    expect(find.textContaining('Drag '), findsNothing);
    await put(tester, text: 'two');
    await tester.pump();
    await tester.drag(find.text('Drag All 2'), const Offset(0, -40));
    expect(log, ['drag two, one']);

    await put(tester, files: [here, '$here/lib', '$here/not there']);
    await tester.pump();
    await tester.drag(find.text('Drag 2 Files'), const Offset(0, -40));
    expect(log.last, isNot(contains('one')));
    expect(log.last, isNot(contains('not there')));
    expect(log.last, contains('lib'));
  });

  testWidgets('several can be ticked, then dragged, shared, pasted or taken '
      'off together', (tester) async {
    for (final text in ['four', 'three', 'two', 'one']) {
      await put(tester, text: text);
    }
    await pumpView(tester);
    Finder tick(String title) => find.bySemanticsLabel('Select $title');
    await tester.tap(tick('one'));
    await tester.pump();
    // From then on a click ticks instead of pasting.
    await tester.tap(find.text('three'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(find.text('2 of 4 selected'), findsOneWidget);
    expect(log, isEmpty);

    await tester.tap(find.text('Share with a Phone'));
    await tester.drag(
      find.text('three'),
      const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
    );
    // One that is not ticked goes alone.
    await tester.drag(
      find.text('two'),
      const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, [
      'share one, three',
      'drag one, three',
      'drag two',
      'pick one, three',
    ]);

    await tester.tap(find.text('Take Off'));
    await tester.pump();
    expect(shelf.items.map((item) => item.title), ['two', 'four']);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(shelf.items, hasLength(4));
  });

  testWidgets('ticks with the keyboard too', (tester) async {
    for (final text in ['four', 'three', 'two', 'one']) {
      await put(tester, text: text);
    }
    await pumpView(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(find.text('two'), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('four'), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.text('3 of 4 selected'), findsOneWidget);
    // Escape lets go of the selection first, and only then leaves.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.textContaining('selected'), findsNothing);
    expect(log, isEmpty);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('4 of 4 selected'), findsOneWidget);
    await tester.tap(find.text('Select None'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('1 of 4 selected'), findsOneWidget);
  });

  testWidgets('a file that is gone cannot be dragged or pasted', (
    tester,
  ) async {
    await put(tester, files: ['$here/not there']);
    await pumpView(tester);
    expect(find.text('No longer there'), findsOneWidget);
    await tester.drag(find.text('not there'), const Offset(40, 0));
    await tester.tap(find.text('not there'));
    expect(log, isEmpty);
  });

  testWidgets('works from the keyboard, with undo', (tester) async {
    await put(tester, text: 'one');
    await put(tester, text: 'two');
    await pumpView(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log, ['pick one']);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(find.text('one'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(find.text('one'), findsOneWidget);
    await tester.tap(find.text('Clear Shelf'));
    await tester.pump();
    expect(shelf.items, isEmpty);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(shelf.items, hasLength(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(log.last, 'done');
  });

  testWidgets('the arrows keep the selected row in view', (tester) async {
    for (var i = 0; i < 20; i++) {
      await put(tester, text: 'text $i');
    }
    await pumpView(tester);
    for (var i = 0; i < 19; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.pump();
    expect(find.text('text 0').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
