import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../storage/sealed_file.dart';
import '../storage/text_file.dart';

/// A text the user keeps for using again.
@immutable
class Snippet {
  const Snippet({
    required this.id,
    required this.name,
    required this.text,
    this.folder = '',
  });

  static Snippet? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final text = json['text'];
    if (id is! String || text is! String) return null;
    final name = json['name'];
    final folder = json['folder'];
    return Snippet(
      id: id,
      text: text,
      name: name is String ? name : '',
      folder: folder is String ? folder : '',
    );
  }

  final String id;

  /// What it is called; empty shows the text itself.
  final String name;

  /// The folder it is in, or empty for none.
  final String folder;
  final String text;

  /// One line that stands for it in a list.
  String get title {
    if (name.isNotEmpty) return name;
    for (final line in text.split('\n')) {
      if (line.trim().isNotEmpty) return line.trim();
    }
    return 'Empty Snippet';
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'folder': folder,
    'text': text,
  };

  @override
  bool operator ==(Object other) =>
      other is Snippet &&
      other.id == id &&
      other.name == name &&
      other.folder == folder &&
      other.text == text;

  @override
  int get hashCode => Object.hash(id, name, folder, text);
}

/// The saved snippets, sorted by folder and then by name, with those in no
/// folder first.
class SnippetLibrary extends ChangeNotifier {
  /// Without a [file] nothing is kept. [isLocked] says that there are saved
  /// snippets that cannot be read right now, which must not be replaced.
  SnippetLibrary({this._file, this.isLocked = false});

  static const _version = 1;

  final TextFile? _file;
  final bool isLocked;
  List<Snippet> _snippets = const [];
  Future<void> _lastSave = Future.value();
  int _idCounter = 0;

  /// What went wrong with saving, or null when all is well.
  String? get saveError => _saveError;
  String? _saveError;

  List<Snippet> get snippets => _snippets;

  /// The folders in use, sorted.
  List<String> get folders => {
    for (final snippet in _snippets)
      if (snippet.folder.isNotEmpty) snippet.folder,
  }.toList();

  Future<void> load() async {
    final file = _file;
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.read());
      final list = decoded is Map<String, Object?> ? decoded['snippets'] : null;
      if (list is! List) return;
      _snippets = _sorted([for (final item in list) ?Snippet.fromJson(item)]);
      notifyListeners();
    } on Object catch (error) {
      debugPrint('Could not read the snippets: $error');
      // Out of the way, so that saving new ones does not write over it.
      if (error is SealException || error is FormatException) {
        await setAside(file.file);
      }
    }
  }

  /// Saves a new snippet and returns it.
  Snippet add({required String text, String name = '', String folder = ''}) {
    final now = DateTime.now().microsecondsSinceEpoch;
    final snippet = Snippet(
      id: '${now.toRadixString(36)}-${_idCounter++}',
      name: name.trim(),
      folder: folder.trim(),
      text: text,
    );
    put(snippet);
    return snippet;
  }

  /// Saves [snippet], in place of the one with the same id if there is one.
  void put(Snippet snippet) => _commit([
    for (final other in _snippets)
      if (other.id != snippet.id) other,
    snippet,
  ]);

  void remove(String id) => _commit([
    for (final snippet in _snippets)
      if (snippet.id != id) snippet,
  ]);

  /// Snippets whose name, folder or text contains every word of [query].
  List<Snippet> search(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    if (words.isEmpty) return _snippets;
    return [
      for (final snippet in _snippets)
        if (words.every(
          '${snippet.name}\n${snippet.folder}\n${snippet.text}'
              .toLowerCase()
              .contains,
        ))
          snippet,
    ];
  }

  /// Waits for everything changed so far to be saved.
  Future<void> flush() => _lastSave;

  void _commit(List<Snippet> next) {
    _snippets = _sorted(next);
    notifyListeners();
    final file = _file;
    if (file == null || isLocked) return;
    final payload = jsonEncode({
      'version': _version,
      'snippets': [for (final snippet in _snippets) snippet.toJson()],
    });
    _lastSave = _lastSave.then((_) async {
      final before = _saveError;
      try {
        await file.write(payload);
        _saveError = null;
      } on Object catch (error) {
        debugPrint('Could not save the snippets: $error');
        _saveError = 'The last change could not be saved.';
      }
      if (_saveError != before) notifyListeners();
    });
  }

  static List<Snippet> _sorted(List<Snippet> snippets) {
    int compare(String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase());
    return List.unmodifiable(
      List.of(snippets)..sort((a, b) {
        final byFolder = compare(a.folder, b.folder);
        if (byFolder != 0) return byFolder;
        final byName = compare(a.title, b.title);
        return byName != 0 ? byName : a.id.compareTo(b.id);
      }),
    );
  }
}
