import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'ui/panel_scene.dart';
import 'ui/settings_view.dart';

/// The app's one window: the clipboard panel.
class ClipboardApp extends StatelessWidget {
  const ClipboardApp({super.key, required this.shell, this.captureKey});

  final AppShell shell;

  /// When given, everything drawn is wrapped in a [RepaintBoundary] with
  /// this key, so the self-check can save a picture of it.
  final GlobalKey? captureKey;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PasteHive',
      debugShowCheckedModeBanner: false,
      // Light or dark follows the system; there is no switch of our own.
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      builder: captureKey == null
          ? null
          : (context, child) => RepaintBoundary(key: captureKey, child: child),
      home: PanelScene(
        controller: shell.panel,
        history: shell.history,
        onCopy: shell.copy,
        onCopyPlain: (entry) => shell.copy(entry, plain: true),
        onCopyText: shell.copyText,
        snippets: shell.snippets,
        onCopyTogether: shell.copyTogether,
        onCopyOneByOne: shell.shortcuts.isSupported && shell.panel.canPaste
            ? shell.copyOneByOne
            : null,
        waiting: shell.waiting,
        onStopWaiting: shell.stopWaiting,
        sync: shell.sync,
        page: shell.page,
        onSendHistory: shell.shareHistory,
        updates: shell.updates,
        onOpenLink: shell.openLink,
        settings: shell.settings,
        clearing: shell.clearing,
        onAnswerClear: shell.answerClear,
        shelf: shell.shelf,
        dropping: shell.dropping,
        onDragOut: shell.dragOut,
        onCopyFromShelf: shell.copyFromShelf,
        sharing: shell.sharing,
        onShare: shell.shareWithPhone,
        buildSettings: shell.settings == null ? null : _buildSettings,
      ),
    );
  }

  Widget _buildSettings(bool hasMaterial, VoidCallback onDone) {
    return ValueListenableBuilder(
      valueListenable: shell.shortcutTaken,
      builder: (context, taken, _) => SettingsView(
        settings: shell.settings!,
        history: shell.history,
        hasMaterial: hasMaterial,
        onDone: onDone,
        shortcutTaken: taken,
        onRecordingShortcut: shell.shortcuts.isSupported
            ? shell.choosingShortcut
            : null,
        encrypted: shell.historyEncrypted,
        canReadPictures: shell.pictureText != null,
        onClearHistory: shell.askToClear,
        version: '${shell.updates?.currentVersion ?? ''}',
        updateAvailable: shell.updates?.hasUpdate ?? false,
        onOpenAbout: shell.updates == null
            ? null
            : () => shell.page.value = PanelPage.about,
      ),
    );
  }

  static ThemeData _theme(Brightness brightness) {
    return ThemeData(
      brightness: brightness,
      useMaterial3: true,
      // Nothing paints behind the panel, so the window's material shows.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      tooltipTheme: const TooltipThemeData(
        textStyle: TextStyle(fontSize: 11, color: Colors.white),
      ),
    );
  }
}
