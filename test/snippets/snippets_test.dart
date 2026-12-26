import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:pastehive/src/snippets/blanks.dart';
import 'package:pastehive/src/snippets/snippets.dart';
import 'package:pastehive/src/storage/key_keeper.dart';
import 'package:pastehive/src/storage/text_file.dart';
import 'package:pastehive/src/storage/vault.dart';
import 'package:pastehive/src/ui/snippets_view.dart';

void main() {
  List<String> titles(SnippetLibrary library) => [
    for (final snippet in library.snippets) snippet.title,
  ];

  group('library', () {
    late Directory folder;
    late File plain;
    late File sealed;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('snippets_test');
      plain = File(path.join(folder.path, 'snippets.json'));
      sealed = File(path.join(folder.path, 'snippets.enc'));
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('sorts by folder, then name, and finds by any of them', () {
      final library = SnippetLibrary()
        ..add(text: 'z', name: 'Zed')
        ..add(text: 'git push', name: 'push', folder: 'Work')
        ..add(text: 'Main St 1', name: 'Address', folder: 'Home')
        ..add(text: 'only text');
      expect(titles(library), ['only text', 'Zed', 'Address', 'push']);
      expect(library.folders, ['Home', 'Work']);
      expect(library.search('WORK git').single.name, 'push');
      expect(library.search('nothing'), isEmpty);
    });

    test('is saved, changed and deleted', () async {
      final file = PlainTextFile(plain);
      final library = SnippetLibrary(file: file);
      final first = library.add(text: 'one', name: 'First');
      library
        ..add(text: 'two', name: 'Second')
        ..put(Snippet(id: first.id, name: 'Renamed', text: 'one'));
      await library.flush();

      final again = SnippetLibrary(file: file);
      await again.load();
      expect(titles(again), ['Renamed', 'Second']);
      again.remove(first.id);
      await again.flush();
      final last = SnippetLibrary(file: file);
      await last.load();
      expect(titles(last), ['Second']);
    });

    test('moves from the plain file to the encrypted one', () async {
      final before = SnippetLibrary(file: PlainTextFile(plain))
        ..add(text: 'my secret', name: 'S');
      await before.flush();

      final vault = await openVault(MemoryKeyKeeper(), [sealed]);
      final file = await openTextFile(vault, plain: plain, sealed: sealed);
      final library = SnippetLibrary(file: file);
      await library.load();
      expect(titles(library), ['S']);
      expect(plain.existsSync(), isFalse);
      expect(
        String.fromCharCodes(sealed.readAsBytesSync()),
        isNot(contains('secret')),
      );
    });

    test('a damaged file is set aside, not written over', () async {
      plain.writeAsStringSync('{oops');
      final library = SnippetLibrary(file: PlainTextFile(plain));
      await library.load();
      library.add(text: 'new');
      await library.flush();
      expect(
        folder.listSync().where((f) => f.path.contains('unreadable')),
        hasLength(1),
      );
    });

    test('is not touched while the key is out of reach', () async {
      sealed.writeAsBytesSync(Uint8List(64));
      final vault = await openVault(MemoryKeyKeeper()..refuse = true, [sealed]);
      expect(vault.isLocked, isTrue);
      expect(await openTextFile(vault, plain: plain, sealed: sealed), isNull);
      expect(sealed.readAsBytesSync(), Uint8List(64));
    });
  });

  group('blanks', () {
    final now = DateTime(2026, 12, 6, 0, 5);

    test('are asked for once each, in order, whatever their case', () {
      final template = SnippetTemplate(
        '{{Name}} {{date}} {{ name }} {{Order  no}} {{}} {{a\nb}} {single}',
      );
      final automatic = SnippetTemplate.automatic(now: now);
      expect(template.questions(automatic), ['Name', 'Order  no']);
      expect(
        template.fill(automatic, {'Name': 'Ann', 'Order  no': '7'}),
        'Ann 6 December 2026 Ann 7 {{}} {{a\nb}} {single}',
      );
    });

    test('date and time fill themselves in', () {
      final template = SnippetTemplate('{{Short Date}} {{TIME}}');
      String at(DateTime when, {bool use24Hours = false}) => template.fill(
        SnippetTemplate.automatic(now: when, use24Hours: use24Hours),
        const {},
      );
      expect(at(now), '2026-12-06 12:05 AM');
      expect(at(DateTime(2026, 1, 31, 12)), '2026-01-31 12:00 PM');
      expect(
        at(DateTime(2026, 1, 31, 15, 7), use24Hours: true),
        '2026-01-31 15:07',
      );
    });

    test('the copied text is asked for when there is none', () {
      final template = SnippetTemplate('see {{clipboard}}');
      expect(template.questions(SnippetTemplate.automatic(now: now)), [
        'clipboard',
      ]);
      // What is filled in is taken as it is, braces and all.
      final automatic = SnippetTemplate.automatic(
        now: now,
        copied: r'{{date}} $1',
      );
      expect(template.questions(automatic), isEmpty);
      expect(template.fill(automatic, const {}), r'see {{date}} $1');
    });

    test('a plain text has none', () {
      expect(SnippetTemplate('a {b} c').hasBlanks, isFalse);
    });
  });

  group('view', () {
    late SnippetLibrary library;
    late List<String> picked;
    late int done;

    setUp(() {
      library = SnippetLibrary()
        ..add(text: 'git push', name: 'Push', folder: 'Work')
        ..add(text: 'Main St 1', name: 'Address');
      picked = [];
      done = 0;
    });

    Future<void> pump(
      WidgetTester tester, {
      String? newText,
      double textScale = 1,
    }) async {
      tester.view.physicalSize = const Size(440, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: SnippetsView(
              library: library,
              hasMaterial: false,
              onPick: picked.add,
              onDone: () => done++,
              newText: newText,
              lastCopied: () => 'copied last',
              clock: () => DateTime(2026, 12, 6, 14, 5),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('pastes with the keyboard and with a click', (tester) async {
      await pump(tester);
      expect(find.text('Work'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.tap(find.text('Address'));
      expect(picked, ['git push', 'Main St 1']);
    });

    testWidgets('saves a new one from a copied text', (tester) async {
      await pump(tester, newText: 'copied');
      expect(find.text('New Snippet'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'Greeting');
      await tester.tap(find.text('Work'));
      await chord(tester, LogicalKeyboardKey.enter);
      final saved = library.search('greeting').single;
      expect(saved.text, 'copied');
      expect(saved.folder, 'Work');
      expect(find.text('Greeting'), findsOneWidget);
    });

    testWidgets('changes one', (tester) async {
      await pump(tester);
      await chord(tester, LogicalKeyboardKey.keyE);
      await tester.enterText(find.byType(TextField).at(2), 'Side St 2');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(library.snippets, hasLength(2));
      expect(library.search('address').single.text, 'Side St 2');
    });

    testWidgets('an empty one cannot be saved', (tester) async {
      await pump(tester);
      await chord(tester, LogicalKeyboardKey.keyN);
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(library.snippets, hasLength(2));
      // Escape leaves the form first, and then the view.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(done, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(done, 1);
    });

    testWidgets('asks for what is left open, then pastes', (tester) async {
      library.add(
        text: 'Hi {{Name}}, order {{Number}} of {{date}}: {{clipboard}}',
        name: 'AAA',
      );
      await pump(tester);
      await tester.tap(find.text('AAA'));
      await tester.pump();
      expect(picked, isEmpty);
      expect(
        find.text(
          'Hi {{Name}}, order {{Number}} of 6 December 2026: copied last',
        ),
        findsOneWidget,
      );
      // The keyboard is in the first blank without a click.
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText).at(0))
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.enterText(find.byType(TextField).at(0), 'Ann');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(picked, isEmpty);
      final second = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText).at(1))
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(second.controller!.text, isEmpty);
      await tester.enterText(find.byType(TextField).at(1), '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      expect(picked, ['Hi Ann, order 7 of 6 December 2026: copied last']);
    });

    testWidgets('pastes at once when everything fills itself in', (
      tester,
    ) async {
      library.add(text: '{{short date}} {{time}}', name: 'AAA');
      await pump(tester);
      await tester.tap(find.text('AAA'));
      expect(picked, ['2026-12-06 2:05 PM']);
    });

    testWidgets('can paste braces as written, or not at all', (tester) async {
      library.add(text: 'a {{b}}', name: 'AAA');
      await pump(tester);
      await tester.tap(find.text('AAA'));
      await tester.pump();
      await tester.tap(find.text('Paste As Written'));
      expect(picked, ['a {{b}}']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.text('Search Snippets'), findsOneWidget);
      expect(done, 0);
      expect(picked, hasLength(1));
    });

    testWidgets('the editor puts blanks in at the cursor', (tester) async {
      await pump(tester, newText: 'Hi !');
      final field = find.byType(TextField).at(2);
      final text = tester.widget<TextField>(field).controller!;
      text.selection = const TextSelection.collapsed(offset: 3);
      await tester.ensureVisible(find.text('Ask Me…'));
      await tester.tap(find.text('Ask Me…'));
      await tester.pump();
      expect(text.text, 'Hi {{Name}}!');
      expect(text.selection.textInside(text.text), 'Name');
      text.selection = TextSelection.collapsed(offset: text.text.length);
      await tester.ensureVisible(find.text('Date'));
      await tester.tap(find.text('Date'));
      await tester.pump();
      expect(text.text, 'Hi {{Name}}!{{date}}');
    });

    testWidgets('deletes one, and brings it back', (tester) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Delete'));
      await tester.pump();
      expect(library.snippets, hasLength(1));
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(library.snippets, hasLength(2));
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('fits with large text', (tester) async {
      await pump(tester, textScale: 2);
      expect(tester.takeException(), isNull);
      await chord(tester, LogicalKeyboardKey.keyN);
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      library.add(text: 'Hi {{Name}}', name: 'AAA');
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('AAA'));
      await tester.pump();
      expect(find.text('Fill In'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
