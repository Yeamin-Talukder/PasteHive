import 'package:nativeapi/nativeapi.dart' as na;

import 'native_ports.dart';
import 'ports.dart';

/// Dragging between the panel's window and other apps.
class NativeDrags implements DragPort {
  NativeDrags(this._panel);

  final NativePanelWindow _panel;
  na.DropTarget? _target;
  na.DragSource? _source;
  void Function()? _onEnded;
  bool _accepting = true;

  @override
  bool get isSupported =>
      na.DropTarget.isSupported() && na.DragSource.isSupported();

  /// Whether the window takes drops right now, for diagnostics.
  bool get isActive => _target?.isActive ?? false;

  @override
  set accepting(bool value) {
    _accepting = value;
    _target?.dropOperation = _operation;
  }

  // Only ever a copy: what is dragged here stays where it was.
  na.DragOperation get _operation =>
      _accepting ? na.DragOperation.copy : na.DragOperation.none;

  @override
  void Function() watchDrops({
    required void Function() onEntered,
    required void Function() onLeft,
    required void Function(List<String> files, String? text) onDropped,
  }) {
    final window = _panel.window;
    final target = window == null ? null : na.DropTarget.create(window);
    if (target == null) return () {};
    _target = target..dropOperation = _operation;
    final listener = target.addListener((event) {
      switch (event) {
        case na.DropTargetEnteredEvent():
          onEntered();
        case na.DropTargetExitedEvent():
          onLeft();
        case na.DropTargetDroppedEvent(:final filePaths, :final text):
          onDropped(filePaths, text);
        case na.DropTargetMovedEvent():
          break;
      }
    });
    return () {
      _target = null;
      target
        ..removeListener(listener)
        ..dispose();
    };
  }

  @override
  bool dragOut({
    List<String> files = const [],
    String? text,
    required void Function() onEnded,
  }) {
    final window = _panel.window;
    if (window == null) return false;
    var source = _source;
    if (source == null) {
      source = _source = na.DragSource.create();
      if (source == null) return false;
      source.addListener((event) {
        if (event is! na.DragSourceEndedEvent) return;
        final ended = _onEnded;
        _onEnded = null;
        ended?.call();
      });
    }
    source
      ..filePaths = files
      ..text = text
      ..dragOperation = na.DragOperation.copy;
    if (!source.startDragging(window)) return false;
    _onEnded = onEnded;
    return true;
  }
}
