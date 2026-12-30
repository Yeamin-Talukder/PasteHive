import 'package:flutter/cupertino.dart';

import '../app_shell.dart' show PanelPage;
import 'panel_palette.dart';
import 'panel_surface.dart';

/// Builds the tabs in the colours of the view they stand on.
typedef PanelTabsBuilder = Widget Function(PanelPalette palette);

/// The top of the panel's main views: a tab for each of them, and buttons
/// for help and the settings.
class PanelTabs extends StatelessWidget {
  const PanelTabs({
    super.key,
    required this.palette,
    required this.current,
    required this.onOpen,
    this.shelfCount,
    this.isSharing = false,
    this.hasSnippets = false,
    this.hasSettings = false,
    this.updateAvailable = false,
  });

  final PanelPalette palette;
  final PanelPage current;
  final ValueChanged<PanelPage> onOpen;

  /// How many things are on the shelf; null when there is no shelf.
  final int? shelfCount;

  /// Whether files are being shared, which should not go unnoticed.
  final bool isSharing;
  final bool hasSnippets;
  final bool hasSettings;

  /// Marks the settings button, as that is where the update is.
  final bool updateAvailable;

  @override
  Widget build(BuildContext context) {
    final shelfCount = this.shelfCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 9),
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              // Large text makes them smaller rather than cutting one off.
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.rowHover,
                  borderRadius: BorderRadius.circular(17),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Row(
                    children: [
                      _tab(PanelPage.history, 'Clipboard'),
                      if (shelfCount != null)
                        _tab(PanelPage.shelf, 'Shelf', count: shelfCount),
                      if (hasSnippets) _tab(PanelPage.snippets, 'Snippets'),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (isSharing)
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.accent,
                shape: BoxShape.circle,
              ),
              child: IconTheme(
                data: const IconThemeData(color: Color(0xFFFFFFFF)),
                child: PanelIconButton(
                  icon: CupertinoIcons.qrcode,
                  label: 'Sharing with a phone. Show the code',
                  palette: palette,
                  onPressed: () => onOpen(PanelPage.share),
                ),
              ),
            ),
          PanelIconButton(
            icon: CupertinoIcons.question_circle,
            label: 'Tips and Shortcuts',
            palette: palette,
            onPressed: () => onOpen(PanelPage.help),
          ),
          if (hasSettings)
            Stack(
              clipBehavior: Clip.none,
              children: [
                PanelIconButton(
                  icon: CupertinoIcons.gear,
                  label: updateAvailable
                      ? 'Settings (update available)'
                      : 'Settings',
                  palette: palette,
                  onPressed: () => onOpen(PanelPage.settings),
                ),
                if (updateAvailable)
                  Positioned(
                    top: 3,
                    right: 3,
                    child: IgnorePointer(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: palette.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _tab(PanelPage page, String label, {int count = 0}) => _Tab(
    label: label,
    count: count,
    selected: page == current,
    palette: palette,
    onTap: () => onOpen(page),
  );
}

class _Tab extends StatefulWidget {
  const _Tab({
    required this.label,
    required this.count,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final PanelPalette palette;
  final VoidCallback onTap;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final selected = widget.selected;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: widget.count > 0
          ? '${widget.label}, ${widget.count}'
          : widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: selected ? null : widget.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 28),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: selected
                  ? palette.chipSelected
                  : _hovered
                  ? palette.rowHover
                  : null,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Row(
              children: [
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? palette.label : palette.secondaryLabel,
                  ),
                ),
                if (widget.count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    constraints: const BoxConstraints(minWidth: 17),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '${widget.count}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFFFFFFF),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
