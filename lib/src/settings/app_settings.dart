import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// The middle of which screen edge opens the panel, and where it then rests.
enum PanelEdge {
  top('Top'),
  bottom('Bottom'),
  left('Left'),
  right('Right'),

  /// No edge: the panel opens with the shortcut or from the tray only. It
  /// rests at the top.
  off('Off');

  const PanelEdge(this.label);

  final String label;
}

/// What the user can choose about how the app behaves.
@immutable
class AppSettings {
  const AppSettings({
    this.edge = PanelEdge.top,
    this.openShortcut = defaultOpenShortcut,
    this.maxEntries = 200,
    this.maxImages = 40,
    this.keepDays = 0,
    this.pastePlain = false,
    this.readPictures = true,
  });

  /// Reads settings saved earlier. Anything missing or not understood is as
  /// it is by default.
  factory AppSettings.fromJson(Map<String, Object?> json) {
    const standard = AppSettings();
    int count(String name, int otherwise, {int least = 1}) {
      final value = json[name];
      return value is int && value >= least ? value : otherwise;
    }

    final shortcut = json['openShortcut'];
    final pastePlain = json['pastePlain'];
    final readPictures = json['readPictures'];
    return AppSettings(
      edge: PanelEdge.values.asNameMap()[json['edge']] ?? standard.edge,
      openShortcut: shortcut is String ? shortcut : standard.openShortcut,
      maxEntries: count('maxEntries', standard.maxEntries),
      maxImages: count('maxImages', standard.maxImages),
      keepDays: count('keepDays', standard.keepDays, least: 0),
      pastePlain: pastePlain is bool ? pastePlain : standard.pastePlain,
      readPictures: readPictures is bool ? readPictures : standard.readPictures,
    );
  }

  static const defaultOpenShortcut = 'Ctrl+Alt+V';

  /// Pastes the next of several entries picked to go one by one. Only taken
  /// from other apps while there are entries waiting.
  static const pasteNextShortcut = 'Ctrl+Alt+N';

  final PanelEdge edge;

  /// The keys that open the panel from anywhere, such as `Ctrl+Alt+V`; empty
  /// for none.
  final String openShortcut;

  /// How many unpinned entries, and pictures among them, are kept.
  final int maxEntries;
  final int maxImages;

  /// Unpinned entries older than this many days are deleted; 0 keeps them.
  final int keepDays;

  /// Whether picking an entry leaves its formatting behind.
  final bool pastePlain;

  /// Whether the words in copied pictures are read, so a search finds them.
  final bool readPictures;

  Duration? get maxAge => keepDays == 0 ? null : Duration(days: keepDays);

  AppSettings copyWith({
    PanelEdge? edge,
    String? openShortcut,
    int? maxEntries,
    int? maxImages,
    int? keepDays,
    bool? pastePlain,
    bool? readPictures,
  }) {
    return AppSettings(
      edge: edge ?? this.edge,
      openShortcut: openShortcut ?? this.openShortcut,
      maxEntries: maxEntries ?? this.maxEntries,
      maxImages: maxImages ?? this.maxImages,
      keepDays: keepDays ?? this.keepDays,
      pastePlain: pastePlain ?? this.pastePlain,
      readPictures: readPictures ?? this.readPictures,
    );
  }

  Map<String, Object?> toJson() => {
    'edge': edge.name,
    'openShortcut': openShortcut,
    'maxEntries': maxEntries,
    'maxImages': maxImages,
    'keepDays': keepDays,
    'pastePlain': pastePlain,
    'readPictures': readPictures,
  };

  @override
  bool operator ==(Object other) =>
      other is AppSettings && mapEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// Holds the settings in force and keeps them in a file.
class SettingsController extends ChangeNotifier {
  /// Without a [file] nothing is kept.
  SettingsController({this._file, this._value = const AppSettings()});

  final File? _file;
  AppSettings _value;
  Future<void> _lastSave = Future.value();

  AppSettings get value => _value;

  Future<void> load() async {
    try {
      final file = _file;
      if (file == null || !await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return;
      _value = AppSettings.fromJson(decoded);
      notifyListeners();
    } on Object catch (error) {
      debugPrint('Could not read the settings: $error');
    }
  }

  /// Puts [next] in force and saves it.
  Future<void> update(AppSettings next) {
    if (next == _value) return _lastSave;
    _value = next;
    notifyListeners();
    final file = _file;
    if (file == null) return _lastSave;
    return _lastSave = _lastSave.then((_) async {
      try {
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(jsonEncode(next.toJson()), flush: true);
        await temporary.rename(file.path);
      } on FileSystemException catch (error) {
        debugPrint('Could not save the settings: $error');
      }
    });
  }
}
