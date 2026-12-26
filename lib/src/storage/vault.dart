import 'dart:io';

import 'package:flutter/foundation.dart';

import 'key_keeper.dart';
import 'sealed_file.dart';
import 'text_file.dart';

/// Whether files can be encrypted on this device, and with what.
@immutable
class Vault {
  const Vault._(this.key, {this.isLocked = false});

  /// Nothing can be encrypted: files stay plain.
  static const plain = Vault._(null);

  /// There are encrypted files whose key is out of reach right now.
  static const locked = Vault._(null, isLocked: true);

  final Uint8List? key;
  final bool isLocked;
}

/// Gets the key that [sealed], the files this app encrypts, are encrypted
/// with, or makes one when none of them exist yet.
///
/// Files whose key is gone for good are set aside, not deleted, so that new
/// ones can begin. When the key is only out of reach right now they are left
/// alone (see [Vault.locked]).
Future<Vault> openVault(KeyKeeper keeper, List<File> sealed) async {
  final existing = [
    for (final file in sealed)
      if (file.existsSync()) file,
  ];
  try {
    try {
      return Vault._(
        await obtainKey(keeper, anythingSealed: existing.isNotEmpty),
      );
    } on KeyException catch (error) {
      if (error.problem != KeyProblem.missing || existing.isEmpty) rethrow;
      final key = await obtainKey(keeper, anythingSealed: false);
      for (final file in existing) {
        await setAside(file);
      }
      return Vault._(key);
    }
  } on Object catch (error) {
    debugPrint('No key for the saved data: $error');
    return existing.isEmpty ? Vault.plain : Vault.locked;
  }
}

/// The file to keep something in: [sealed] when [vault] has a key, bringing
/// over what is in [plain] from a time when it had none, and [plain]
/// otherwise. Null while the vault is locked.
Future<TextFile?> openTextFile(
  Vault vault, {
  required File plain,
  required File sealed,
}) async {
  if (vault.isLocked) return null;
  final key = vault.key;
  final plainFile = PlainTextFile(plain);
  if (key == null) return plainFile;
  final sealedFile = SealedFile(sealed, key);
  if (await sealedFile.exists() || !await plainFile.exists()) return sealedFile;
  try {
    final text = await plainFile.read();
    await sealedFile.write(text);
    if (await sealedFile.read() == text) await plain.delete();
    return sealedFile;
  } on Object catch (error) {
    debugPrint('Could not encrypt ${plain.path}: $error');
    return plainFile;
  }
}
