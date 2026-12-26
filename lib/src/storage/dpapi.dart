/// Windows' own encryption for one user account (DPAPI).
///
/// Only ever call these on Windows.
library;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Win32's DATA_BLOB.
final class _Blob extends Struct {
  @Uint32()
  external int size;

  external Pointer<Uint8> data;
}

typedef _NativeCrypt = Int32 Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_Blob>,
);
typedef _Crypt = int Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_Blob>,
);

final _crypt32 = DynamicLibrary.open('crypt32.dll');
final _protect = _crypt32.lookupFunction<_NativeCrypt, _Crypt>(
  'CryptProtectData',
);
final _unprotect = _crypt32.lookupFunction<_NativeCrypt, _Crypt>(
  'CryptUnprotectData',
);
final _localFree = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)
    >('LocalFree');

/// Encrypts [clear] so that only this Windows account can read it, or null
/// when Windows refuses.
Uint8List? protect(Uint8List clear) => _run(_protect, clear);

/// Undoes [protect]; null when [sealed] was made by another account.
Uint8List? unprotect(Uint8List sealed) => _run(_unprotect, sealed);

Uint8List? _run(_Crypt crypt, Uint8List bytes) {
  // Fail rather than show a prompt.
  const uiForbidden = 0x1;
  final input = calloc<_Blob>();
  final output = calloc<_Blob>();
  final data = calloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
  try {
    data.asTypedList(bytes.length).setAll(0, bytes);
    input.ref
      ..size = bytes.length
      ..data = data;
    final done = crypt(
      input,
      nullptr,
      nullptr,
      nullptr,
      nullptr,
      uiForbidden,
      output,
    );
    if (done == 0) return null;
    final result = Uint8List.fromList(
      output.ref.data.asTypedList(output.ref.size),
    );
    _localFree(output.ref.data.cast());
    return result;
  } finally {
    calloc
      ..free(data)
      ..free(input)
      ..free(output);
  }
}
