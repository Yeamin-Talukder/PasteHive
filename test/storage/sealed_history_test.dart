import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:pastehive/src/history/clipboard_entry.dart';
import 'package:pastehive/src/history/history_store.dart';
import 'package:pastehive/src/storage/key_keeper.dart';
import 'package:pastehive/src/storage/sealed_file.dart';
import 'package:pastehive/src/storage/vault.dart';

ClipboardEntry _entry(String text, {int minute = 0}) => ClipboardEntry(
  id: 'id-$text',
  text: text,
  copiedAt: DateTime.utc(2026, 11, 26, 9, minute),
);

void main() {
  late Directory folder;
  late File plain;
  late File sealed;
  late MemoryKeyKeeper keeper;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('sealed_history_test');
    plain = File(path.join(folder.path, 'history.json'));
    sealed = File(path.join(folder.path, 'history.enc'));
    keeper = MemoryKeyKeeper();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<HistoryStore> open() async => openHistoryStore(
    await openVault(keeper, [sealed]),
    plain: plain,
    sealed: sealed,
  );

  List<String> setAsideFiles() => [
    for (final file in folder.listSync())
      if (file.path.contains('unreadable')) file.path,
  ];

  test('comes back as it was, and is not readable on disk', () async {
    final entries = [_entry('my secret — “ü”'), _entry('another')];
    await (await open()).save(entries);

    final raw = latin1.decode(sealed.readAsBytesSync());
    expect(raw, isNot(contains('secret')));
    expect(raw, isNot(contains('entries')));
    expect(await (await open()).load(), entries);
  });

  test('two saves of the same thing look different', () async {
    final file = SealedFile(sealed, Uint8List(32));
    await file.write('same');
    final first = sealed.readAsBytesSync();
    await file.write('same');
    expect(sealed.readAsBytesSync(), isNot(first));
  });

  test('takes in an older plain history, then empties it', () async {
    final entries = [_entry('one'), _entry('two')];
    await JsonFileHistoryStore(plain).save(entries);

    expect(await (await open()).load(), entries);
    expect(plain.readAsStringSync(), isNot(contains('one')));
    // It stays there: an older version must not go looking further back.
    expect(plain.existsSync(), isTrue);
    expect(await (await open()).load(), entries);
  });

  test('adds what an older version recorded in between', () async {
    await (await open()).save([_entry('one'), _entry('two')]);
    await JsonFileHistoryStore(plain).save([_entry('two'), _entry('three')]);
    expect(
      [for (final entry in await (await open()).load()) entry.text],
      ['one', 'two', 'three'],
    );
  });

  test('stays plain when the system will not keep a key', () async {
    await JsonFileHistoryStore(plain).save([_entry('one')]);
    keeper.refuse = true;
    final store = await open();
    expect(store, isA<JsonFileHistoryStore>());
    expect(await store.load(), hasLength(1));
    expect(sealed.existsSync(), isFalse);
  });

  test('is left alone while its key is out of reach', () async {
    await (await open()).save([_entry('one')]);
    final before = sealed.readAsBytesSync();

    keeper.refuse = true;
    final locked = await open();
    expect(locked.isLocked, isTrue);
    expect(await locked.load(), isEmpty);
    await locked.save([_entry('new')]);
    expect(sealed.readAsBytesSync(), before);
    expect(plain.existsSync(), isFalse);

    keeper.refuse = false;
    expect(await (await open()).load(), [_entry('one')]);
  });

  test('is set aside, not deleted, when its key is gone', () async {
    await (await open()).save([_entry('one')]);
    keeper.key = null;
    final store = await open();
    expect(store.isLocked, isFalse);
    expect(await store.load(), isEmpty);
    expect(setAsideFiles(), hasLength(1));
    await store.save([_entry('new')]);
    expect(await (await open()).load(), [_entry('new')]);
  });

  test('is set aside when it is damaged', () async {
    await (await open()).save([_entry('one')]);
    final bytes = sealed.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 1;
    sealed.writeAsBytesSync(bytes);
    final store = await open();
    expect(await store.load(), isEmpty);
    expect(store.isLocked, isFalse);
    expect(setAsideFiles(), hasLength(1));
  });
}
