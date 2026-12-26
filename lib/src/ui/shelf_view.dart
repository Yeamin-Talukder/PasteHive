import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../history/clipboard_entry.dart' show pathStyleOf;
import '../shelf/shelf.dart';
import 'panel_palette.dart';
import 'panel_surface.dart';
import 'panel_tabs.dart';
import 'panel_widgets.dart';

/// The Shelf: files and texts dragged onto the panel, to drag somewhere else
/// or to paste.
class ShelfView extends StatefulWidget {
  const ShelfView({
    super.key,
    required this.shelf,
    required this.dropping,
    required this.hasMaterial,
    required this.onDragOut,
    required this.onPick,
    required this.onDone,
    this.tabs,
  });

  final Shelf shelf;

  /// Whether something is being held over the panel right now.
  final ValueListenable<bool> dropping;

  /// Whether something translucent is behind this widget.
  final bool hasMaterial;

  /// Starts dragging these out of the panel. Returns false when it cannot.
  final bool Function(List<ShelfItem> items) onDragOut;

  /// Pastes an item into the app the user was working in.
  final ValueChanged<ShelfItem> onPick;

  /// Goes back to the clipboard list.
  final VoidCallback onDone;

  /// The tabs of the panel, in place of a heading.
  final PanelTabsBuilder? tabs;

  @override
  State<ShelfView> createState() => _ShelfViewState();
}

class _ShelfViewState extends State<ShelfView> {
  static const _undoWindow = Duration(seconds: 5);
  static const _rowExtent = 52.0;

  final _scroll = ScrollController();
  int _selected = 0;

  /// The shelf as it was before something was taken off, to undo that.
  List<ShelfItem>? _before;
  String _takenOff = '';
  Timer? _undoTimer;

  @override
  void initState() {
    super.initState();
    unawaited(widget.shelf.refresh());
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  List<ShelfItem> get _items => widget.shelf.items;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final item = _selected < _items.length ? _items[_selected] : null;
    if (key == LogicalKeyboardKey.arrowDown) {
      _select(_selected + 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _select(_selected - 1);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (item != null) _pick(item);
    } else if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (item != null) _remove(item);
    } else if (key == LogicalKeyboardKey.escape) {
      widget.onDone();
    } else if (command && key == LogicalKeyboardKey.keyZ && _before != null) {
      _undo();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _select(int index) {
    if (_items.isEmpty) return;
    setState(() => _selected = index.clamp(0, _items.length - 1));
    if (!_scroll.hasClients) return;
    final top = _selected * _rowExtent;
    final position = _scroll.position;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (top + _rowExtent >
        position.pixels + position.viewportDimension) {
      _scroll.jumpTo(top + _rowExtent - position.viewportDimension);
    }
  }

  void _pick(ShelfItem item) {
    if (!widget.shelf.isMissing(item)) widget.onPick(item);
  }

  void _remove(ShelfItem item) {
    _offerUndo('Took “${item.title}” off the shelf');
    widget.shelf.remove(item.id);
  }

  void _clear() {
    _offerUndo('Cleared the shelf');
    widget.shelf.clear();
  }

  void _offerUndo(String what) {
    _undoTimer?.cancel();
    _undoTimer = Timer(_undoWindow, () {
      if (mounted) setState(() => _before = null);
    });
    setState(() {
      _before = _items;
      _takenOff = what;
    });
  }

  void _undo() {
    final before = _before;
    if (before == null) return;
    _undoTimer?.cancel();
    widget.shelf.restore(before);
    setState(() => _before = null);
  }

  /// What dragging everything takes along. Files and texts cannot be dropped
  /// in one go, so with both on the shelf it is the files.
  List<ShelfItem> get _together {
    final there = [
      for (final item in _items)
        if (!widget.shelf.isMissing(item)) item,
    ];
    final files = [
      for (final item in there)
        if (item.file != null) item,
    ];
    return files.isEmpty ? there : files;
  }

  @override
  Widget build(BuildContext context) {
    return PanelSurface(
      hasMaterial: widget.hasMaterial,
      builder: (context, palette) => Focus(
        autofocus: true,
        debugLabel: 'Shelf',
        onKeyEvent: _onKey,
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.shelf, widget.dropping]),
          builder: (context, _) {
            if (_selected >= _items.length) _selected = 0;
            final dropping = widget.dropping.value;
            return Column(
              children: [
                widget.tabs?.call(palette) ??
                    PanelHeader(
                      'Shelf',
                      palette: palette,
                      onDone: widget.onDone,
                    ),
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    decoration: BoxDecoration(
                      color: dropping ? palette.rowSelected : null,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        width: 2,
                        color: dropping
                            ? palette.accent
                            : _items.isEmpty
                            ? palette.separator
                            : const Color(0x00000000),
                      ),
                    ),
                    child: _items.isEmpty
                        ? _buildEmpty(palette, dropping)
                        : ListView.builder(
                            controller: _scroll,
                            itemExtent: _rowExtent,
                            itemCount: _items.length,
                            itemBuilder: (context, index) =>
                                _buildRow(palette, index),
                          ),
                  ),
                ),
                _buildFooter(palette),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildRow(PanelPalette palette, int index) {
    final item = _items[index];
    final missing = widget.shelf.isMissing(item);
    return _ShelfRow(
      key: ValueKey(item.id),
      item: item,
      missing: missing,
      selected: index == _selected,
      palette: palette,
      onHover: () {
        if (_selected != index) setState(() => _selected = index);
      },
      onPick: () => _pick(item),
      onDragOut: () => !missing && widget.onDragOut([item]),
      onRemove: () => _remove(item),
    );
  }

  Widget _buildEmpty(PanelPalette palette, bool dropping) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.tray_arrow_down,
              size: 34,
              color: dropping ? palette.accent : palette.tertiaryLabel,
            ),
            const SizedBox(height: 12),
            Text(
              widget.shelf.isLocked
                  ? 'Your shelf could not be unlocked. What you put here now '
                        'is forgotten when PasteHive quits.'
                  : dropping
                  ? 'Let go to put it here.'
                  : 'Drag files or text here, then drag them out wherever you '
                        'need them. Files stay where they are.',
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.secondaryLabel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(PanelPalette palette) {
    final undoable = _before != null;
    final problem = widget.shelf.problem;
    final together = _together;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.separator)),
      ),
      child: Row(
        children: [
          if (together.length > 1) ...[
            _DragHandle(
              onDragOut: () => widget.onDragOut(together),
              child: _AllHandle(
                label: together.length == _items.length
                    ? 'Drag All ${together.length}'
                    : 'Drag ${together.length} Files',
                palette: palette,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                undoable ? _takenOff : problem ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: undoable ? palette.secondaryLabel : palette.danger,
                ),
              ),
            ),
          ),
          if (undoable)
            PanelButton(
              label: 'Undo',
              palette: palette,
              compact: true,
              onPressed: _undo,
            )
          else if (_items.isNotEmpty)
            PanelButton(
              label: 'Clear Shelf',
              palette: palette,
              compact: true,
              onPressed: _clear,
            ),
        ],
      ),
    );
  }
}

/// Starts a drag out of the window once the mouse has moved a little with
/// its button down; a click with a small wobble stays a click.
class _DragHandle extends StatefulWidget {
  const _DragHandle({required this.onDragOut, required this.child, this.onTap});

  /// Returns whether the drag started.
  final bool Function() onDragOut;
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_DragHandle> createState() => _DragHandleState();
}

class _DragHandleState extends State<_DragHandle> {
  static const _threshold = 6.0;

  Offset? _pressedAt;
  bool _dragged = false;

  void _onMove(PointerMoveEvent event) {
    final from = _pressedAt;
    if (from == null || (event.position - from).distance < _threshold) return;
    _pressedAt = null;
    _dragged = widget.onDragOut();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        _dragged = false;
        _pressedAt = event.buttons == kPrimaryButton ? event.position : null;
      },
      onPointerMove: _onMove,
      onPointerUp: (_) => _pressedAt = null,
      onPointerCancel: (_) => _pressedAt = null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The button is reported as let go when a drag ends, too.
        onTap: widget.onTap == null
            ? null
            : () {
                if (!_dragged) widget.onTap!();
              },
        child: widget.child,
      ),
    );
  }
}

class _AllHandle extends StatelessWidget {
  const _AllHandle({required this.label, required this.palette});

  final String label;
  final PanelPalette palette;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Drag this to take them along together',
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: palette.controlFill,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.hand_draw, size: 13, color: palette.label),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontSize: 11.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    super.key,
    required this.item,
    required this.missing,
    required this.selected,
    required this.palette,
    required this.onHover,
    required this.onPick,
    required this.onDragOut,
    required this.onRemove,
  });

  final ShelfItem item;
  final bool missing;
  final bool selected;
  final PanelPalette palette;
  final VoidCallback onHover;
  final VoidCallback onPick;
  final bool Function() onDragOut;
  final VoidCallback onRemove;

  String get _detail {
    final file = item.file;
    if (file == null) return 'Text';
    if (missing) return 'No longer there';
    final style = pathStyleOf(file);
    final folder = style.basename(style.dirname(file));
    return folder.isEmpty ? 'File' : 'in $folder';
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: missing ? MouseCursor.defer : SystemMouseCursors.grab,
      onHover: (_) => onHover(),
      child: Container(
        padding: const EdgeInsets.only(left: 8, right: 8),
        decoration: BoxDecoration(
          color: selected ? palette.rowSelected : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                enabled: !missing,
                selected: selected,
                label: missing
                    ? '${item.title}, no longer there'
                    : 'Paste ${item.title}',
                child: _DragHandle(
                  onDragOut: onDragOut,
                  onTap: onPick,
                  child: ExcludeSemantics(
                    child: Opacity(
                      opacity: missing ? 0.5 : 1,
                      child: Row(
                        children: [
                          _Tile(item: item, missing: missing, palette: palette),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  _detail,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.secondaryLabel,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (selected)
              PanelIconButton(
                icon: CupertinoIcons.xmark_circle,
                label: 'Take off the Shelf',
                palette: palette,
                onPressed: onRemove,
              ),
          ],
        ),
      ),
    );
  }
}

/// A small picture of the file, or a symbol for what it is.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.item,
    required this.missing,
    required this.palette,
  });

  static final _picture = RegExp(
    r'\.(png|jpe?g|gif|webp|bmp)$',
    caseSensitive: false,
  );

  final ShelfItem item;
  final bool missing;
  final PanelPalette palette;

  @override
  Widget build(BuildContext context) {
    final file = item.file;
    final symbol = Icon(
      file == null
          ? CupertinoIcons.text_alignleft
          : missing
          ? CupertinoIcons.question
          : CupertinoIcons.doc,
      size: 17,
      color: file == null ? palette.secondaryLabel : palette.fileTint,
    );
    return Container(
      width: 34,
      height: 34,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.controlFill,
        borderRadius: BorderRadius.circular(9),
      ),
      child: file == null || missing || !_picture.hasMatch(file)
          ? symbol
          : Image.file(
              File(file),
              width: 34,
              height: 34,
              cacheWidth: 102,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => symbol,
            ),
    );
  }
}
