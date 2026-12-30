import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'src/app.dart';
import 'src/app_shell.dart';
import 'src/diagnostics/smoke_run.dart';
import 'src/history/clipboard_history.dart';
import 'src/history/history_store.dart';
import 'src/legacy_data.dart';
import 'src/mobile/mobile_main.dart';
import 'src/history/file_vault.dart';
import 'src/history/image_vault.dart';
import 'src/platform/native_drags.dart';
import 'src/platform/native_ports.dart';
import 'src/platform/picture_text.dart';
import 'src/platform/ports.dart';
import 'src/settings/app_settings.dart';
import 'src/share/phone_share.dart';
import 'src/shelf/shelf.dart';
import 'src/shell/panel_controller.dart';
import 'src/snippets/snippets.dart';
import 'src/storage/key_keeper.dart';
import 'src/storage/vault.dart';
import 'src/sync/network.dart';
import 'src/sync/sync_ports.dart';
import 'src/sync/sync_service.dart';
import 'src/update/app_info.dart';
import 'src/update/github_feed.dart';
import 'src/update/installers.dart';
import 'src/update/running_version.dart';
import 'src/update/update_ports.dart';
import 'src/update/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A phone gets a different app around the same core: no panel, no tray,
  // and a clipboard it may only look at while on screen.
  if (Platform.isAndroid || Platform.isIOS) return runPhoneApp();

  // A self-check run shows made-up entries and leaves the real history and
  // the real clipboard alone.
  final smokePath = SmokeRun.requestedPath;
  final checking = smokePath != null;
  // A self-check says how far it got, so a launch that stalls can be traced.
  void trace(String step) {
    if (checking) stderr.writeln('[check] $step');
  }

  trace('started');

  final supportDirectory = await getApplicationSupportDirectory();
  trace('support folder: ${supportDirectory.path}');
  // Copied pictures are kept as files; a self-check keeps its made-up one
  // out of the real folder.
  final images = ImageVault(
    checking
        ? Directory(path.join(Directory.systemTemp.path, 'syncclip-check'))
        : Directory(path.join(supportDirectory.path, 'images')),
  );
  final settings = SettingsController(
    file: checking
        ? null
        : File(path.join(supportDirectory.path, 'settings.json')),
  );
  final ClipboardHistory history;
  final SnippetLibrary snippets;
  final Shelf shelf;
  var encrypted = false;
  if (checking) {
    history = await SmokeRun.demoHistory(images);
    snippets = SnippetLibrary()
      ..add(name: 'Home Address', folder: 'Personal', text: '1 Example Street')
      ..add(
        name: 'Thank You',
        text: 'Hi {{Name}},\n\nthank you for your message of {{date}}.',
      );
    shelf = await SmokeRun.demoShelf(images);
    trace('demo history ready');
  } else {
    // The app used to keep its data under another name.
    await adoptDataFromFormerName(supportDirectory);
    await settings.load();
    File inSupport(String name) => File(path.join(supportDirectory.path, name));
    final sealedHistory = inSupport('history.enc');
    final sealedSnippets = inSupport('snippets.enc');
    final sealedShelf = inSupport('shelf.enc');
    // What is copied and saved is encrypted, with the key kept where the
    // system keeps such things.
    final vault = await openVault(
      Platform.isWindows
          ? WindowsProtectedKey(inSupport('history.key'))
          : const MacKeychain(),
      [sealedHistory, sealedSnippets, sealedShelf],
    );
    encrypted = vault.key != null;
    final store = openHistoryStore(
      vault,
      plain: inSupport('history.json'),
      sealed: sealedHistory,
    );
    snippets = SnippetLibrary(
      file: await openTextFile(
        vault,
        plain: inSupport('snippets.json'),
        sealed: sealedSnippets,
      ),
      isLocked: vault.isLocked,
    );
    await snippets.load();
    shelf = Shelf(
      file: await openTextFile(
        vault,
        plain: inSupport('shelf.json'),
        sealed: sealedShelf,
      ),
      copies: FileVault(Directory(path.join(supportDirectory.path, 'shelf'))),
      isLocked: vault.isLocked,
    );
    await shelf.load();
    history = ClipboardHistory(
      store: store,
      maxUnpinnedEntries: settings.value.maxEntries,
      maxUnpinnedImages: settings.value.maxImages,
    );
    await history.load();
    // Pictures are remembered by full path; point them at this folder.
    history.relocateImages(images.directory.path);
  }

  final window = NativePanelWindow();
  final drags = NativeDrags(window);
  final shell = AppShell(
    history: history,
    panel: PanelController(pointer: const NativePointer(), window: window),
    sync: SyncService(
      discovery: UdpDiscovery(),
      transport: TcpTransport(),
      // A self-check never goes on the network: it gets blank settings.
      store: checking
          ? MemorySyncSettingsStore()
          : JsonFileSyncSettingsStore(
              File(path.join(supportDirectory.path, 'sync.json')),
            ),
      defaultDeviceName: () => Platform.localHostname,
    ),
    clipboard: const NativeClipboard(),
    tray: NativeTray(),
    settings: settings,
    drags: drags,
    pictureText: checking ? null : systemPictureText(),
    // A self-check does not take keys from the app that is running.
    shortcuts: checking ? const NoShortcuts() : NativeShortcuts(),
    onQuit: () async => exit(0),
    images: images,
    // A self-check neither sends nor keeps files.
    receivedFiles: checking
        ? null
        : FileVault(Directory(path.join(supportDirectory.path, 'files'))),
    captureAtLaunch: !checking,
  );
  shell
    ..trace = trace
    ..historyEncrypted = encrypted
    ..snippets = snippets
    ..shelf = drags.isSupported ? shelf : null
    // A self-check shows a code for an address nobody can reach but itself.
    ..sharing = PhoneShare(
      name: () {
        final chosen = shell.sync.deviceName;
        return chosen.isEmpty ? Platform.localHostname : chosen;
      },
      findAddresses: checking
          ? () async => const [(network: 'Wi-Fi', address: '127.0.0.1')]
          : systemAddresses,
    );
  shell.openLink = openLinkOnDesktop;
  shell.updates = UpdateService(
    currentVersion: await runningVersion(),
    feed: GitHubReleaseFeed(kRepository),
    installer: desktopInstaller() ?? const NoUpdateInstaller(),
    // A self-check keeps nothing and never goes on the network.
    store: checking
        ? MemoryUpdateSettingsStore()
        : JsonFileUpdateSettingsStore(
            File(path.join(supportDirectory.path, 'update.json')),
          ),
    quit: shell.quit,
  );
  // Pictures whose entries are gone (deleted, or pushed out by newer ones).
  unawaited(shell.removeUnusedImages());
  unawaited(shelf.removeUnusedCopies());

  final captureKey = checking ? GlobalKey() : null;
  runApp(ClipboardApp(shell: shell, captureKey: captureKey));
  trace('app running');
  await shell.start();
  trace('shell started: panel=${shell.panelReady} tray=${shell.trayReady}');
  if (!checking) unawaited(shell.updates?.start());

  if (smokePath != null) {
    unawaited(
      SmokeRun(
        outputPath: smokePath,
        shell: shell,
        window: window,
        drags: drags,
        captureKey: captureKey!,
      ).run(),
    );
  }
}
