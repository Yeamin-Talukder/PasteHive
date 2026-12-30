import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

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
    this.onShare,
    this.sharing = 0,
    this.onShowSharing,
  });

  final Shelf shelf;

  /// Whether something is being held over the panel right now.
  final ValueListenable<bool> dropping;

  /// Whether something translucent is behind this widget.
  final bool hasMaterial;

  /// Starts dragging these out of the panel. Returns false when it cannot.
  final bool Function(List<ShelfItem> items) onDragOut;

  /// Pastes these into the app the user was working in.
  final ValueChanged<List<ShelfItem>> onPick;

  /// Lets a phone open these in its browser; null where that is not offered.
  final ValueChanged<List<ShelfItem>>? onShare;

  /// How many things are being shared now, and how to get to them.
  final int sharing;
  final VoidCallback? onShowSharing;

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

  /// What is ticked, by id, and the row a range of ticks starts from.
  final Set<String> _marked = {};
  int _anchor = 0;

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

  List<ShelfItem> get _markedItems => [
    for (final item in _items)
      if (_marked.contains(item.id)) item,
  ];

  void _toggle(int index) => setState(() {
    final id = _items[index].id;
    if (!_marked.remove(id)) _marked.add(id);
    _anchor = _selected = index;
  });

  /// Ticks everything from the last row touched to this one.
  void _markTo(int index) => setState(() {
    final from = math.min(_anchor, _items.length - 1);
    for (var i = math.min(from, index); i <= math.max(from, index); i++) {
      _marked.add(_items[i].id);
    }
    _selected = index;
  });

  void _markAll() => setState(() {
    _marked.addAll([for (final item in _items) item.id]);
  });

  void _click(int index) {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed) {
      _markTo(index);
    } else if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        // Once something is ticked, a click goes on ticking.
        _marked.isNotEmpty) {
      _toggle(index);
    } else {
      _pick([_items[index]]);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final item = _selected < _items.length ? _items[_selected] : null;
    final marked = _markedItems;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final next = _selected + (key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (keyboard.isShiftPressed && _items.isNotEmpty) {
        if (_marked.isEmpty) _anchor = _selected;
        _markTo(next.clamp(0, _items.length - 1));
      }
      _select(next);
    } else if (key == LogicalKeyboardKey.space) {
      if (item != null) _toggle(_selected);
    } else if (command && key == LogicalKeyboardKey.keyA) {
      _markAll();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (marked.isNotEmpty) {
        _pick(marked);
      } else if (item != null) {
        _pick([item]);
      }
    } else if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (marked.isNotEmpty) {
        _remove(marked);
      } else if (item != null) {
        _remove([item]);
      }
    } else if (key == LogicalKeyboardKey.escape && marked.isNotEmpty) {
      setState(_marked.clear);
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

  void _pick(List<ShelfItem> items) {
    final there = _together(items);
    if (there.isNotEmpty) widget.onPick(there);
  }

  void _remove(List<ShelfItem> items) {
    _offerUndo(
      items.length == 1
          ? 'Took “${items.single.title}” off the shelf'
          : 'Took ${items.length} off the shelf',
    );
    widget.shelf.removeAll({for (final item in items) item.id});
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

  List<ShelfItem> _present(List<ShelfItem> items) => [
    for (final item in items)
      if (!widget.shelf.isMissing(item)) item,
  ];

  /// What dragging or pasting [items] takes along. Files and texts cannot be
  /// dropped in one go, so with both among them it is the files.
  List<ShelfItem> _together(List<ShelfItem> items) {
    final there = _present(items);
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
            final ids = {for (final item in _items) item.id};
            _marked.removeWhere((id) => !ids.contains(id));
            final dropping = widget.dropping.value;
            return Column(
              children: [
                widget.tabs?.call(palette) ??
                    PanelHeader(
                      'Shelf',
                      palette: palette,
                      onDone: widget.onDone,
                    ),
                if (widget.sharing > 0 && widget.onShowSharing != null)
                  _buildSharing(palette),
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
      marked: _marked.contains(item.id),
      palette: palette,
      onHover: () {
        if (_selected != index) setState(() => _selected = index);
      },
      onPick: () => _click(index),
      onToggle: () => _toggle(index),
      onDragOut: () {
        // A ticked row takes the others along.
        final along = _together(
          _marked.contains(item.id) ? _markedItems : [item],
        );
        return along.isNotEmpty && widget.onDragOut(along);
      },
      onRemove: () => _remove([item]),
    );
  }

  /// Says that files are being shared, with a way to the code.
  Widget _buildSharing(PanelPalette palette) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
    child: Row(
      children: [
        Icon(CupertinoIcons.device_phone_portrait, color: palette.accent),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            widget.sharing == 1
                ? 'Sharing one item with a phone'
                : 'Sharing ${widget.sharing} items with a phone',
            style: TextStyle(fontSize: 12, color: palette.secondaryLabel),
          ),
        ),
        PanelButton(
          label: 'Show Code',
          palette: palette,
          compact: true,
          onPressed: widget.onShowSharing,
        ),
      ],
    ),
  );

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
    final marked = _markedItems;
    final chosen = marked.isEmpty ? _items : marked;
    final together = _together(chosen);
    final present = _present(chosen);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.separator)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (undoable || problem != null || _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        undoable
                            ? _takenOff
                            : problem ??
                                  (marked.isEmpty
                                      ? 'Tick the ones you want, or use all '
                                            'of them'
                                      : '${marked.length} of ${_items.length} '
                                            'selected'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: undoable || problem == null
                              ? palette.secondaryLabel
                              : palette.danger,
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
                  else if (marked.length < _items.length)
                    PanelButton(
                      label: 'Select All',
                      palette: palette,
                      compact: true,
                      onPressed: _markAll,
                    )
                  else
                    PanelButton(
                      label: 'Select None',
                      palette: palette,
                      compact: true,
                      onPressed: () => setState(_marked.clear),
                    ),
                ],
              ),
            ),
          if (_items.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (widget.onShare != null)
                  PanelButton(
                    label: 'Share with a Phone',
                    icon: CupertinoIcons.qrcode,
                    palette: palette,
                    style: PanelButtonStyle.prominent,
                    compact: true,
                    onPressed: present.isEmpty
                        ? null
                        : () => widget.onShare!(present),
                  ),
                if (together.length > 1)
                  _DragHandle(
                    onDragOut: () => widget.onDragOut(together),
                    child: _AllHandle(
                      label: together.length == _items.length
                          ? 'Drag All ${together.length}'
                          : together.first.file == null
                          ? 'Drag ${together.length}'
                          : 'Drag ${together.length} Files',
                      palette: palette,
                    ),
                  ),
                PanelButton(
                  label: marked.isEmpty ? 'Clear Shelf' : 'Take Off',
                  palette: palette,
                  compact: true,
                  onPressed: marked.isEmpty ? _clear : () => _remove(marked),
                ),
              ],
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
    required this.marked,
    required this.palette,
    required this.onHover,
    required this.onPick,
    required this.onToggle,
    required this.onDragOut,
    required this.onRemove,
  });

  final ShelfItem item;
  final bool missing;
  final bool selected;
  final bool marked;
  final PanelPalette palette;
  final VoidCallback onHover;
  final VoidCallback onPick;
  final VoidCallback onToggle;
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
        padding: const EdgeInsets.only(right: 8),
        decoration: BoxDecoration(
          color: selected ? palette.rowSelected : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            _Tick(
              title: item.title,
              marked: marked,
              palette: palette,
              onTap: onToggle,
            ),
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

/// The circle in front of a row that selects it.
class _Tick extends StatelessWidget {
  const _Tick({
    required this.title,
    required this.marked,
    required this.palette,
    required this.onTap,
  });

  final String title;
  final bool marked;
  final PanelPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: marked,
      label: 'Select $title',
      onTap: onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: double.infinity,
            child: Icon(
              marked
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.circle,
              size: 19,
              color: marked ? palette.accent : palette.secondaryLabel,
            ),
          ),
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
