import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'key_keeper.dart';
import 'text_file.dart';

/// Thrown when an encrypted file does not open with the key at hand.
class SealException implements Exception {
  const SealException(this.message);

  final String message;

  @override
  String toString() => 'SealException: $message';
}

/// One file of text, encrypted with ChaCha20-Poly1305.
///
/// On disk: a four-byte mark, a random nonce, the encrypted text, and the
/// authentication tag. Written to a sibling file first and then renamed over
/// the old one, so a crash cannot leave half a file.
class SealedFile implements TextFile {
  SealedFile(this.file, Uint8List key) : _key = SecretKey(key);

  static final _cipher = Chacha20.poly1305Aead();
  static final _mark = ascii.encode('PHV1');
  static const _nonceLength = 12;
  static const _macLength = 16;

  @override
  final File file;
  final SecretKey _key;

  @override
  Future<bool> exists() => file.exists();

  @override
  Future<String> read() async {
    final bytes = await file.readAsBytes();
    final start = _mark.length + _nonceLength;
    if (bytes.length < start + _macLength) {
      throw const SealException('too short');
    }
    for (var i = 0; i < _mark.length; i++) {
      if (bytes[i] != _mark[i]) throw const SealException('not a sealed file');
    }
    try {
      return utf8.decode(
        await _cipher.decrypt(
          SecretBox(
            Uint8List.sublistView(bytes, start, bytes.length - _macLength),
            nonce: Uint8List.sublistView(bytes, _mark.length, start),
            mac: Mac(Uint8List.sublistView(bytes, bytes.length - _macLength)),
          ),
          secretKey: _key,
        ),
      );
    } on SecretBoxAuthenticationError {
      throw const SealException('made with another key, or damaged');
    }
  }

  @override
  Future<void> write(String text) async {
    final random = Random.secure();
    final box = await _cipher.encrypt(
      utf8.encode(text),
      secretKey: _key,
      nonce: [for (var i = 0; i < _nonceLength; i++) random.nextInt(256)],
    );
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes([
      ..._mark,
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ], flush: true);
    await temporary.rename(file.path);
  }
}

/// Moves [file], which cannot be read any more, out of the way without
/// deleting it.
Future<void> setAside(File file) async {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  await file.rename('${file.path}.unreadable-$stamp');
}

/// Gets the key from [keeper], making one the first time.
///
/// A new key is only ever made when nothing has been encrypted yet
/// ([anythingSealed] is false): otherwise what is there could never be read
/// again. Throws a [KeyException] when there is no key to use.
Future<Uint8List> obtainKey(
  KeyKeeper keeper, {
  required bool anythingSealed,
}) async {
  try {
    final key = await keeper.read();
    if (key.length != 32) {
      throw const KeyException(KeyProblem.refused, 'not a key');
    }
    return key;
  } on KeyException catch (error) {
    if (error.problem != KeyProblem.missing || anythingSealed) rethrow;
  }
  final random = Random.secure();
  final key = Uint8List.fromList([
    for (var i = 0; i < 32; i++) random.nextInt(256),
  ]);
  await keeper.write(key);
  return key;
}
