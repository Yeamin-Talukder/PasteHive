import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../settings/accelerator.dart';
import '../settings/app_settings.dart';
import 'panel_palette.dart';
import 'panel_surface.dart';
import 'panel_widgets.dart';

/// How the panel can be opened right now, in a sentence.
String openingHint(AppSettings settings) {
  final keys = settings.openShortcut.isEmpty
      ? null
      : 'press ${describeAccelerator(settings.openShortcut)}';
  final edge = settings.edge == PanelEdge.off
      ? null
      : 'push the pointer against the middle of the '
            '${settings.edge.label.toLowerCase()} edge of the screen';
  final ways = [?keys, ?edge];
  if (ways.isEmpty) return 'To open this panel, use the PasteHive icon.';
  return 'To open this panel, ${ways.join(', or ')}.';
}

/// The Tips and Shortcuts view.
class HelpView extends StatelessWidget {
  const HelpView({
    super.key,
    required this.settings,
    required this.hasMaterial,
    required this.onDone,
    this.hasShelf = false,
  });

  final AppSettings settings;

  /// Whether something translucent is behind this widget.
  final bool hasMaterial;

  /// Goes back to the clipboard list.
  final VoidCallback onDone;
  final bool hasShelf;

  @override
  Widget build(BuildContext context) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    // As the keys are labelled on each platform's keyboards.
    String command(String key) => mac ? '⌘$key' : 'Ctrl+$key';
    final enter = mac ? 'return' : 'Enter';
    final shift = mac ? '⇧ ' : 'Shift+';
    final open = settings.openShortcut;

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyUpEvent ||
            event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        onDone();
        return KeyEventResult.handled;
      },
      child: PanelSurface(
        hasMaterial: hasMaterial,
        builder: (context, palette) => Column(
          children: [
            PanelHeader('Tips and Shortcuts', palette: palette, onDone: onDone),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ..._section(palette, 'The Basics', [
                      ('Copy anything in any app. It shows up here.', null),
                      (openingHint(settings), null),
                      (
                        'Click an entry to paste it where you were typing.',
                        null,
                      ),
                    ]),
                    ..._section(palette, 'Finding', [
                      ('Search', 'just type'),
                      ('Move through the list', '↑ ↓'),
                      ('Next filter', mac ? 'tab' : 'Tab'),
                      (
                        'Preview, change text, QR code',
                        mac ? 'space' : 'Space',
                      ),
                    ]),
                    ..._section(palette, 'Pasting', [
                      ('Paste the selected entry', enter),
                      ('Paste without fonts and colors', '$shift$enter'),
                      ('Paste one of the first nine', command('1–9')),
                      (
                        'Mark several to paste them together',
                        mac ? '⌘ click' : 'Ctrl+click',
                      ),
                    ]),
                    ..._section(palette, 'Keeping', [
                      ('Pin, so that it is never deleted', command('P')),
                      ('Save as a snippet', command('S')),
                      ('Delete', mac ? '⌦' : 'Delete'),
                      ('Undo a delete', command('Z')),
                    ]),
                    ..._section(palette, 'Snippets That Fill In', [
                      (
                        'Write “Hi {{Name}}” in a snippet, and pasting it asks '
                            'for the name. {{date}}, {{time}} and '
                            '{{clipboard}} fill themselves in.',
                        null,
                      ),
                    ]),
                    if (hasShelf)
                      ..._section(palette, 'The Shelf', [
                        (
                          settings.edge == PanelEdge.off
                              ? 'Open the panel, then drag files or text onto '
                                    'it. Drag them out again wherever you need '
                                    'them.'
                              : 'Drag files or text to the '
                                    '${settings.edge.label.toLowerCase()} edge '
                                    'of the screen and drop them here. Drag '
                                    'them out again wherever you need them.',
                          null,
                        ),
                        ('Select several', mac ? '⌘ click' : 'Ctrl+click'),
                        ('Select all', command('A')),
                        (
                          'Share with a Phone shows a code. Scan it with the '
                              'camera, and the files open in its browser.',
                          null,
                        ),
                      ]),
                    ..._section(palette, 'Getting Around', [
                      if (open.isNotEmpty)
                        ('Open or close the panel', describeAccelerator(open)),
                      if (hasShelf) ('Shelf', command('D')),
                      ('Snippets', command('O')),
                      ('Settings', command(',')),
                      ('This page', command('/')),
                      ('Go back, or close', mac ? 'esc' : 'Esc'),
                    ], last: true),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<Widget> _section(
    PanelPalette palette,
    String title,
    List<(String, String?)> rows, {
    bool last = false,
  }) => [
    PanelSectionLabel(title, palette: palette),
    PanelCard(
      palette: palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, (what, keys)) in rows.indexed) ...[
            if (index > 0) PanelDivider(palette: palette, space: 7),
            Row(
              children: [
                Expanded(child: Text(what)),
                if (keys != null) ...[
                  const SizedBox(width: 10),
                  _Keys(keys, palette: palette),
                ],
              ],
            ),
          ],
        ],
      ),
    ),
    if (!last) const SizedBox(height: 18),
  ];
}

/// Keys, drawn as a key cap.
class _Keys extends StatelessWidget {
  const _Keys(this.keys, {required this.palette});

  final String keys;
  final PanelPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: palette.controlFill,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.separator),
      ),
      child: Text(
        keys,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
    );
  }
}
