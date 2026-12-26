/// The few macOS calls the panel needs that nothing else offers: checking
/// for the Accessibility permission and typing Cmd+V into the app in front.
///
/// Only ever call these on macOS.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'objc.dart';

final _services = DynamicLibrary.open(
  '/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices',
);
final _coreFoundation = DynamicLibrary.open(
  '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
);

final _isProcessTrusted = _services
    .lookupFunction<Uint8 Function(), int Function()>('AXIsProcessTrusted');
final _isProcessTrustedWithOptions = _services
    .lookupFunction<Uint8 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'AXIsProcessTrustedWithOptions',
    );
final _createDictionary = _coreFoundation
    .lookupFunction<
      Pointer<Void> Function(
        Pointer<Void>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        Long,
        Pointer<Void>,
        Pointer<Void>,
      ),
      Pointer<Void> Function(
        Pointer<Void>,
        Pointer<Pointer<Void>>,
        Pointer<Pointer<Void>>,
        int,
        Pointer<Void>,
        Pointer<Void>,
      )
    >('CFDictionaryCreate');
final _createKeyboardEvent = _services
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>, Uint16, Bool),
      Pointer<Void> Function(Pointer<Void>, int, bool)
    >('CGEventCreateKeyboardEvent');
final _setFlags = _services
    .lookupFunction<
      Void Function(Pointer<Void>, Uint64),
      void Function(Pointer<Void>, int)
    >('CGEventSetFlags');
final _post = _services
    .lookupFunction<
      Void Function(Uint32, Pointer<Void>),
      void Function(int, Pointer<Void>)
    >('CGEventPost');
final _release = _coreFoundation
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CFRelease',
    );

/// Whether the user has allowed this app to control the computer, under
/// Privacy & Security > Accessibility. Without it macOS drops the key events
/// [sendPasteKeys] sends.
bool canSendKeys() => _isProcessTrusted() != 0;

/// Checks as [canSendKeys] does and, when the answer is no and [prompt] is
/// true, has macOS ask the user. Asking is also what puts this app in the
/// Accessibility list, so that there is a switch to turn on.
bool requestSendKeys({bool prompt = true}) {
  final key = calloc<Pointer<Void>>();
  final value = calloc<Pointer<Void>>();
  try {
    key.value = _services
        .lookup<Pointer<Void>>('kAXTrustedCheckOptionPrompt')
        .value;
    value.value = _coreFoundation
        .lookup<Pointer<Void>>(prompt ? 'kCFBooleanTrue' : 'kCFBooleanFalse')
        .value;
    final options = _createDictionary(
      nullptr,
      key,
      value,
      1,
      _coreFoundation.lookup<Void>('kCFTypeDictionaryKeyCallBacks').cast(),
      _coreFoundation.lookup<Void>('kCFTypeDictionaryValueCallBacks').cast(),
    );
    if (options == nullptr) return canSendKeys();
    final trusted = _isProcessTrustedWithOptions(options) != 0;
    _release(options);
    return trusted;
  } finally {
    calloc
      ..free(key)
      ..free(value);
  }
}

/// Opens System Settings at the Accessibility list, where the user can
/// allow this app.
Future<void> openAccessibilitySettings() async {
  await Process.run('open', const [
    'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility',
  ]);
}

/// Types Cmd+V into whatever app has the keyboard, which pastes the
/// clipboard there. Returns false, sending nothing, without the
/// Accessibility permission.
bool sendPasteKeys() {
  if (!canSendKeys()) return false;
  const keyV = 9;
  const commandFlag = 0x100000;
  // Events posted here go in where the keyboard's own would.
  const hidEventTap = 0;
  for (final down in const [true, false]) {
    final event = _createKeyboardEvent(nullptr, keyV, down);
    if (event == nullptr) return false;
    _setFlags(event, commandFlag);
    _post(hidEventTap, event);
    _release(event);
  }
  return true;
}

final _flagsState = _services
    .lookupFunction<Uint64 Function(Int32), int Function(int)>(
      'CGEventSourceFlagsState',
    );

/// Whether the user is holding Shift, Control, Option or Command.
bool modifiersHeld() {
  const hardwareState = 1;
  const anyModifier = 0x20000 | 0x40000 | 0x80000 | 0x100000;
  return _flagsState(hardwareState) & anyModifier != 0;
}

const _rtfType = 'public.rtf';

// The clipboard, or a named one that tests can use without touching it.
Id _pasteboard(String? name) {
  final kind = classNamed('NSPasteboard');
  return name == null
      ? kind.call0('generalPasteboard')
      : kind.call1('pasteboardWithName:', nsString(name));
}

/// The formatted text on the clipboard as RTF, which is all that apps such
/// as TextEdit and Notes offer besides plain text. Null when there is none.
///
/// RTF is ASCII apart from the odd stray byte; each byte is one character.
String? readRtf({String? pasteboard}) => withPool(() {
  final bytes = dartBytes(
    _pasteboard(pasteboard).call1('dataForType:', nsString(_rtfType)),
  );
  return bytes == null || bytes.isEmpty ? null : latin1.decode(bytes);
});

/// Adds [rtf] to what this app has just put on the clipboard, as another
/// form of the same thing.
bool addRtf(String rtf, {String? pasteboard}) => withPool(() {
  final board = _pasteboard(pasteboard);
  final type = nsString(_rtfType);
  board.call2(
    'addTypes:owner:',
    classNamed('NSArray').call1('arrayWithObject:', type),
    nullptr,
  );
  return board.call2ForBool(
    'setData:forType:',
    nsData(latin1.encode(rtf)),
    type,
  );
});
