import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/app.dart';
import 'package:pastehive/src/app_shell.dart';
import 'package:pastehive/src/history/clipboard_history.dart';
import 'package:pastehive/src/settings/app_settings.dart';
import 'package:pastehive/src/share/phone_share.dart';
import 'package:pastehive/src/shelf/shelf.dart';
import 'package:pastehive/src/shell/panel_controller.dart';
import 'package:pastehive/src/snippets/snippets.dart';
import 'package:pastehive/src/sync/sync_ports.dart';
import 'package:pastehive/src/sync/sync_service.dart';
import 'package:pastehive/src/ui/help_view.dart';

import '../fakes.dart';
import '../sync/memory_network.dart';

/// Finding the way around the whole panel, as the app puts it together.
void main() {
  late AppShell shell;
  late ClipboardHistory history;
  late FakeWindow window;
  late FakeTray tray;
  late SettingsController settings;

  setUp(() {
    history = historyWith(['one', 'two', 'three']);
    window = FakeWindow()..canPaste = true;
    tray = FakeTray();
    settings = SettingsController();
    final network = MemoryNetwork();
    shell =
        AppShell(
            history: history,
            panel: PanelController(
              pointer: FakePointer(),
              window: window,
              pollInterval: const Duration(days: 1),
            ),
            sync: SyncService(
              discovery: network.discovery('10.0.0.1'),
              transport: network.transport('10.0.0.1'),
              store: MemorySyncSettingsStore(),
              defaultDeviceName: () => 'Test PC',
            ),
            clipboard: FakeClipboard(),
            tray: tray,
            settings: settings,
            drags: FakeDrags(),
            onQuit: () async {},
          )
          ..shelf = Shelf()
          ..sharing = PhoneShare(
            findAddresses: () async => const [
              (network: 'Wi-Fi', address: '127.0.0.1'),
            ],
          )
          ..snippets = SnippetLibrary();
    addTearDown(shell.panel.dispose);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(shell.start);
    await tester.pumpWidget(ClipboardApp(shell: shell));
    shell.panel.open();
    await tester.pumpAndSettle();
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  Finder tab(String name) => find.bySemanticsLabel(name).hitTestable();

  testWidgets('tabs lead from one view to another', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tester.tap(tab('Shelf'));
    await tester.pumpAndSettle();
    expect(shell.page.value, PanelPage.shelf);
    await tester.tap(tab('Snippets'));
    await tester.pumpAndSettle();
    expect(shell.page.value, PanelPage.snippets);
    expect(find.text('New Snippet'), findsOneWidget);
    await tester.tap(tab('Clipboard'));
    await tester.pumpAndSettle();
    expect(shell.page.value, PanelPage.history);
    expect(
      tester.getSemantics(tab('Clipboard')).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    semantics.dispose();
  });

  testWidgets('the shelf tab counts what is on it', (tester) async {
    await open(tester);
    await tester.runAsync(() => shell.shelf!.add(text: 'a note'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Shelf, 1'), findsOneWidget);
  });

  testWidgets('keys open the views, but not from where one types', (
    tester,
  ) async {
    await open(tester);
    await chord(tester, LogicalKeyboardKey.slash);
    expect(find.byType(HelpView), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(shell.page.value, PanelPage.history);
    await chord(tester, LogicalKeyboardKey.keyD);
    expect(shell.page.value, PanelPage.shelf);
    await chord(tester, LogicalKeyboardKey.comma);
    expect(shell.page.value, PanelPage.settings);
    await tester.tap(find.text('Clipboard').hitTestable());
    await tester.pumpAndSettle();
    await chord(tester, LogicalKeyboardKey.keyO);
    expect(shell.page.value, PanelPage.snippets);
    await chord(tester, LogicalKeyboardKey.comma);
    expect(shell.page.value, PanelPage.snippets);
  });

  testWidgets('Escape leads back from every view, and typing searches again', (
    tester,
  ) async {
    await open(tester);
    for (final page in [
      PanelPage.shelf,
      PanelPage.snippets,
      PanelPage.settings,
      PanelPage.sync,
      PanelPage.help,
    ]) {
      shell.page.value = page;
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(shell.page.value, PanelPage.history, reason: page.name);
    }
    tester.testTextInput.enterText('two');
    await tester.pumpAndSettle();
    expect(find.text('1 item'), findsOneWidget);
  });

  testWidgets('clearing the history asks first', (tester) async {
    await open(tester);
    history.togglePin(history.entries.last.id);
    shell.panel.dismiss();
    await tester.pumpAndSettle();

    tray.actions!.onClearHistory();
    await tester.pumpAndSettle();
    expect(shell.panel.isOpen, isTrue);
    expect(find.textContaining('Delete all 2 entries?'), findsOneWidget);
    expect(history.entries, hasLength(3));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete all'), findsNothing);
    expect(shell.panel.isOpen, isTrue);

    tray.actions!.onClearHistory();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear History'));
    await tester.pumpAndSettle();
    expect(history.entries.single.pinned, isTrue);
    expect(find.textContaining('Delete all'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the question is gone when the panel is opened again', (
    tester,
  ) async {
    await open(tester);
    shell.askToClear();
    shell.panel.dismiss();
    await tester.pumpAndSettle();
    shell.panel.open();
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete all'), findsNothing);
    expect(history.entries, hasLength(3));
  });

  testWidgets('says when pasting is blocked, until it is allowed', (
    tester,
  ) async {
    window.pasteBlocked = true;
    await open(tester);
    expect(find.textContaining('Pasting is not allowed'), findsOneWidget);
    await tester.tap(find.text('Allow Pasting…'));
    await tester.pumpAndSettle();
    expect(window.askedToAllow, 1);
    expect(shell.panel.isOpen, isFalse);

    window.pasteBlocked = false;
    shell.panel.open();
    await tester.pumpAndSettle();
    expect(find.textContaining('Pasting is not allowed'), findsNothing);
  });

  testWidgets('an empty list says how to begin', (tester) async {
    await open(tester);
    shell.answerClear(true);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ctrl+Alt+V'), findsOneWidget);
    await tester.tap(find.text('Tips and Shortcuts'));
    await tester.pumpAndSettle();
    expect(shell.page.value, PanelPage.help);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('large text does not break the layout', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    window.pasteBlocked = true;
    await open(tester);
    for (final page in [
      PanelPage.shelf,
      PanelPage.snippets,
      PanelPage.help,
      PanelPage.settings,
    ]) {
      shell.page.value = page;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: page.name);
    }
  });

  test('says how the panel opens, as it is set', () {
    expect(
      openingHint(const AppSettings(openShortcut: '')),
      contains('top edge'),
    );
    expect(
      openingHint(const AppSettings(openShortcut: '', edge: PanelEdge.off)),
      contains('icon'),
    );
  });

  testWidgets('shares from the shelf, says so everywhere, and stops', (
    tester,
  ) async {
    await tester.runAsync(() => shell.shelf!.add(text: 'for the phone'));
    await open(tester);
    await tester.tap(find.text('Shelf'));
    await tester.pumpAndSettle();
    // A real server needs real time to start.
    await tester.runAsync(() async {
      await tester.tap(find.text('Share with a Phone'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(shell.sharing!.url, startsWith('http://127.0.0.1:'));
    expect(find.text(shell.sharing!.url!), findsOneWidget);
    expect(find.bySemanticsLabel('QR code of the text'), findsOneWidget);
    expect(find.text('Waiting for a phone…'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(shell.page.value, PanelPage.shelf);
    expect(shell.sharing!.isSharing, isTrue);
    await tester.tap(find.text('Clipboard'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sharing with a phone. Show the code'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Stop Sharing'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(shell.sharing!.isSharing, isFalse);
    expect(find.byTooltip('Sharing with a phone. Show the code'), findsNothing);
  });
}
