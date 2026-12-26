import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/app_shell.dart';
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/history/history_store.dart';
import 'package:pastehive/src/settings/app_settings.dart';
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
  final network = MemoryNetwork();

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
    addTearDown(panel.dispose);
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

    test('clearing keeps pinned entries', () async {
      await buildShell().start();
      clipboard.copyFromElsewhere('keep me');
      await pumpEventQueue();
      history.togglePin(history.entries.first.id);

      tray.actions!.onClearHistory();

      expect(texts(), ['keep me']);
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
}
