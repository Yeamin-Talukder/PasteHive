import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../storage/key_keeper.dart';
import '../storage/sealed_file.dart';
import 'clipboard_entry.dart';

/// Where the clipboard history lives between launches.
abstract interface class HistoryStore {
  /// The saved entries, or an empty list when nothing was saved yet or the
  /// saved data cannot be read.
  Future<List<ClipboardEntry>> load();

  Future<void> save(List<ClipboardEntry> entries);

  /// True when there is a saved history that could not be opened. What
  /// [load] gave is then not all there is: nothing is saved over it, and
  /// files it may refer to must be left alone.
  bool get isLocked;
}

/// Keeps nothing; for tests and for running without a writable disk.
class MemoryHistoryStore implements HistoryStore {
  MemoryHistoryStore([List<ClipboardEntry> initial = const []])
    : saved = List.of(initial);

  List<ClipboardEntry> saved;
  int saveCount = 0;

  @override
  bool isLocked = false;

  @override
  Future<List<ClipboardEntry>> load() async => List.of(saved);

  @override
  Future<void> save(List<ClipboardEntry> entries) async {
    saved = List.of(entries);
    saveCount++;
  }
}

/// One JSON file. Written to a sibling file first and then renamed over the
/// old one, so a crash mid-write cannot leave a half-written history.
///
/// The file is plain text on disk: anything copied, including secrets, is
/// readable by whoever can read the user's files. Used where the system has
/// no place to keep a key (see [SealedHistoryStore]), and on phones, where
/// the system keeps other apps out and encrypts the storage itself.
class JsonFileHistoryStore implements HistoryStore {
  JsonFileHistoryStore(this.file);

  static const _version = 1;

  final File file;

  @override
  bool get isLocked => false;

  @override
  Future<List<ClipboardEntry>> load() async {
    try {
      if (!await file.exists()) return const [];
      return _decode(await file.readAsString());
    } on FormatException {
      return const [];
    } on TypeError {
      // A file from a different shape of this app; start over rather than
      // refuse to launch.
      return const [];
    } on FileSystemException {
      return const [];
    }
  }

  @override
  Future<void> save(List<ClipboardEntry> entries) async {
    final payload = _encode(entries);
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(payload, flush: true);
    await temporary.rename(file.path);
  }

  static List<ClipboardEntry> _decode(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, Object?>) return const [];
    final entries = decoded['entries'];
    if (entries is! List) return const [];
    return [
      for (final entry in entries)
        if (entry is Map<String, Object?>) ClipboardEntry.fromJson(entry),
    ];
  }

  static String _encode(List<ClipboardEntry> entries) => jsonEncode({
    'version': _version,
    'entries': [for (final entry in entries) entry.toJson()],
  });
}

/// The history in an encrypted file.
///
/// Older versions of the app kept it as plain text in [plain]. Whatever is
/// found there is taken in, and once it is safely in the encrypted file the
/// plain one is emptied. It is not removed: an older version finding no file
/// would start over from its predecessor's data.
class SealedHistoryStore implements HistoryStore {
  SealedHistoryStore({required this.sealed, required this.plain});

  final SealedFile sealed;
  final JsonFileHistoryStore plain;
  bool _locked = false;

  @override
  bool get isLocked => _locked;

  @override
  Future<List<ClipboardEntry>> load() async {
    var entries = const <ClipboardEntry>[];
    if (await sealed.exists()) {
      try {
        entries = JsonFileHistoryStore._decode(await sealed.read());
      } on SealException catch (error) {
        // Damaged: it will not open next time either.
        debugPrint('The saved history is damaged: $error');
        await setAside(sealed.file);
      } on Object catch (error) {
        debugPrint('Could not open the saved history: $error');
        _locked = true;
        return const [];
      }
    }
    final older = await plain.load();
    if (older.isEmpty) return entries;

    final known = {for (final entry in entries) entry.signature};
    final merged = [
      ...entries,
      for (final entry in older)
        if (known.add(entry.signature)) entry,
    ];
    try {
      await save(merged);
      // Read back before the only other copy goes.
      final check = JsonFileHistoryStore._decode(await sealed.read());
      if (listEquals(check, merged)) await plain.save(const []);
    } on Object catch (error) {
      debugPrint('Could not encrypt the older history yet: $error');
    }
    return merged;
  }

  @override
  Future<void> save(List<ClipboardEntry> entries) async {
    if (_locked) return;
    await sealed.write(JsonFileHistoryStore._encode(entries));
  }
}

/// Opens the encrypted history in [sealed], taking in what an older version
/// left in [plain].
///
/// Where the system will not keep a key the history stays in the plain file
/// it always was in. A history whose key is gone for good is set aside, not
/// deleted, and a new one begins; one whose key is only out of reach right
/// now is left alone (see [LockedHistoryStore]).
Future<HistoryStore> openHistoryStore({
  required File plain,
  required File sealed,
  required KeyKeeper keeper,
}) async {
  final plainStore = JsonFileHistoryStore(plain);
  var anythingSealed = await sealed.exists();
  try {
    Uint8List key;
    try {
      key = await obtainKey(keeper, anythingSealed: anythingSealed);
    } on KeyException catch (error) {
      if (error.problem != KeyProblem.missing || !anythingSealed) rethrow;
      await setAside(sealed);
      anythingSealed = false;
      key = await obtainKey(keeper, anythingSealed: false);
    }
    return SealedHistoryStore(
      sealed: SealedFile(sealed, key),
      plain: plainStore,
    );
  } on Object catch (error) {
    debugPrint('No key for the history: $error');
    return anythingSealed ? const LockedHistoryStore() : plainStore;
  }
}

/// Stands in when the saved history exists but there is no key for it: the
/// list starts empty, nothing is written, and the file waits for next time.
class LockedHistoryStore implements HistoryStore {
  const LockedHistoryStore();

  @override
  bool get isLocked => true;

  @override
  Future<List<ClipboardEntry>> load() async => const [];

  @override
  Future<void> save(List<ClipboardEntry> entries) async {}
}
