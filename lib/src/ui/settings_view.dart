import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../history/clipboard_history.dart';
import '../settings/accelerator.dart';
import '../settings/app_settings.dart';
import 'panel_palette.dart';
import 'panel_surface.dart';
import 'panel_widgets.dart';

/// The Settings view: how the panel opens and what the history keeps.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.settings,
    required this.history,
    required this.hasMaterial,
    required this.onDone,
    this.shortcutTaken = false,
    this.onRecordingShortcut,
    this.encrypted = false,
    this.canReadPictures = false,
    this.onClearHistory,
    this.version = '',
    this.updateAvailable = false,
    this.onOpenAbout,
  });

  final SettingsController settings;
  final ClipboardHistory history;

  /// Whether something translucent is behind this widget.
  final bool hasMaterial;

  /// Goes back to the clipboard list.
  final VoidCallback onDone;

  /// Whether the chosen shortcut could not be had.
  final bool shortcutTaken;

  /// Told when the view starts and stops listening for a new shortcut, so
  /// the current one can be let go of meanwhile. Null where the system has
  /// no such shortcuts, which leaves them out.
  final ValueChanged<bool>? onRecordingShortcut;

  /// Whether the saved history is encrypted.
  final bool encrypted;

  /// Whether this system can find the words in pictures.
  final bool canReadPictures;

  /// Asks whether to clear the history; null leaves the button out.
  final VoidCallback? onClearHistory;

  /// The version running, whether a newer one is waiting, and what opens
  /// About; null leaves that out.
  final String version;
  final bool updateAvailable;
  final VoidCallback? onOpenAbout;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late final FocusNode _focus = FocusNode(
    debugLabel: 'Settings',
    onKeyEvent: _onKey,
  );
  bool _recording = false;

  /// New limits that would delete entries, waiting for the user's word.
  AppSettings? _pending;

  AppSettings get _now => widget.settings.value;

  @override
  void dispose() {
    if (_recording) widget.onRecordingShortcut?.call(false);
    _focus.dispose();
    super.dispose();
  }

  void _setRecording(bool recording) {
    if (_recording == recording) return;
    setState(() => _recording = recording);
    widget.onRecordingShortcut?.call(recording);
    _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final escape = event.logicalKey == LogicalKeyboardKey.escape;
    if (!_recording) {
      if (!escape) return KeyEventResult.ignored;
      widget.onDone();
      return KeyEventResult.handled;
    }
    if (escape) {
      _setRecording(false);
      return KeyEventResult.handled;
    }
    final keys = acceleratorFor(
      event,
      HardwareKeyboard.instance.logicalKeysPressed,
    );
    if (keys != null && keys != AppSettings.pasteNextShortcut) {
      widget.settings.update(_now.copyWith(openShortcut: keys));
      _setRecording(false);
    }
    return KeyEventResult.handled;
  }

  int _wouldDelete(AppSettings next) => widget.history.countBeyond(
    entries: next.maxEntries,
    images: next.maxImages,
    age: next.maxAge,
  );

  void _changeLimits(AppSettings next) {
    if (_wouldDelete(next) > 0) {
      setState(() => _pending = next);
      return;
    }
    setState(() => _pending = null);
    widget.settings.update(next);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      child: PanelSurface(
        hasMaterial: widget.hasMaterial,
        builder: (context, palette) => ListenableBuilder(
          listenable: Listenable.merge([widget.settings, widget.history]),
          builder: (context, _) => Column(
            children: [
              PanelHeader('Settings', palette: palette, onDone: widget.onDone),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PanelSectionLabel('Opening', palette: palette),
                      _buildOpening(palette),
                      const SizedBox(height: 22),
                      PanelSectionLabel('History', palette: palette),
                      _buildHistory(palette),
                      const SizedBox(height: 22),
                      PanelSectionLabel('Pasting', palette: palette),
                      _buildPasting(palette),
                      if (widget.onOpenAbout != null) ...[
                        const SizedBox(height: 22),
                        _buildAbout(palette),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOpening(PanelPalette palette) {
    return PanelCard(
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelChoice<PanelEdge>(
            title: 'Screen Edge',
            detail: _now.edge == PanelEdge.off
                ? 'The panel does not open by itself. The tray icon always '
                      'opens it.'
                : 'Push the pointer against the middle of this edge.',
            palette: palette,
            options: {for (final edge in PanelEdge.values) edge: edge.label},
            value: _now.edge,
            onChanged: (edge) =>
                widget.settings.update(_now.copyWith(edge: edge)),
          ),
          if (widget.onRecordingShortcut != null) ...[
            PanelDivider(palette: palette),
            _buildShortcut(palette),
          ],
        ],
      ),
    );
  }

  Widget _buildShortcut(PanelPalette palette) {
    final keys = _now.openShortcut;
    final taken = widget.shortcutTaken && !_recording && keys.isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Shortcut'),
              Semantics(
                liveRegion: true,
                child: Text(
                  _recording
                      ? 'Press the new keys, or Escape to keep the old ones.'
                      : taken
                      ? 'Not working: something else uses these keys.'
                      : 'Opens and closes the panel from any app.',
                  style: TextStyle(
                    fontSize: 11,
                    color: taken ? palette.danger : palette.secondaryLabel,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        PanelButton(
          label: _recording
              ? 'Press Keys…'
              : keys.isEmpty
              ? 'Set Shortcut'
              : describeAccelerator(keys),
          palette: palette,
          style: _recording
              ? PanelButtonStyle.prominent
              : PanelButtonStyle.plain,
          onPressed: () => _setRecording(!_recording),
        ),
        if (keys.isNotEmpty && !_recording)
          PanelIconButton(
            icon: CupertinoIcons.xmark_circle,
            label: 'Remove Shortcut',
            palette: palette,
            onPressed: () =>
                widget.settings.update(_now.copyWith(openShortcut: '')),
          ),
      ],
    );
  }

  Widget _buildAbout(PanelPalette palette) {
    return PanelCard(
      palette: palette,
      emphasized: widget.updateAvailable,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PasteHive ${widget.version}'.trim()),
                Text(
                  widget.updateAvailable
                      ? 'A newer version is ready.'
                      : 'Version, updates and links.',
                  style: TextStyle(fontSize: 11, color: palette.secondaryLabel),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          PanelButton(
            label: widget.updateAvailable ? 'See Update' : 'About',
            palette: palette,
            style: widget.updateAvailable
                ? PanelButtonStyle.prominent
                : PanelButtonStyle.plain,
            onPressed: widget.onOpenAbout,
          ),
        ],
      ),
    );
  }

  Widget _buildPasting(PanelPalette palette) {
    return PanelCard(
      palette: palette,
      child: PanelSwitchRow(
        title: 'Always Paste as Plain Text',
        detail:
            'Leaves out fonts, colors and links. For a single entry, hold '
            'Shift while choosing it.',
        palette: palette,
        value: _now.pastePlain,
        onChanged: (plain) =>
            widget.settings.update(_now.copyWith(pastePlain: plain)),
      ),
    );
  }

  /// [counts] as choices, with the one in force added if it is not there.
  static Map<int, String> _counts(List<int> counts, int current) => {
    for (final count in {...counts, current}.toList()..sort()) count: '$count',
  };

  Widget _buildHistory(PanelPalette palette) {
    final shown = _pending ?? _now;
    final pending = _pending;
    final deletes = pending == null ? 0 : _wouldDelete(pending);
    return PanelCard(
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelChoice<int>(
            title: 'Entries to Keep',
            detail: 'Pinned ones are kept as well, and do not count.',
            palette: palette,
            options: _counts(const [50, 100, 200, 500, 1000], shown.maxEntries),
            value: shown.maxEntries,
            onChanged: (count) =>
                _changeLimits(shown.copyWith(maxEntries: count)),
          ),
          PanelDivider(palette: palette),
          PanelChoice<int>(
            title: 'Pictures Among Them',
            palette: palette,
            options: _counts(const [10, 20, 40, 100, 200], shown.maxImages),
            value: shown.maxImages,
            onChanged: (count) =>
                _changeLimits(shown.copyWith(maxImages: count)),
          ),
          PanelDivider(palette: palette),
          PanelChoice<int>(
            title: 'Delete Automatically',
            detail: 'On this device only. Pinned entries stay.',
            palette: palette,
            options: {
              0: 'Never',
              1: 'After a Day',
              7: 'A Week',
              30: '30 Days',
              90: '90 Days',
              if (!const [0, 1, 7, 30, 90].contains(shown.keepDays))
                shown.keepDays: '${shown.keepDays} Days',
            },
            value: shown.keepDays,
            onChanged: (days) => _changeLimits(shown.copyWith(keepDays: days)),
          ),
          if (pending != null) ...[
            PanelDivider(palette: palette),
            Semantics(
              liveRegion: true,
              child: Text(
                deletes == 1
                    ? 'This deletes 1 entry now. It cannot be undone.'
                    : 'This deletes $deletes entries now. It cannot be undone.',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                PanelButton(
                  label: 'Delete and Apply',
                  palette: palette,
                  style: PanelButtonStyle.destructive,
                  onPressed: () {
                    setState(() => _pending = null);
                    widget.settings.update(pending);
                  },
                ),
                const SizedBox(width: 8),
                PanelButton(
                  label: 'Cancel',
                  palette: palette,
                  onPressed: () => setState(() => _pending = null),
                ),
              ],
            ),
          ],
          if (widget.canReadPictures) ...[
            PanelDivider(palette: palette),
            PanelSwitchRow(
              title: 'Find Words in Pictures',
              detail:
                  'So that a search finds a picture by the text in it. The '
                  'pictures are read on this device.',
              palette: palette,
              value: _now.readPictures,
              onChanged: (read) =>
                  widget.settings.update(_now.copyWith(readPictures: read)),
            ),
          ],
          if (widget.onClearHistory != null) ...[
            PanelDivider(palette: palette),
            Row(
              children: [
                const Expanded(child: Text('Delete Everything Not Pinned')),
                const SizedBox(width: 10),
                PanelButton(
                  label: 'Clear History…',
                  palette: palette,
                  style: PanelButtonStyle.destructive,
                  onPressed:
                      widget.history.entries.any((entry) => !entry.pinned)
                      ? widget.onClearHistory
                      : null,
                ),
              ],
            ),
          ],
          PanelDivider(palette: palette),
          Row(
            children: [
              Icon(
                widget.history.isLocked || !widget.encrypted
                    ? CupertinoIcons.lock_open
                    : CupertinoIcons.lock_fill,
                size: 13,
                color: palette.secondaryLabel,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.history.isLocked
                      ? 'The saved history could not be unlocked. It has been '
                            'left as it is, and what you copy now is not saved. '
                            'Reopen PasteHive to try again.'
                      : widget.encrypted
                      ? 'The saved text is encrypted. Pictures and received '
                            'files are not.'
                      : 'The saved history is not encrypted on this device.',
                  style: TextStyle(fontSize: 11, color: palette.secondaryLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
