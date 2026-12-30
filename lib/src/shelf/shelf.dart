import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

import '../history/clipboard_entry.dart' show pathStyleOf;
import '../history/file_vault.dart';
import '../storage/sealed_file.dart';
import '../storage/text_file.dart';

/// A file, folder or text put down on the shelf: exactly one of [file] and
/// [text] is given.
@immutable
class ShelfItem {
  const ShelfItem.file(this.id, String this.file) : text = null;

  const ShelfItem.text(this.id, String this.text) : file = null;

  static ShelfItem? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    return switch (json) {
      {'id': final String id, 'file': final String file} => ShelfItem.file(
        id,
        file,
      ),
      {'id': final String id, 'text': final String text} => ShelfItem.text(
        id,
        text,
      ),
      _ => null,
    };
  }

  final String id;

  /// Where the file or folder is.
  final String? file;
  final String? text;

  /// One line that stands for it in a list.
  String get title {
    final file = this.file;
    if (file != null) return pathStyleOf(file).basename(file);
    return text!.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  Map<String, Object?> toJson() => {
    'id': id,
    if (file != null) 'file': file else 'text': text,
  };
}

/// Things dragged onto the panel to be dragged somewhere else later, newest
/// first.
///
/// Files stay where they are and the shelf remembers the place, so taking
/// one off the shelf never deletes it. The exception is a file in the
/// system's folder for temporary files, as the picture of a screenshot just
/// taken is: it would soon be gone, so a copy is kept.
class Shelf extends ChangeNotifier {
  /// Without a [file] nothing is remembered, and without [copies] no copies
  /// are made. [isLocked] says that there is a saved shelf that cannot be
  /// read right now, which must not be replaced.
  Shelf({this._file, this.copies, this.isLocked = false, Directory? temporary})
    : _temporary = temporary ?? Directory.systemTemp;

  static const _version = 1;

  final TextFile? _file;
  final FileVault? copies;
  final bool isLocked;
  final Directory _temporary;

  List<ShelfItem> _items = const [];
  Set<String> _missing = const {};
  Future<void> _lastAdd = Future.value();
  Future<void> _lastSave = Future.value();
  int _idCounter = 0;

  List<ShelfItem> get items => _items;

  /// What went wrong last, or null when all is well.
  String? get problem => _problem;
  String? _problem;

  /// Whether the file of [item] was not there when last looked for.
  bool isMissing(ShelfItem item) => _missing.contains(item.id);

  Future<void> load() async {
    final file = _file;
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.read());
      final list = decoded is Map<String, Object?> ? decoded['items'] : null;
      if (list is! List) return;
      _items = List.unmodifiable([
        for (final item in list) ?ShelfItem.fromJson(item),
      ]);
      notifyListeners();
    } on Object catch (error) {
      debugPrint('Could not read the shelf: $error');
      // Out of the way, so that saving a new one does not write over it.
      if (error is SealException || error is FormatException) {
        await setAside(file.file);
      }
    }
  }

  /// Puts down what was dropped: [files], or [text] when there are none. A
  /// file or text that is here already moves to the front.
  Future<void> add({List<String> files = const [], String? text}) =>
      _lastAdd = _lastAdd.then((_) => _add(files, text));

  Future<void> _add(List<String> files, String? text) async {
    final added = <ShelfItem>[];
    var failed = 0;
    for (final file in files) {
      try {
        added.add(ShelfItem.file(_newId(), await _lasting(file)));
      } on FileSystemException catch (error) {
        debugPrint('Could not keep a dropped file: $error');
        failed++;
      }
    }
    if (files.isEmpty && text != null && text.trim().isNotEmpty) {
      added.add(ShelfItem.text(_newId(), text));
    }
    _problem = switch (failed) {
      0 => null,
      1 => 'One file could not be kept.',
      _ => '$failed files could not be kept.',
    };
    bool isAdded(ShelfItem item) => added.any(
      (other) => item.file == null
          ? other.text == item.text
          : other.file != null && path.equals(other.file!, item.file!),
    );
    _commit([
      ...added,
      for (final item in _items)
        if (!isAdded(item)) item,
    ]);
    await refresh();
  }

  /// Takes one item off the shelf. The file itself is not touched.
  void remove(String id) => removeAll({id});

  /// Takes several off at once.
  void removeAll(Set<String> ids) => _commit([
    for (final item in _items)
      if (!ids.contains(item.id)) item,
  ]);

  void clear() => _commit(const []);

  /// Puts the shelf back as it was [before] something was taken off; what
  /// was put down since stays, in front.
  void restore(List<ShelfItem> before) {
    final known = {for (final item in before) item.id};
    _commit([
      for (final item in _items)
        if (!known.contains(item.id)) item,
      ...before,
    ]);
  }

  /// Looks which files are still there.
  Future<void> refresh() async {
    final missing = <String>{};
    for (final item in _items) {
      final file = item.file;
      if (file == null) continue;
      if (await FileSystemEntity.type(file) == FileSystemEntityType.notFound) {
        missing.add(item.id);
      }
    }
    if (setEquals(missing, _missing)) return;
    _missing = missing;
    notifyListeners();
  }

  /// Deletes copies that nothing on the shelf refers to any more.
  Future<void> removeUnusedCopies() async {
    if (isLocked) return;
    await _lastAdd;
    await copies?.removeAllExcept([
      for (final item in _items)
        if (item.file != null) item.file!,
    ]);
  }

  /// Waits for everything changed so far to be saved.
  Future<void> flush() async {
    await _lastAdd;
    await _lastSave;
  }

  /// Where the file dropped from [file] can be found from now on.
  Future<String> _lasting(String file) async {
    final copies = this.copies;
    if (copies == null || !_isTemporary(file) || copies.holds(file)) {
      return file;
    }
    // A folder is left where it is.
    if (await FileSystemEntity.isDirectory(file)) return file;
    final copy = await copies.begin(_newId(), [path.basename(file)]);
    try {
      await for (final bytes in File(file).openRead()) {
        copy.add(0, bytes);
      }
      return (await copy.finish()).single;
    } on FileSystemException {
      await copy.abandon();
      rethrow;
    }
  }

  bool _isTemporary(String file) {
    // macOS reaches the same folder by two names.
    String plain(String name) =>
        name.startsWith('/private/') ? name.substring(8) : name;
    return path.isWithin(plain(_temporary.path), plain(file));
  }

  String _newId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return '${now.toRadixString(36)}-${_idCounter++}';
  }

  void _commit(List<ShelfItem> next) {
    _items = List.unmodifiable(next);
    notifyListeners();
    final file = _file;
    if (file == null || isLocked) return;
    final payload = jsonEncode({
      'version': _version,
      'items': [for (final item in _items) item.toJson()],
    });
    _lastSave = _lastSave.then((_) async {
      try {
        await file.write(payload);
      } on Object catch (error) {
        debugPrint('Could not save the shelf: $error');
        _problem = 'The shelf could not be saved.';
        notifyListeners();
      }
    });
  }
}
