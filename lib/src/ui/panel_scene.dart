import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../app_shell.dart' show PanelPage;
import '../update/update_service.dart';
import 'about_view.dart';
import '../history/clipboard_entry.dart';
import '../history/clipboard_history.dart';
import '../platform/ports.dart';
import '../shell/panel_controller.dart';
import '../sync/sync_service.dart';
import 'clipboard_panel.dart';
import 'help_view.dart';
import 'panel_palette.dart';
import 'panel_tabs.dart';
import 'share_view.dart';
import 'shelf_view.dart';
import '../settings/app_settings.dart';
import '../share/phone_share.dart';
import '../shelf/shelf.dart';
import 'glass_shell.dart';
import '../snippets/snippets.dart';
import 'snippets_view.dart';
import 'sync_settings_view.dart';

/// Makes the picture of the screen behind the panel into frosted glass.
typedef BackdropPreparer = Future<ui.Image?> Function(
  BackdropCapture capture,
  double pixelRatio,
);

/// Builds one of the panel's views. [hasMaterial] says whether something
/// translucent is behind it, and [onDone] goes back to the list.
typedef PageBuilder = Widget Function(bool hasMaterial, VoidCallback onDone);

/// Plays the panel's entrance and exit, and switches between its views.
///
/// One spring drives everything that moves when the panel opens: the glass
/// growing out of the top edge (or, where the system draws the panel, the
/// window sliding down) and the content settling in inside it. When the exit
/// has finished the controller is told, and only then does the window leave
/// the screen.
class PanelScene extends StatefulWidget {
  const PanelScene({
    super.key,
    required this.controller,
    required this.history,
    required this.onCopy,
    this.onCopyPlain,
    this.onCopyText,
    this.snippets,
    this.onCopyTogether,
    this.onCopyOneByOne,
    this.waiting,
    this.onStopWaiting,
    this.sync,
    this.page,
    this.onSendHistory,
    this.updates,
    this.onOpenLink,
    this.buildSettings,
    this.settings,
    this.clearing,
    this.onAnswerClear,
    this.shelf,
    this.dropping,
    this.onDragOut,
    this.onCopyFromShelf,
    this.sharing,
    this.onShare,
    this.prepareBackdrop = _blur,
    this.clock = DateTime.now,
  });

  final PanelController controller;
  final ClipboardHistory history;
  final ValueChanged<ClipboardEntry> onCopy;

  /// See [ClipboardPanel] for these.
  final ValueChanged<ClipboardEntry>? onCopyPlain;
  final ValueChanged<String>? onCopyText;
  final ValueChanged<List<ClipboardEntry>>? onCopyTogether;
  final bool Function(List<ClipboardEntry>)? onCopyOneByOne;
  final ValueListenable<int>? waiting;
  final VoidCallback? onStopWaiting;

  /// Sync, when the app has it; without it the panel is the list alone.
  final SyncService? sync;

  /// Which view is showing. Needed together with [sync].
  final ValueNotifier<PanelPage>? page;

  /// Sends this device's history to the connected devices.
  final VoidCallback? onSendHistory;

  /// The app's updates, when it has them; with it the panel offers About.
  final UpdateService? updates;

  /// Opens a web address in the browser.
  final ValueChanged<String>? onOpenLink;

  /// Texts saved for using again; null leaves the Snippets view out. Needs
  /// [onCopyText].
  final SnippetLibrary? snippets;

  /// Things put down to be dragged elsewhere; null leaves the Shelf out. The
  /// next three belong to it; see [ShelfView].
  final Shelf? shelf;
  final ValueListenable<bool>? dropping;
  final bool Function(List<ShelfItem>)? onDragOut;
  final ValueChanged<List<ShelfItem>>? onCopyFromShelf;

  /// Sharing with a phone, and what starts it; null leaves it out.
  final PhoneShare? sharing;
  final ValueChanged<List<ShelfItem>>? onShare;

  /// What the user has chosen, for the help to go by.
  final SettingsController? settings;

  /// Whether to ask if the history may be cleared, and who gets the answer.
  final ValueListenable<bool>? clearing;
  final ValueChanged<bool>? onAnswerClear;

  /// The Settings view; null leaves it, and the button for it, out.
  final PageBuilder? buildSettings;

  /// Replaceable so tests need not wait for real image work.
  final BackdropPreparer prepareBackdrop;

  final DateTime Function() clock;

  static Future<ui.Image?> _blur(BackdropCapture capture, double pixelRatio) {
    return blurBackdrop(capture, devicePixelRatio: pixelRatio);
  }

  @override
  State<PanelScene> createState() => _PanelSceneState();
}

class _PanelSceneState extends State<PanelScene>
    with SingleTickerProviderStateMixin {
  // Lively but controlled: it overshoots its resting place by a couple of
  // percent and settles in about a third of a second.
  static const _openSpring = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 30,
  );
  static const _closeDuration = Duration(milliseconds: 190);

  // Unbounded, so the spring's overshoot past 1 is not cut off.
  late final AnimationController _reveal = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  bool _reduceMotion = false;
  ui.Image? _backdrop;
  BackdropCapture? _preparedFrom;
  int _visit = 0;

  /// The text the Snippets view opens a new snippet with, if any.
  String? _newSnippet;

  /// Whether this app draws the panel's glass (as opposed to the system).
  bool get _drawsChrome => widget.controller.chromeInsets != EdgeInsets.zero;

  @override
  void initState() {
    super.initState();
    _reveal
      ..addListener(_pushProgress)
      ..addStatusListener(_onStatus);
    widget.controller.addListener(_sync);
    widget.page?.addListener(_freeKeyboard);
  }

  // The view being left is still there while it fades out. It has to let go
  // of the keyboard at once, or the new one would not get it.
  void _freeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(PanelScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
    if (oldWidget.page != widget.page) {
      oldWidget.page?.removeListener(_freeKeyboard);
      widget.page?.addListener(_freeKeyboard);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    widget.page?.removeListener(_freeKeyboard);
    _reveal.dispose();
    _backdrop?.dispose();
    super.dispose();
  }

  void _sync() {
    final controller = widget.controller;
    // A new visit resets the search field and the selection.
    setState(() {});

    if (!controller.isOpen) {
      _close();
      return;
    }
    if (controller.openCount == _visit) {
      // Reopened before it had finished closing: turn around.
      _open();
      return;
    }
    _visit = controller.openCount;
    final capture = _drawsChrome ? controller.backdrop : null;
    if (capture == null) {
      _preparedFrom = null;
      _setBackdrop(null);
      _open();
    } else if (identical(capture, _preparedFrom) && _backdrop != null) {
      // The same picture as last time (a reopen mid-close): already glass.
      _open();
    } else {
      _preparedFrom = capture;
      unawaited(_openOver(capture, _visit));
    }
  }

  // The glass is drawn over a blurred picture of the screen. Preparing it
  // takes a few milliseconds, during which the window is up but empty; the
  // entrance starts once it is ready, so the first frame is already glass.
  Future<void> _openOver(BackdropCapture capture, int visit) async {
    ui.Image? image;
    try {
      image = await widget.prepareBackdrop(
        capture,
        MediaQuery.devicePixelRatioOf(context),
      );
    } on Object catch (error) {
      debugPrint('Could not prepare the backdrop: $error');
    }
    if (!mounted || visit != _visit) {
      image?.dispose();
      return;
    }
    _setBackdrop(image);
    if (widget.controller.isOpen) _open();
  }

  void _setBackdrop(ui.Image? image) {
    final previous = _backdrop;
    if (identical(previous, image)) return;
    setState(() => _backdrop = image);
    previous?.dispose();
  }

  void _open() {
    if (_reduceMotion) {
      // No travel and no stagger: the panel is simply there.
      _reveal.value = 1;
      return;
    }
    _reveal.animateWith(SpringSimulation(_openSpring, _reveal.value, 1, 0));
  }

  void _close() {
    if (_reduceMotion || _reveal.value <= 0) {
      _reveal.value = 0;
      widget.controller.didFinishDismiss();
      return;
    }
    _reveal.animateBack(0, duration: _closeDuration, curve: Curves.easeInCubic);
  }

  void _pushProgress() {
    widget.controller.setRevealProgress(_reveal.value);
  }

  void _onStatus(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.completed:
        // A spring stops within a hair of its target; land exactly on it.
        _reveal.value = 1;
      case AnimationStatus.dismissed:
        widget.controller.didFinishDismiss();
      case AnimationStatus.forward || AnimationStatus.reverse:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildPages();
    if (!_drawsChrome) return content;
    return GlassShell(
      reveal: _reveal,
      insets: widget.controller.chromeInsets,
      backdrop: _backdrop,
      onTapOutside: widget.controller.dismiss,
      child: content,
    );
  }

  /// Whether something translucent is behind the content: the system's
  /// material, or the blurred picture this app draws.
  bool get _hasMaterial =>
      _drawsChrome ? _backdrop != null : widget.controller.hasMaterial;

  Widget _buildPages() {
    final sync = widget.sync;
    final page = widget.page;
    if (sync == null || page == null) return _buildList(null, null);
    final updates = widget.updates;

    return ListenableBuilder(
      listenable: Listenable.merge([
        sync,
        page,
        updates,
        widget.waiting,
        widget.shelf,
        widget.sharing,
        widget.clearing,
        widget.settings,
      ]),
      builder: (context, _) => _withShortcuts(
        AnimatedSwitcher(
          duration: _reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: switch (page.value) {
            PanelPage.history => KeyedSubtree(
              key: const ValueKey(PanelPage.history),
              child: _buildList(
                syncSummaryOf(sync),
                () => page.value = PanelPage.sync,
              ),
            ),
            PanelPage.sync => SyncSettingsView(
              key: const ValueKey(PanelPage.sync),
              sync: sync,
              hasMaterial: _hasMaterial,
              onSendHistory: widget.onSendHistory,
              onDone: () => page.value = PanelPage.history,
            ),
            PanelPage.about when updates != null => AboutView(
              key: const ValueKey(PanelPage.about),
              updates: updates,
              hasMaterial: _hasMaterial,
              onOpenLink: widget.onOpenLink ?? (_) {},
              onDone: () => page.value = PanelPage.history,
            ),
            PanelPage.settings when widget.buildSettings != null =>
              KeyedSubtree(
                key: const ValueKey(PanelPage.settings),
                child: widget.buildSettings!(
                  _hasMaterial,
                  () => page.value = PanelPage.history,
                ),
              ),
            PanelPage.snippets when _hasSnippets => SnippetsView(
              key: const ValueKey(PanelPage.snippets),
              library: widget.snippets!,
              hasMaterial: _hasMaterial,
              tabs: _tabsFor(PanelPage.snippets),
              newText: _newSnippet,
              lastCopied: _lastCopiedText,
              clock: widget.clock,
              onPick: widget.onCopyText!,
              onDone: () => page.value = PanelPage.history,
            ),
            PanelPage.shelf when widget.shelf != null => ShelfView(
              key: const ValueKey(PanelPage.shelf),
              shelf: widget.shelf!,
              dropping: widget.dropping!,
              hasMaterial: _hasMaterial,
              tabs: _tabsFor(PanelPage.shelf),
              onDragOut: widget.onDragOut!,
              onPick: widget.onCopyFromShelf!,
              onShare: widget.sharing == null ? null : widget.onShare,
              sharing: widget.sharing?.count ?? 0,
              onShowSharing: () => page.value = PanelPage.share,
              onDone: () => page.value = PanelPage.history,
            ),
            PanelPage.share when widget.sharing != null => ShareView(
              key: const ValueKey(PanelPage.share),
              sharing: widget.sharing!,
              hasMaterial: _hasMaterial,
              onDone: () => page.value = PanelPage.shelf,
            ),
            PanelPage.help => HelpView(
              key: const ValueKey(PanelPage.help),
              settings: _settings,
              hasShelf: widget.shelf != null,
              hasMaterial: _hasMaterial,
              onDone: () => page.value = PanelPage.history,
            ),
            // Not available here; the list has no button for it either.
            PanelPage.about ||
            PanelPage.settings ||
            PanelPage.snippets ||
            PanelPage.share ||
            PanelPage.shelf => const SizedBox.shrink(),
          },
        ),
      ),
    );
  }

  AppSettings get _settings => widget.settings?.value ?? const AppSettings();

  void _show(PanelPage page) {
    if (page == PanelPage.snippets) return _openSnippets();
    widget.page!.value = page;
  }

  PanelTabsBuilder _tabsFor(PanelPage current) =>
      (PanelPalette palette) => PanelTabs(
        palette: palette,
        current: current,
        onOpen: _show,
        shelfCount: widget.shelf?.items.length,
        isSharing: widget.sharing?.isSharing ?? false,
        hasSnippets: _hasSnippets,
        hasSettings: widget.buildSettings != null,
        updateAvailable: widget.updates?.hasUpdate ?? false,
      );

  /// The keys that go from one view to another. They are left out of the
  /// views that are typed in, where leaving would lose what was typed.
  Widget _withShortcuts(Widget child) {
    final page = widget.page!.value;
    final targets = {
      if (widget.shelf != null) LogicalKeyboardKey.keyD: PanelPage.shelf,
      if (_hasSnippets) LogicalKeyboardKey.keyO: PanelPage.snippets,
      if (widget.buildSettings != null)
        LogicalKeyboardKey.comma: PanelPage.settings,
      LogicalKeyboardKey.slash: PanelPage.help,
    };
    return CallbackShortcuts(
      bindings: {
        if (page == PanelPage.history ||
            page == PanelPage.shelf ||
            page == PanelPage.help)
          for (final MapEntry(key: key, value: target) in targets.entries) ...{
            SingleActivator(key, meta: true): () => _show(target),
            SingleActivator(key, control: true): () => _show(target),
          },
      },
      child: child,
    );
  }

  String? _lastCopiedText() {
    ClipboardEntry? newest;
    for (final entry in widget.history.entries) {
      if (entry.kind == EntryKind.image || entry.kind == EntryKind.files) {
        continue;
      }
      // Pinned entries come first, however old they are.
      if (newest == null || entry.copiedAt.isAfter(newest.copiedAt)) {
        newest = entry;
      }
    }
    return newest?.text;
  }

  bool get _hasSnippets => widget.snippets != null && widget.onCopyText != null;

  void _openSnippets([String? newText]) {
    _newSnippet = newText;
    widget.page!.value = PanelPage.snippets;
  }

  Widget _buildList(SyncSummary? summary, VoidCallback? onOpenSync) {
    final page = widget.page;
    return ClipboardPanel(
      history: widget.history,
      reveal: _reveal,
      visit: widget.controller.openCount,
      hasMaterial: _hasMaterial,
      onCopy: widget.onCopy,
      onDismiss: widget.controller.dismiss,
      onCopyPlain: widget.onCopyPlain,
      onCopyText: widget.onCopyText,
      onSaveSnippet: page == null || !_hasSnippets ? null : _openSnippets,
      onOpenSnippets: page == null || !_hasSnippets ? null : _openSnippets,
      onOpenShelf: page == null || widget.shelf == null
          ? null
          : () => page.value = PanelPage.shelf,
      tabs: page == null ? null : _tabsFor(PanelPage.history),
      openingHint: widget.settings == null ? null : openingHint(_settings),
      onOpenHelp: page == null ? null : () => _show(PanelPage.help),
      confirmClear: widget.clearing?.value ?? false
          ? widget.history.entries.where((entry) => !entry.pinned).length
          : null,
      onAnswerClear: widget.onAnswerClear,
      onAllowPasting: widget.controller.pasteBlocked
          ? widget.controller.askToAllowPasting
          : null,
      onCopyTogether: widget.onCopyTogether,
      onCopyOneByOne: widget.onCopyOneByOne,
      waiting: widget.waiting?.value ?? 0,
      onStopWaiting: widget.onStopWaiting,
      sync: summary,
      onOpenSync: onOpenSync,
      pastesOnSelect:
          widget.controller.canPaste && !widget.controller.pasteBlocked,
      clock: widget.clock,
    );
  }
}

/// The state of sync in a word or two, for the panel's footer.
SyncSummary syncSummaryOf(SyncService sync) {
  if (!sync.enabled) return const SyncSummary(label: 'Sync Off');
  if (sync.error != null) return const SyncSummary(label: 'Sync Problem');
  final peers = sync.peers;
  return switch (peers.length) {
    0 => SyncSummary(label: sync.hasKey ? 'Searching…' : 'Sync On'),
    1 => SyncSummary(label: peers.single.name, connected: true),
    final count => SyncSummary(label: '$count Devices', connected: true),
  };
}
