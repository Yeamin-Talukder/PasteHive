import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Shortcuts are written the way the native library reads them: modifiers
/// and one key joined by plus signs, such as `Ctrl+Alt+V`.

/// The key names by where the key sits on the keyboard.
final Map<PhysicalKeyboardKey, String> _byPosition = {
  // Letters, digits and F-keys follow each other in the USB key numbering.
  for (var i = 0; i < 26; i++)
    PhysicalKeyboardKey(0x00070004 + i): String.fromCharCode(0x41 + i),
  for (var i = 0; i < 9; i++) PhysicalKeyboardKey(0x0007001e + i): '${i + 1}',
  PhysicalKeyboardKey.digit0: '0',
  for (var i = 0; i < 12; i++) PhysicalKeyboardKey(0x0007003a + i): 'F${i + 1}',
  PhysicalKeyboardKey.space: 'Space',
  PhysicalKeyboardKey.minus: '-',
  PhysicalKeyboardKey.equal: '=',
  PhysicalKeyboardKey.bracketLeft: '[',
  PhysicalKeyboardKey.bracketRight: ']',
  PhysicalKeyboardKey.semicolon: ';',
  PhysicalKeyboardKey.quote: "'",
  PhysicalKeyboardKey.backquote: '`',
  PhysicalKeyboardKey.comma: ',',
  PhysicalKeyboardKey.period: '.',
  PhysicalKeyboardKey.slash: '/',
};

final _letterOrDigit = RegExp(r'^[A-Z0-9]$');

/// The digit, 1 to 9, that [event]'s key stands for, or null. Goes by the
/// key's place, as some layouts only give digits with Shift.
int? digitOf(KeyEvent event) {
  final name = _byPosition[event.physicalKey];
  final digit = name == null ? null : int.tryParse(name);
  return digit == null || digit == 0 ? null : digit;
}

/// The shortcut for [event] with [modifiers] held, or null when it is not
/// one that can be used: no key but modifiers, or one that would take an
/// ordinary key away from every app.
String? acceleratorFor(KeyEvent event, Set<LogicalKeyboardKey> modifiers) {
  final position = _byPosition[event.physicalKey];
  if (position == null) return null;
  // Windows goes by what a key types and macOS by where it is. Holding
  // Option changes what a key types, so there only the place is certain.
  final typed = event.logicalKey.keyLabel.toUpperCase();
  final key =
      defaultTargetPlatform != TargetPlatform.macOS &&
          _letterOrDigit.hasMatch(typed)
      ? typed
      : position;

  bool held(LogicalKeyboardKey left, LogicalKeyboardKey right) =>
      modifiers.contains(left) || modifiers.contains(right);
  final control = held(
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
  );
  final alt = held(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight);
  final shift = held(
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
  );
  final meta = held(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight);
  final isFunctionKey = key.length > 1 && key.startsWith('F');
  if (!control && !alt && !meta && !isFunctionKey) return null;
  return [
    if (control) 'Ctrl',
    if (alt) 'Alt',
    if (shift) 'Shift',
    if (meta) 'Cmd',
    key,
  ].join('+');
}

/// [accelerator] the way this system writes shortcuts: `⌃⌥V` on a Mac,
/// `Ctrl+Alt+V` elsewhere.
String describeAccelerator(String accelerator) {
  if (defaultTargetPlatform != TargetPlatform.macOS) {
    return accelerator.replaceAll('Cmd', 'Win');
  }
  const symbols = {'Ctrl': '⌃', 'Alt': '⌥', 'Shift': '⇧', 'Cmd': '⌘'};
  return accelerator.split('+').map((part) => symbols[part] ?? part).join();
}
