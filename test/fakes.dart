import 'dart:ui';

import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:pastehive/src/history/clipboard_entry.dart' show TextFormatting;
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/history/history_store.dart';
import 'package:pastehive/src/platform/ports.dart';

/// A 1440x900 screen with a 25 px menu bar, like a MacBook.
const laptop = DisplayGeometry(
  bounds: Rect.fromLTWH(0, 0, 1440, 900),
  workArea: Rect.fromLTWH(0, 25, 1440, 875),
);

/// A second screen to the right of [laptop], with a taskbar at the bottom.
const external = DisplayGeometry(
  bounds: Rect.fromLTWH(1440, 0, 1920, 1080),
  workArea: Rect.fromLTWH(1440, 0, 1920, 1040),
);

class FakePointer implements PointerPort {
  FakePointer({
    this.cursor = const Offset(700, 500),
    List<DisplayGeometry>? all,
  }) : all = all ?? [laptop];

  Offset cursor;
  List<DisplayGeometry> all;
  int displayQueries = 0;

  @override
  Offset cursorPosition() => cursor;

  @override
  List<DisplayGeometry> displays() {
    displayQueries++;
    return all;
  }
}

class FakeWindow implements PanelWindowPort {
  FakeWindow({this.canPrepare = true, this.hasMaterial = true});

  final bool canPrepare;

  @override
  final bool hasMaterial;

  bool prepared = false;
  bool visible = false;
  Rect? frame;
  final List<double> progress = [];
  int hideCount = 0;

  @override
  bool letsPointerThrough = false;
  int showCount = 0;

  /// What [show] hands back, as a real window that draws its own glass does.
  BackdropCapture? backdropToReturn;

  @override
  EdgeInsets chromeInsets = EdgeInsets.zero;
  void Function()? _onBlur;

  /// Pretends the user clicked another window.
  void blur() => _onBlur?.call();

  @override
  bool prepare() => prepared = canPrepare;

  @override
  BackdropCapture? show(Rect frame) {
    this.frame = frame;
    visible = true;
    showCount++;
    return backdropToReturn;
  }

  @override
  void applyRevealProgress(Rect frame, double progress) {
    this.frame = frame;
    this.progress.add(progress);
  }

  @override
  void hide() {
    visible = false;
    hideCount++;
  }

  @override
  bool canPaste = false;

  @override
  bool pasteBlocked = false;

  int askedToAllow = 0;

  @override
  void askToAllowPasting() => askedToAllow++;

  int pasteCount = 0;

  @override
  Future<bool> pasteIntoPreviousWindow() async {
    if (!canPaste) return false;
    pasteCount++;
    return true;
  }

  /// Pastes made without the panel having been open.
  int frontPasteCount = 0;

  @override
  Future<bool> pasteIntoFrontWindow() async {
    if (!canPaste) return false;
    frontPasteCount++;
    return true;
  }

  @override
  void Function() watchBlur(void Function() onBlur) {
    _onBlur = onBlur;
    return () => _onBlur = null;
  }
}

class FakeClipboard implements ClipboardPort {
  FakeClipboard({this.text, this.canWatch = true});

  String? text;
  TextFormatting? formatting;
  List<String> files = const [];
  ClipboardImage? image;

  /// What reading the clipboard gives after an image was written to it. A
  /// real clipboard re-encodes pictures, so it need not be the same bytes.
  ClipboardImage? imageWrittenBack;

  final List<String> written = [];
  final List<String> writtenImages = [];
  final List<List<String>> writtenFiles = [];
  final List<void Function()> _watchers = [];

  @override
  final bool canWatch;

  bool get isWatched => _watchers.isNotEmpty;

  /// Pretends another app copied [value].
  void copyFromElsewhere(String value, {TextFormatting? formatting}) {
    text = value;
    this.formatting = formatting;
    files = const [];
    image = null;
    _notify();
  }

  /// Pretends another app copied a picture.
  void copyImageFromElsewhere(ClipboardImage value) {
    text = null;
    files = const [];
    image = value;
    _notify();
  }

  /// Pretends files were copied in a file manager.
  void copyFilesFromElsewhere(List<String> paths) {
    text = null;
    image = null;
    files = paths;
    _notify();
  }

  void _notify() {
    for (final watcher in List.of(_watchers)) {
      watcher();
    }
  }

  @override
  void Function() watch(void Function() onChanged) {
    _watchers.add(onChanged);
    return () => _watchers.remove(onChanged);
  }

  /// How many reads are still to be refused, as a real clipboard does while
  /// another program has it open.
  int busyReads = 0;

  void _refuseIfBusy() {
    if (busyReads > 0) {
      busyReads--;
      throw StateError('Clipboard operation failed');
    }
  }

  @override
  Future<String?> readText() async {
    _refuseIfBusy();
    return text;
  }

  @override
  Future<List<String>> readFiles() async {
    _refuseIfBusy();
    return files;
  }

  @override
  Future<ClipboardImage?> readImage() async => image;

  @override
  bool writeImage(String path) {
    writtenImages.add(path);
    text = null;
    files = const [];
    image = imageWrittenBack;
    _notify();
    return true;
  }

  @override
  bool writeFiles(List<String> paths) {
    writtenFiles.add(paths);
    text = null;
    image = null;
    files = paths;
    _notify();
    return true;
  }

  @override
  bool writeText(String text, {TextFormatting? formatting}) {
    written.add(text);
    copyFromElsewhere(text, formatting: formatting);
    return true;
  }

  @override
  Future<TextFormatting?> readFormatting() async => formatting;
}

class FakeDrags implements DragPort {
  void Function()? _onEntered;
  void Function()? _onLeft;
  void Function(List<String>, String?)? _onDropped;
  void Function()? _onEnded;

  /// What was dragged out, one for each drag.
  final List<({List<String> files, String? text})> dragged = [];

  /// Whether the system lets a drag start.
  bool canStart = true;

  bool get isWatched => _onDropped != null;

  /// Pretends something is dragged over the panel. Like the real one, a
  /// panel that does not accept it hears nothing.
  void enter() {
    if (accepting) _onEntered?.call();
  }

  void leave() => _onLeft?.call();

  void drop({List<String> files = const [], String? text}) =>
      _onDropped?.call(files, text);

  /// Pretends what was dragged out has been let go.
  void end() => _onEnded?.call();

  @override
  bool isSupported = true;

  @override
  bool accepting = true;

  @override
  void Function() watchDrops({
    required void Function() onEntered,
    required void Function() onLeft,
    required void Function(List<String> files, String? text) onDropped,
  }) {
    _onEntered = onEntered;
    _onLeft = onLeft;
    _onDropped = onDropped;
    return () => _onEntered = _onLeft = _onDropped = null;
  }

  @override
  bool dragOut({
    List<String> files = const [],
    String? text,
    required void Function() onEnded,
  }) {
    if (!canStart) return false;
    dragged.add((files: files, text: text));
    _onEnded = onEnded;
    return true;
  }
}

class FakePictureText implements PictureTextPort {
  /// The words in each picture, by its file name; one that is not here cannot
  /// be read.
  final Map<String, String> words = {};
  final List<String> asked = [];

  @override
  Future<String?> read(String file) async {
    asked.add(file);
    return words[file.split(RegExp(r'[/\\]')).last];
  }
}

class FakeShortcuts implements ShortcutPort {
  /// What is registered, by its keys.
  final Map<String, void Function()> registered = {};

  /// Keys another app has already taken.
  final Set<String> taken = {};

  @override
  bool isSupported = true;

  /// Pretends the user pressed [keys]. Returns whether anything listened.
  bool press(String keys) {
    final action = registered[keys];
    action?.call();
    return action != null;
  }

  @override
  bool register(String keys, void Function() onPressed) {
    if (taken.contains(keys)) return false;
    registered[keys] = onPressed;
    return true;
  }

  @override
  void unregister(String keys) => registered.remove(keys);
}

class FakeTray implements TrayPort {
  FakeTray({this.supported = true});

  final bool supported;
  TrayActions? actions;
  bool? paused;
  bool disposed = false;

  @override
  bool install(TrayActions actions) {
    if (!supported) return false;
    this.actions = actions;
    return true;
  }

  @override
  void setPaused(bool paused) => this.paused = paused;

  @override
  void dispose() => disposed = true;
}

/// A clock that moves forward one minute every time it is read, so entries
/// recorded one after another have distinct, ordered times.
DateTime Function() tickingClock([DateTime? start]) {
  var now = start ?? DateTime.utc(2026, 11, 26, 9);
  return () {
    now = now.add(const Duration(minutes: 1));
    return now;
  };
}

/// A history that saves immediately and keeps its entries in memory.
ClipboardHistory historyWith(
  List<String> texts, {
  MemoryHistoryStore? store,
  DateTime Function()? clock,
}) {
  final history = ClipboardHistory(
    store: store ?? MemoryHistoryStore(),
    clock: clock ?? tickingClock(),
    saveDelay: Duration.zero,
  );
  texts.forEach(history.record);
  return history;
}
