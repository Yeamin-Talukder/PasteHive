/// Just enough of the Objective-C runtime to call a few macOS classes.
///
/// Only ever use this on macOS. Usable from any isolate.
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef Id = Pointer<Void>;

final _runtime = DynamicLibrary.open('/usr/lib/libobjc.A.dylib');
// Brings in Foundation and AppKit, whose classes are looked up by name.
final _appKit = DynamicLibrary.open(
  '/System/Library/Frameworks/AppKit.framework/AppKit',
);

final _getClass = _runtime
    .lookupFunction<Id Function(Pointer<Utf8>), Id Function(Pointer<Utf8>)>(
      'objc_getClass',
    );
final _registerName = _runtime
    .lookupFunction<Id Function(Pointer<Utf8>), Id Function(Pointer<Utf8>)>(
      'sel_registerName',
    );
final _pushPool = _runtime.lookupFunction<Id Function(), Id Function()>(
  'objc_autoreleasePoolPush',
);
final _popPool = _runtime.lookupFunction<Void Function(Id), void Function(Id)>(
  'objc_autoreleasePoolPop',
);

// One entry point, called with whatever signature the method has.
final _sendAddress = _runtime.lookup<Void>('objc_msgSend');
final _send0 = _sendAddress
    .cast<NativeFunction<Id Function(Id, Id)>>()
    .asFunction<Id Function(Id, Id)>();
final _send1 = _sendAddress
    .cast<NativeFunction<Id Function(Id, Id, Id)>>()
    .asFunction<Id Function(Id, Id, Id)>();
final _send2 = _sendAddress
    .cast<NativeFunction<Id Function(Id, Id, Id, Id)>>()
    .asFunction<Id Function(Id, Id, Id, Id)>();
final _sendInt = _sendAddress
    .cast<NativeFunction<Id Function(Id, Id, Long)>>()
    .asFunction<Id Function(Id, Id, int)>();
final _sendBytes = _sendAddress
    .cast<NativeFunction<Id Function(Id, Id, Pointer<Uint8>, Long)>>()
    .asFunction<Id Function(Id, Id, Pointer<Uint8>, int)>();
final _sendForInt = _sendAddress
    .cast<NativeFunction<Long Function(Id, Id)>>()
    .asFunction<int Function(Id, Id)>();
final _sendForBool = _sendAddress
    .cast<NativeFunction<Bool Function(Id, Id, Id)>>()
    .asFunction<bool Function(Id, Id, Id)>();
final _send2ForBool = _sendAddress
    .cast<NativeFunction<Bool Function(Id, Id, Id, Id)>>()
    .asFunction<bool Function(Id, Id, Id, Id)>();

Id classNamed(String name) {
  // Keeps the frameworks loaded; the lookup is by name.
  _appKit.handle;
  final text = name.toNativeUtf8();
  try {
    return _getClass(text);
  } finally {
    calloc.free(text);
  }
}

Id _selector(String name) {
  final text = name.toNativeUtf8();
  try {
    return _registerName(text);
  } finally {
    calloc.free(text);
  }
}

/// Runs [body] and lets go of every object the system handed out in it.
/// Nothing Objective-C may leave [body].
T withPool<T>(T Function() body) {
  final pool = _pushPool();
  try {
    return body();
  } finally {
    _popPool(pool);
  }
}

/// Sends messages to an object. A message to null does nothing.
extension Messages on Id {
  Id call0(String name) => _send0(this, _selector(name));

  Id call1(String name, Id argument) => _send1(this, _selector(name), argument);

  Id call2(String name, Id first, Id second) =>
      _send2(this, _selector(name), first, second);

  bool call2ForBool(String name, Id first, Id second) =>
      _send2ForBool(this, _selector(name), first, second);

  Id callInt(String name, int argument) =>
      _sendInt(this, _selector(name), argument);

  int callForInt(String name) => _sendForInt(this, _selector(name));
}

/// Whether [object] knows the method [name], for ones that came with a later
/// macOS.
bool respondsTo(Id object, String name) =>
    _sendForBool(object, _selector('respondsToSelector:'), _selector(name));

/// An NSString, good until the pool around it ends.
Id nsString(String value) {
  final text = value.toNativeUtf8();
  try {
    return _send1(
      classNamed('NSString'),
      _selector('stringWithUTF8String:'),
      text.cast(),
    );
  } finally {
    calloc.free(text);
  }
}

String? dartString(Id string) {
  if (string == nullptr) return null;
  final text = string.call0('UTF8String');
  return text == nullptr ? null : text.cast<Utf8>().toDartString();
}

Id nsData(Uint8List bytes) {
  final copy = calloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
  try {
    copy.asTypedList(bytes.length).setAll(0, bytes);
    return _sendBytes(
      classNamed('NSData'),
      _selector('dataWithBytes:length:'),
      copy,
      bytes.length,
    );
  } finally {
    calloc.free(copy);
  }
}

Uint8List? dartBytes(Id data) {
  if (data == nullptr) return null;
  final length = data.callForInt('length');
  if (length == 0) return Uint8List(0);
  return Uint8List.fromList(
    data.call0('bytes').cast<Uint8>().asTypedList(length),
  );
}
