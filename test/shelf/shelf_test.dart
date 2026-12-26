import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:pastehive/src/history/file_vault.dart';
import 'package:pastehive/src/shelf/shelf.dart';
import 'package:pastehive/src/storage/text_file.dart';

void main() {
  late Directory folder;
  late Directory temporary;
  late Directory kept;
  late PlainTextFile saved;
  late List<Shelf> built;

  setUp(() {
    built = [];
    folder = Directory.systemTemp.createTempSync('shelf_test');
    temporary = Directory(path.join(folder.path, 'tmp'))..createSync();
    kept = Directory(path.join(folder.path, 'shelf'));
    saved = PlainTextFile(File(path.join(folder.path, 'shelf.json')));
  });
  tearDown(() async {
    // A save still under way would find its folder gone.
    for (final shelf in built) {
      await shelf.flush();
    }
    folder.deleteSync(recursive: true);
  });

  Shelf build({bool isLocked = false}) {
    final shelf = Shelf(
      file: saved,
      copies: FileVault(kept),
      temporary: temporary,
      isLocked: isLocked,
    );
    built.add(shelf);
    return shelf;
  }

  File make(Directory where, String name, [String content = 'content']) =>
      File(path.join(where.path, name))..writeAsStringSync(content);

  List<String> titles(Shelf shelf) => [
    for (final item in shelf.items) item.title,
  ];

  test('puts files and texts down, newest first, and remembers them', () async {
    final shelf = build();
    final report = make(folder, 'report.pdf');
    await shelf.add(files: [report.path]);
    await shelf.add(text: ' a note \n here ');
    await shelf.add(text: '  ');
    expect(titles(shelf), ['a note here', 'report.pdf']);
    await shelf.flush();

    final again = build();
    await again.load();
    expect(titles(again), ['a note here', 'report.pdf']);
    expect(again.items.last.file, report.path);
    expect(again.items.first.text, ' a note \n here ');
  });

  test('files come before the text that travels with them', () async {
    final shelf = build();
    await shelf.add(files: [make(folder, 'a.txt').path], text: 'a.txt');
    expect(shelf.items.single.file, isNotNull);
  });

  test('something that is on the shelf already moves to the front', () async {
    final shelf = build();
    final a = make(folder, 'a.txt').path;
    final b = make(folder, 'b.txt').path;
    await shelf.add(files: [a]);
    await shelf.add(files: [b]);
    await shelf.add(text: 'x');
    await shelf.add(files: [a]);
    await shelf.add(text: 'x');
    expect(titles(shelf), ['x', 'a.txt', 'b.txt']);
  });

  test('taking a file off leaves the file alone, and can be undone', () async {
    final shelf = build();
    final a = make(folder, 'a.txt');
    await shelf.add(files: [a.path]);
    await shelf.add(text: 'x');
    final before = shelf.items;
    shelf.remove(shelf.items.last.id);
    expect(titles(shelf), ['x']);
    shelf.clear();
    await shelf.add(text: 'new');
    shelf.restore(before);
    expect(titles(shelf), ['new', 'x', 'a.txt']);
    await shelf.removeUnusedCopies();
    expect(a.existsSync(), isTrue);
  });

  test('says which files are gone', () async {
    final shelf = build();
    final a = make(folder, 'a.txt');
    await shelf.add(files: [a.path, folder.path]);
    expect(shelf.items.any(shelf.isMissing), isFalse);
    a.deleteSync();
    await shelf.refresh();
    expect(shelf.items.map(shelf.isMissing), [true, false]);
  });

  test('keeps a copy of a temporary file until it is taken off', () async {
    final shelf = build();
    final shot = make(temporary, 'Screenshot.png', 'pixels');
    await shelf.add(files: [shot.path]);
    shot.deleteSync();
    final item = shelf.items.single;
    expect(item.title, 'Screenshot.png');
    expect(path.isWithin(kept.path, item.file!), isTrue);
    expect(File(item.file!).readAsStringSync(), 'pixels');

    await shelf.removeUnusedCopies();
    expect(File(item.file!).existsSync(), isTrue);
    shelf.clear();
    await shelf.removeUnusedCopies();
    expect(File(item.file!).existsSync(), isFalse);
  });

  test('a temporary file that is gone already is reported', () async {
    final shelf = build();
    await shelf.add(files: [path.join(temporary.path, 'gone.png')]);
    expect(shelf.items, isEmpty);
    expect(shelf.problem, contains('could not be kept'));
    await shelf.add(text: 'fine');
    expect(shelf.problem, isNull);
  });

  test('a locked shelf is not written over', () async {
    saved.file.writeAsStringSync('secret');
    final shelf = build(isLocked: true);
    await shelf.add(text: 'x');
    await shelf.flush();
    expect(saved.file.readAsStringSync(), 'secret');
  });
}
