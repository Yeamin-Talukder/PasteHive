import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../snippets/blanks.dart';
import '../snippets/snippets.dart';
import 'panel_palette.dart';
import 'panel_surface.dart';
import 'panel_tabs.dart';
import 'panel_widgets.dart';

/// The Snippets view: texts saved under a name, to paste again and again.
///
/// Driven from the keyboard like the list: arrows move, Enter pastes, Cmd or
/// Ctrl with N makes a new one and with E changes the selected one.
class SnippetsView extends StatefulWidget {
  const SnippetsView({
    super.key,
    required this.library,
    required this.hasMaterial,
    required this.onPick,
    required this.onDone,
    this.tabs,
    this.newText,
    this.lastCopied,
    this.clock = DateTime.now,
  });

  final SnippetLibrary library;

  /// Whether something translucent is behind this widget.
  final bool hasMaterial;

  /// Pastes the text of a snippet.
  final ValueChanged<String> onPick;

  /// Goes back to the clipboard list.
  final VoidCallback onDone;

  /// The tabs of the panel, in place of a heading.
  final PanelTabsBuilder? tabs;

  /// The text copied last, for snippets that use it; null when there is none.
  final String? Function()? lastCopied;

  /// The current time, for snippets that use it.
  final DateTime Function() clock;

  /// When given, the view starts with a new snippet holding this text.
  final String? newText;

  @override
  State<SnippetsView> createState() => _SnippetsViewState();
}

class _SnippetsViewState extends State<SnippetsView> {
  static const _undoWindow = Duration(seconds: 5);

  final _search = TextEditingController();
  late final FocusNode _searchFocus = FocusNode(
    debugLabel: 'Snippet search',
    onKeyEvent: _onKey,
  );
  final _selectedKey = GlobalKey();

  int _selected = 0;
  List<Snippet> _results = const [];

  /// The snippet being written: a new one has an empty id.
  Snippet? _editing;

  /// The snippet whose blanks are being filled in, and what fills itself in.
  Snippet? _filling;
  Map<String, String> _automatic = const {};

  Snippet? _deleted;
  Timer? _undoTimer;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() => _selected = 0));
    final text = widget.newText;
    if (text != null) _editing = Snippet(id: '', name: '', text: text);
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Snippet? get _selectedSnippet =>
      _selected < _results.length ? _results[_selected] : null;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final snippet = _selectedSnippet;
    if (key == LogicalKeyboardKey.arrowDown) {
      _select(_selected + 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _select(_selected - 1);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (snippet != null) _pick(snippet);
    } else if (key == LogicalKeyboardKey.escape) {
      _search.text.isEmpty ? widget.onDone() : _search.clear();
    } else if (command && key == LogicalKeyboardKey.keyN) {
      _startNew();
    } else if (command && key == LogicalKeyboardKey.keyE) {
      if (snippet != null) _edit(snippet);
    } else if (command && key == LogicalKeyboardKey.keyZ && _deleted != null) {
      _undoDelete();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _select(int index) {
    if (_results.isEmpty) return;
    setState(() => _selected = index.clamp(0, _results.length - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedKey.currentContext;
      if (row == null) return;
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(row, alignmentPolicy: policy);
      }
    });
  }

  /// Pastes [snippet], first asking for what it leaves open.
  void _pick(Snippet snippet) {
    final template = SnippetTemplate(snippet.text);
    if (!template.hasBlanks) return widget.onPick(snippet.text);
    final automatic = SnippetTemplate.automatic(
      now: widget.clock(),
      copied: widget.lastCopied?.call(),
      use24Hours: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    if (template.questions(automatic).isEmpty) {
      return widget.onPick(template.fill(automatic, const {}));
    }
    setState(() {
      _filling = snippet;
      _automatic = automatic;
    });
  }

  void _startNew() =>
      setState(() => _editing = const Snippet(id: '', name: '', text: ''));

  void _edit(Snippet snippet) => setState(() => _editing = snippet);

  void _closeEditor() {
    setState(() => _editing = _filling = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _save(Snippet snippet) {
    if (snippet.id.isEmpty) {
      widget.library.add(
        text: snippet.text,
        name: snippet.name,
        folder: snippet.folder,
      );
    } else {
      widget.library.put(snippet);
    }
    _closeEditor();
  }

  void _delete(Snippet snippet) {
    widget.library.remove(snippet.id);
    _undoTimer?.cancel();
    _undoTimer = Timer(_undoWindow, () {
      if (mounted) setState(() => _deleted = null);
    });
    setState(() => _deleted = snippet);
  }

  void _undoDelete() {
    final snippet = _deleted;
    if (snippet == null) return;
    _undoTimer?.cancel();
    widget.library.put(snippet);
    setState(() => _deleted = null);
  }

  @override
  Widget build(BuildContext context) {
    return PanelSurface(
      hasMaterial: widget.hasMaterial,
      builder: (context, palette) => ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final editing = _editing;
          if (editing != null) {
            return _Editor(
              key: ValueKey('edit ${editing.id}'),
              snippet: editing,
              folders: widget.library.folders,
              palette: palette,
              onSave: _save,
              onCancel: _closeEditor,
            );
          }
          final filling = _filling;
          if (filling != null) {
            return _FillIn(
              key: ValueKey('fill ${filling.id}'),
              snippet: filling,
              automatic: _automatic,
              palette: palette,
              onPaste: widget.onPick,
              onCancel: _closeEditor,
            );
          }
          _results = widget.library.search(_search.text);
          if (_selected >= _results.length) _selected = 0;
          return Column(
            children: [
              widget.tabs?.call(palette) ??
                  PanelHeader(
                    'Snippets',
                    palette: palette,
                    onDone: widget.onDone,
                  ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: _Field(
                  controller: _search,
                  focusNode: _searchFocus,
                  hint: 'Search Snippets',
                  palette: palette,
                  autofocus: true,
                  keepsFocus: true,
                ),
              ),
              Expanded(
                child: _results.isEmpty
                    ? _buildEmpty(palette)
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _buildRows(palette),
                        ),
                      ),
              ),
              _buildFooter(palette),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildRows(PanelPalette palette) {
    final rows = <Widget>[];
    String? folder;
    for (final (index, snippet) in _results.indexed) {
      if (snippet.folder != folder) {
        folder = snippet.folder;
        if (folder.isNotEmpty) {
          rows.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: PanelSectionLabel(folder, palette: palette),
            ),
          );
        }
      }
      final selected = index == _selected;
      rows.add(
        _SnippetRow(
          key: selected ? _selectedKey : ValueKey(snippet.id),
          snippet: snippet,
          selected: selected,
          palette: palette,
          onHover: () {
            if (_selected != index) setState(() => _selected = index);
          },
          onPick: () => _pick(snippet),
          onEdit: () => _edit(snippet),
          onDelete: () => _delete(snippet),
        ),
      );
    }
    return rows;
  }

  Widget _buildEmpty(PanelPalette palette) {
    final searching = _search.text.trim().isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Text(
          widget.library.isLocked
              ? 'Your snippets could not be unlocked. They have been left as '
                    'they are. Reopen PasteHive to try again.'
              : searching
              ? 'No snippet matches.'
              : 'Save the texts you use often here: an address, a reply, a '
                    'command.',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.secondaryLabel),
        ),
      ),
    );
  }

  Widget _buildFooter(PanelPalette palette) {
    final deleted = _deleted;
    final problem = widget.library.saveError;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.separator)),
      ),
      child: Row(
        children: [
          PanelButton(
            label: 'New Snippet',
            icon: CupertinoIcons.plus,
            palette: palette,
            compact: true,
            onPressed: widget.library.isLocked ? null : _startNew,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                deleted != null ? 'Deleted “${deleted.title}”' : problem ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: deleted == null
                      ? palette.danger
                      : palette.secondaryLabel,
                ),
              ),
            ),
          ),
          if (deleted != null)
            PanelButton(
              label: 'Undo',
              palette: palette,
              compact: true,
              onPressed: _undoDelete,
            ),
        ],
      ),
    );
  }
}

class _SnippetRow extends StatelessWidget {
  const _SnippetRow({
    super.key,
    required this.snippet,
    required this.selected,
    required this.palette,
    required this.onHover,
    required this.onPick,
    required this.onEdit,
    required this.onDelete,
  });

  final Snippet snippet;
  final bool selected;
  final PanelPalette palette;
  final VoidCallback onHover;
  final VoidCallback onPick;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: (_) => onHover(),
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Paste ${snippet.title}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPick,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? palette.rowSelected : const Color(0x00000000),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          snippet.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        if (snippet.name.isNotEmpty)
                          Text(
                            snippet.text.trim().replaceAll(RegExp(r'\s+'), ' '),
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
                ),
                if (selected) ...[
                  PanelIconButton(
                    icon: CupertinoIcons.pencil,
                    label: 'Edit',
                    palette: palette,
                    onPressed: onEdit,
                  ),
                  PanelIconButton(
                    icon: CupertinoIcons.trash,
                    label: 'Delete',
                    palette: palette,
                    onPressed: onDelete,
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

/// The form for writing or changing a snippet.
class _Editor extends StatefulWidget {
  const _Editor({
    super.key,
    required this.snippet,
    required this.folders,
    required this.palette,
    required this.onSave,
    required this.onCancel,
  });

  final Snippet snippet;
  final List<String> folders;
  final PanelPalette palette;
  final ValueChanged<Snippet> onSave;
  final VoidCallback onCancel;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _name = TextEditingController(text: widget.snippet.name);
  late final _folder = TextEditingController(text: widget.snippet.folder);
  late final _text = TextEditingController(text: widget.snippet.text);
  final _textFocus = FocusNode(debugLabel: 'Snippet text');

  @override
  void dispose() {
    _name.dispose();
    _folder.dispose();
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  /// Puts a blank where the cursor is. With [rename] its name is selected, to
  /// type another over it.
  void _insert(String name, {bool rename = false}) {
    final text = _text.text;
    final at = _text.selection.isValid
        ? _text.selection
        : TextSelection.collapsed(offset: text.length);
    final blank = '{{$name}}';
    _text.value = TextEditingValue(
      text: text.replaceRange(at.start, at.end, blank),
      selection: rename
          ? TextSelection(
              baseOffset: at.start + 2,
              extentOffset: at.start + 2 + name.length,
            )
          : TextSelection.collapsed(offset: at.start + blank.length),
    );
    _textFocus.requestFocus();
  }

  void _save() {
    if (_text.text.trim().isEmpty) return;
    widget.onSave(
      Snippet(
        id: widget.snippet.id,
        name: _name.text.trim(),
        folder: _folder.text.trim(),
        text: _text.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
      },
      child: Column(
        children: [
          PanelHeader(
            widget.snippet.id.isEmpty ? 'New Snippet' : 'Edit Snippet',
            palette: palette,
            backLabel: 'Snippets',
            onDone: widget.onCancel,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PanelSectionLabel('Name', palette: palette),
                  _Field(
                    controller: _name,
                    hint: 'Optional',
                    palette: palette,
                    autofocus: true,
                  ),
                  const SizedBox(height: 14),
                  PanelSectionLabel('Folder', palette: palette),
                  _Field(controller: _folder, hint: 'None', palette: palette),
                  if (widget.folders.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final folder in widget.folders)
                          PanelButton(
                            label: folder,
                            palette: palette,
                            compact: true,
                            onPressed: () => _folder.text = folder,
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  PanelSectionLabel('Text', palette: palette),
                  _Field(
                    controller: _text,
                    focusNode: _textFocus,
                    hint: 'What to paste',
                    palette: palette,
                    lines: 7,
                  ),
                  const SizedBox(height: 14),
                  PanelSectionLabel('Fill In When Pasting', palette: palette),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (label, name) in const [
                        ('Ask Me…', 'Name'),
                        ('Date', SnippetTemplate.date),
                        ('Short Date', SnippetTemplate.shortDate),
                        ('Time', SnippetTemplate.time),
                        ('Last Copied Text', SnippetTemplate.clipboard),
                      ])
                        PanelButton(
                          label: label,
                          icon: CupertinoIcons.plus,
                          palette: palette,
                          compact: true,
                          onPressed: () =>
                              _insert(name, rename: name == 'Name'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Whatever stands between {{ and }} is asked for when you '
                    'paste: “Hi {{Name}}” asks for a name.',
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.secondaryLabel,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: palette.separator)),
            ),
            child: Row(
              children: [
                ListenableBuilder(
                  listenable: _text,
                  builder: (context, _) => PanelButton(
                    label: 'Save',
                    palette: palette,
                    style: PanelButtonStyle.prominent,
                    onPressed: _text.text.trim().isEmpty ? null : _save,
                  ),
                ),
                const SizedBox(width: 8),
                PanelButton(
                  label: 'Cancel',
                  palette: palette,
                  onPressed: widget.onCancel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for what a snippet leaves open, and shows what will be pasted.
class _FillIn extends StatefulWidget {
  const _FillIn({
    super.key,
    required this.snippet,
    required this.automatic,
    required this.palette,
    required this.onPaste,
    required this.onCancel,
  });

  final Snippet snippet;
  final Map<String, String> automatic;
  final PanelPalette palette;
  final ValueChanged<String> onPaste;
  final VoidCallback onCancel;

  @override
  State<_FillIn> createState() => _FillInState();
}

class _FillInState extends State<_FillIn> {
  late final _template = SnippetTemplate(widget.snippet.text);
  late final _answers = {
    for (final question in _template.questions(widget.automatic))
      question: TextEditingController(),
  };

  @override
  void dispose() {
    for (final answer in _answers.values) {
      answer.dispose();
    }
    super.dispose();
  }

  void _paste() => widget.onPaste(
    _template.fill(widget.automatic, {
      for (final MapEntry(:key, :value) in _answers.entries) key: value.text,
    }),
  );

  /// The result so far; what is still open keeps its name.
  String get _preview => _template.fill(widget.automatic, {
    for (final MapEntry(:key, :value) in _answers.entries)
      if (value.text.isNotEmpty) key: value.text,
  });

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final last = _answers.length - 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _paste,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _paste,
      },
      child: Column(
        children: [
          PanelHeader(
            'Fill In',
            palette: palette,
            backLabel: 'Snippets',
            onDone: widget.onCancel,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, MapEntry(key: question, value: answer))
                      in _answers.entries.indexed) ...[
                    PanelSectionLabel(question, palette: palette),
                    _Field(
                      controller: answer,
                      hint: question,
                      palette: palette,
                      autofocus: index == 0,
                      // Enter goes to the next blank, and after the last one
                      // it pastes.
                      action: index < last
                          ? TextInputAction.next
                          : TextInputAction.done,
                      onSubmitted: index < last ? null : _paste,
                    ),
                    const SizedBox(height: 14),
                  ],
                  PanelSectionLabel('Preview', palette: palette),
                  PanelCard(
                    palette: palette,
                    child: ListenableBuilder(
                      listenable: Listenable.merge(_answers.values),
                      builder: (context, _) => Text(_preview),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: palette.separator)),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                PanelButton(
                  label: 'Paste',
                  palette: palette,
                  style: PanelButtonStyle.prominent,
                  onPressed: _paste,
                ),
                // For a text that has such braces of its own.
                PanelButton(
                  label: 'Paste As Written',
                  palette: palette,
                  onPressed: () => widget.onPaste(widget.snippet.text),
                ),
                PanelButton(
                  label: 'Cancel',
                  palette: palette,
                  onPressed: widget.onCancel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.palette,
    this.focusNode,
    this.autofocus = false,
    this.lines = 1,
    this.keepsFocus = false,
    this.action,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final PanelPalette palette;
  final FocusNode? focusNode;
  final bool autofocus;
  final int lines;

  /// Whether it keeps the keyboard when something else is clicked.
  final bool keepsFocus;

  /// What Enter does, where the field does not take it as a new line.
  final TextInputAction? action;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.controlFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          onTapOutside: keepsFocus ? (_) {} : null,
          textInputAction: action,
          onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
          minLines: lines,
          maxLines: lines,
          style: TextStyle(fontSize: 13, height: 1.3, color: palette.label),
          cursorColor: palette.accent,
          cursorWidth: 1.5,
          decoration: InputDecoration.collapsed(
            hintText: hint,
            hintStyle: TextStyle(
              fontSize: 13,
              height: 1.3,
              color: palette.secondaryLabel,
            ),
          ),
        ),
      ),
    );
  }
}
