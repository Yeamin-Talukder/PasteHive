import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/app_shell.dart';
import 'package:pastehive/src/history/clipboard_entry.dart';
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/history/history_store.dart';
import 'package:pastehive/src/settings/app_settings.dart';
import 'package:pastehive/src/shelf/shelf.dart';
import 'package:pastehive/src/shell/panel_controller.dart';
import 'package:pastehive/src/sync/sync_ports.dart';
import 'package:pastehive/src/sync/sync_service.dart';

import 'fakes.dart';
import 'sync/memory_network.dart';

void main() {
  late MemoryHistoryStore store;
  late ClipboardHistory history;
  late FakeClipboard clipboard;
  late FakeTray tray;
  late FakeWindow window;
  late PanelController panel;
  late int quitCount;
  late SettingsController settings;
  late FakeShortcuts shortcuts;
  late FakePictureText pictureText;
  final network = MemoryNetwork();

  late FakeDrags drags;

  AppShell buildShell() {
    return AppShell(
      history: history,
      panel: panel,
      // Sync is never given a key here, so it stays off; its behaviour
      // through the shell is covered in sync_through_shell_test.dart.
      sync: SyncService(
        discovery: network.discovery('10.0.0.1'),
        transport: network.transport('10.0.0.1'),
        store: MemorySyncSettingsStore(),
        defaultDeviceName: () => 'Test PC',
      ),
      clipboard: clipboard,
      tray: tray,
      onQuit: () async => quitCount++,
      settings: settings,
      shortcuts: shortcuts,
      pictureText: pictureText,
      drags: drags,
      pasteGap: Duration.zero,
    );
  }

  List<String> texts() => [for (final entry in history.entries) entry.text];

  setUp(() {
    store = MemoryHistoryStore();
    history = historyWith([], store: store);
    clipboard = FakeClipboard(text: 'already there');
    tray = FakeTray();
    window = FakeWindow();
    panel = PanelController(
      pointer: FakePointer(),
      window: window,
      pollInterval: const Duration(days: 1),
    );
    quitCount = 0;
    settings = SettingsController();
    shortcuts = FakeShortcuts();
    pictureText = FakePictureText();
    drags = FakeDrags();
    addTearDown(panel.dispose);
  });

  group('shelf', () {
    late AppShell shell;
    late Shelf shelf;
    setUp(() async {
      clipboard.text = null;
      window.canPaste = true;
      shelf = Shelf();
      shell = buildShell()..shelf = shelf;
      await shell.start();
      panel.open();
    });

    test('holding something over the panel shows the shelf, and letting go '
        'puts it there', () async {
      drags.enter();
      expect(shell.page.value, PanelPage.shelf);
      expect(shell.dropping.value, isTrue);
      drags.leave();
      expect(shell.dropping.value, isFalse);
      drags
        ..enter()
        ..drop(text: 'a note');
      expect(shell.dropping.value, isFalse);
      await pumpEventQueue();
      expect(shelf.items.single.text, 'a note');
      expect(history.isEmpty, isTrue);
    });

    test('nothing can be dropped on a view the user may be typing in', () {
      for (final page in [PanelPage.snippets, PanelPage.sync]) {
        shell.page.value = page;
        drags.enter();
        expect(shell.page.value, page);
      }
      shell.page.value = PanelPage.shelf;
      expect(drags.accepting, isTrue);
      expect(panel.holdOpen, isFalse);
    });

    test(
      'what is dragged out does not come back when it passes the panel',
      () async {
        await shelf.add(text: 'one');
        await shelf.add(text: 'two');
        expect(shell.dragOut(shelf.items), isTrue);
        expect(drags.dragged.single.text, 'two\none');
        shell.page.value = PanelPage.history;
        drags
          ..enter()
          ..drop(text: 'two\none');
        await pumpEventQueue();
        expect(shell.dropping.value, isFalse);
        expect(shelf.items, hasLength(2));
        drags.end();
        drags.enter();
        expect(shell.dropping.value, isTrue);
      },
    );

    test('files are dragged as files, and picked ones are pasted', () async {
      await shelf.add(text: 'one');
      await shelf.add(files: ['/somewhere/a.txt']);
      shell.dragOut(shelf.items);
      expect(drags.dragged.single.files, ['/somewhere/a.txt']);
      expect(drags.dragged.single.text, isNull);
      drags.end();

      shell.copyFromShelf([shelf.items.first]);
      await shell.pasted;
      expect(clipboard.writtenFiles, [
        ['/somewhere/a.txt'],
      ]);
      shell.copyFromShelf([shelf.items.last]);
      await shell.pasted;
      expect(clipboard.written, ['one']);
      expect(window.pasteCount, 2);
    });

    test('a drag that cannot start changes nothing', () async {
      await shelf.add(text: 'one');
      drags.canStart = false;
      expect(shell.dragOut(shelf.items), isFalse);
      drags.enter();
      expect(shell.dropping.value, isTrue);
    });

    test('quitting stops listening for drops', () async {
      await shell.quit();
      expect(drags.isWatched, isFalse);
    });
  });

  test(
    'start sets up the panel and the tray and records what is on the clipboard',
    () async {
      final shell = buildShell();
      await shell.start();

      expect(shell.panelReady, isTrue);
      expect(shell.trayReady, isTrue);
      expect(window.prepared, isTrue);
      expect(clipboard.isWatched, isTrue);
      expect(texts(), ['already there']);
    },
  );

  test('records what other apps copy, in order', () async {
    final shell = buildShell();
    await shell.start();

    clipboard.copyFromElsewhere('first');
    await pumpEventQueue();
    clipboard.copyFromElsewhere('second');
    await pumpEventQueue();

    expect(texts(), ['second', 'first', 'already there']);
  });

  test('a clipboard holding no text records nothing', () async {
    clipboard.text = null;
    await buildShell().start();
    expect(history.isEmpty, isTrue);
  });

  test('picking an entry puts it on the clipboard, moves it up and closes the panel', () async {
    history
      ..record('older')
      ..record('newer');
    clipboard.text = null;
    final shell = buildShell();
    await shell.start();
    panel.toggle();
    expect(panel.isOpen, isTrue);

    shell.copy(history.entries.last);
    await pumpEventQueue();

    expect(clipboard.written, ['older']);
    expect(texts(), ['older', 'newer']);
    expect(panel.isOpen, isFalse);
  });

  test(
    'picking an entry works where clipboard changes cannot be watched',
    () async {
      clipboard = FakeClipboard(canWatch: false);
      history
        ..record('older')
        ..record('newer');
      final shell = buildShell();
      await shell.start();
      expect(clipboard.isWatched, isFalse);

      shell.copy(history.entries.last);

      expect(clipboard.written, ['older']);
      expect(texts(), ['older', 'newer']);
    },
  );

  group('tray menu', () {
    test('toggles the panel', () async {
      await buildShell().start();
      tray.actions!.onTogglePanel();
      expect(panel.isOpen, isTrue);
      tray.actions!.onTogglePanel();
      expect(panel.isOpen, isFalse);
    });

    test('pausing stops recording until resumed', () async {
      await buildShell().start();

      tray.actions!.onPausedChanged(true);
      clipboard.copyFromElsewhere('secret');
      await pumpEventQueue();
      expect(texts(), ['already there']);

      tray.actions!.onPausedChanged(false);
      clipboard.copyFromElsewhere('public');
      await pumpEventQueue();
      expect(texts(), ['public', 'already there']);
    });

    test('clearing keeps pinned entries, and waits for a yes', () async {
      final shell = buildShell();
      await shell.start();
      clipboard.copyFromElsewhere('keep me');
      await pumpEventQueue();
      history.togglePin(history.entries.first.id);

      tray.actions!.onClearHistory();
      expect(panel.isOpen, isTrue);
      expect(shell.clearing.value, isTrue);
      shell.answerClear(false);
      expect(texts(), ['keep me', 'already there']);

      tray.actions!.onClearHistory();
      shell.answerClear(true);
      expect(texts(), ['keep me']);
      // With nothing left to delete there is nothing to ask.
      tray.actions!.onClearHistory();
      expect(shell.clearing.value, isFalse);
    });

    test('quitting saves first, then takes the icon down', () async {
      await buildShell().start();
      clipboard.copyFromElsewhere('last copy');
      await pumpEventQueue();

      tray.actions!.onQuit();
      await pumpEventQueue();

      expect(
        [for (final entry in store.saved) entry.text],
        ['last copy', 'already there'],
      );
      expect(tray.disposed, isTrue);
      expect(quitCount, 1);
      expect(clipboard.isWatched, isFalse);
    });
  });

  test('still starts when the system has no tray', () async {
    tray = FakeTray(supported: false);
    final shell = buildShell();
    await shell.start();
    expect(shell.trayReady, isFalse);
    expect(shell.panelReady, isTrue);
  });

  group('settings', () {
    test('the shortcut opens and closes the panel', () async {
      final shell = buildShell();
      await shell.start();
      expect(shortcuts.press('Ctrl+Alt+V'), isTrue);
      expect(panel.isOpen, isTrue);
      shortcuts.press('Ctrl+Alt+V');
      expect(panel.isOpen, isFalse);
      await shell.quit();
      expect(shortcuts.registered, isEmpty);
    });

    test('a changed shortcut replaces the old one', () async {
      final shell = buildShell();
      await shell.start();
      await settings.update(const AppSettings(openShortcut: 'Cmd+Shift+C'));
      expect(shortcuts.registered.keys, ['Cmd+Shift+C']);
      await settings.update(const AppSettings(openShortcut: ''));
      expect(shortcuts.registered, isEmpty);
      expect(shell.shortcutTaken.value, isFalse);
      await shell.quit();
    });

    test('says when the keys are taken, and lets go while choosing', () async {
      shortcuts.taken.add('Ctrl+Alt+V');
      final shell = buildShell();
      await shell.start();
      expect(shell.shortcutTaken.value, isTrue);
      await settings.update(const AppSettings(openShortcut: 'F8'));
      expect(shell.shortcutTaken.value, isFalse);
      shell.choosingShortcut(true);
      expect(shortcuts.registered, isEmpty);
      shell.choosingShortcut(false);
      expect(shortcuts.registered.keys, ['F8']);
      await shell.quit();
    });

    test('smaller limits cut the history down', () async {
      final shell = buildShell();
      await shell.start();
      ['a', 'b', 'c'].forEach(history.record);
      await settings.update(const AppSettings(maxEntries: 2));
      expect(texts(), ['c', 'b']);
      await shell.quit();
    });
  });

  group('formatting', () {
    const bold = TextFormatting(html: '<b>hello</b>');

    test('is kept and pasted back', () async {
      final shell = buildShell();
      await shell.start();
      clipboard.copyFromElsewhere('hello', formatting: bold);
      await shell.captured;
      expect(history.entries.first.formatting, bold);

      clipboard.copyFromElsewhere('something else');
      await shell.captured;
      shell.copy(history.entries.firstWhere((e) => e.text == 'hello'));
      expect(clipboard.formatting, bold);
      await shell.quit();
    });

    test('is left behind when asked, and not forgotten', () async {
      final shell = buildShell();
      await shell.start();
      clipboard.copyFromElsewhere('hello', formatting: bold);
      await shell.captured;
      shell.copy(history.entries.first, plain: true);
      await shell.captured;
      expect(clipboard.text, 'hello');
      expect(clipboard.formatting, isNull);
      expect(history.entries.first.formatting, bold);

      await settings.update(const AppSettings(pastePlain: true));
      shell.copy(history.entries.first);
      expect(clipboard.formatting, isNull);
      await shell.quit();
    });

    test('that is far too long is dropped, but not the text', () {
      history.record(
        'hello',
        formatting: TextFormatting(
          html: 'x' * (ClipboardHistory.maxFormattingLength + 1),
        ),
      );
      expect(history.entries.single.formatting, isNull);
    });

    test('is saved with the entry', () {
      history.record(
        'hello',
        formatting: const TextFormatting(rtf: r'{\rtf1}'),
      );
      final entry = history.entries.single;
      expect(ClipboardEntry.fromJson(entry.toJson()), entry);
    });
  });

  group('several entries', () {
    late AppShell shell;

    setUp(() async {
      window = FakeWindow()..canPaste = true;
      panel = PanelController(
        pointer: FakePointer(),
        window: window,
        pollInterval: const Duration(days: 1),
      );
      addTearDown(panel.dispose);
      shell = buildShell();
      await shell.start();
      ['three', 'two', 'one'].forEach(history.record);
    });
    tearDown(() => shell.quit());

    List<ClipboardEntry> firstThree() => history.entries.take(3).toList();

    test('are pasted together, a line each', () async {
      shell.copyTogether(firstThree());
      await shell.pasted;
      expect(clipboard.text, 'one\ntwo\nthree');
      expect(window.pasteCount, 1);
    });

    test('are pasted together as files when all are files', () {
      history
        ..recordFiles(['/a', '/b'])
        ..recordFiles(['/b', '/c']);
      shell.copyTogether(history.entries.take(2).toList());
      expect(clipboard.files, ['/b', '/c', '/a']);
    });

    test('with a picture among them cannot be joined', () {
      history.recordImage(path: '/p.png', width: 1, height: 1);
      expect(AppShell.canJoin(history.entries), isFalse);
      final before = clipboard.text;
      shell.copyTogether(history.entries);
      expect(clipboard.text, before);
    });

    test('are pasted one by one, one for each press', () async {
      const next = AppSettings.pasteNextShortcut;
      expect(shell.copyOneByOne(firstThree()), isTrue);
      expect(clipboard.text, 'one');
      expect(shell.waiting.value, 2);
      // Two quick presses still paste two different things, in order.
      shortcuts
        ..press(next)
        ..press(next);
      await shell.pasted;
      expect(clipboard.written, ['one', 'two', 'three']);
      expect(window.pasteCount, 1);
      expect(window.frontPasteCount, 2);
      expect(shell.waiting.value, 0);
      // The keys go back to the other apps.
      expect(shortcuts.registered.keys, isNot(contains(next)));
    });

    test('that wait can be called off', () {
      shell.copyOneByOne(firstThree());
      shell.stopWaiting();
      expect(shell.waiting.value, 0);
      expect(shortcuts.press(AppSettings.pasteNextShortcut), isFalse);
    });

    test('are not started when the keys are taken', () {
      shortcuts.taken.add(AppSettings.pasteNextShortcut);
      expect(shell.copyOneByOne(firstThree()), isFalse);
      expect(clipboard.written, isEmpty);
    });
  });

  group('words in pictures', () {
    setUp(() {
      history
        ..recordImage(path: '/v/a.png', width: 1, height: 1)
        ..recordImage(path: '/v/broken.png', width: 1, height: 1)
        ..recordImage(path: '/v/b.png', width: 1, height: 1);
      pictureText.words.addAll({'a.png': 'Invoice 48213', 'b.png': ''});
    });

    test('are found, and a search finds the picture by them', () async {
      final shell = buildShell();
      await shell.start();
      await shell.picturesRead;
      expect(history.search('invoice').single.imagePath, '/v/a.png');
      expect(history.search('picture'), hasLength(3));

      // Each is looked at once, also those with nothing to find.
      expect(pictureText.asked, ['/v/b.png', '/v/broken.png', '/v/a.png']);
      await settings.update(const AppSettings(maxEntries: 100));
      await shell.picturesRead;
      expect(pictureText.asked, hasLength(3));
      final entry = history.search('invoice').single;
      expect(ClipboardEntry.fromJson(entry.toJson()), entry);
      await shell.quit();
    });

    test('are left alone when the user says so', () async {
      await settings.update(const AppSettings(readPictures: false));
      final shell = buildShell();
      await shell.start();
      await shell.picturesRead;
      expect(pictureText.asked, isEmpty);
      await settings.update(const AppSettings());
      await shell.picturesRead;
      expect(pictureText.asked, hasLength(3));
      await shell.quit();
    });
  });
}
