import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'dpapi.dart' as dpapi;

/// Why a key could not be read.
enum KeyProblem {
  /// None has been stored yet.
  missing,

  /// There may be one, but the system would not hand it over right now.
  refused,
}

class KeyException implements Exception {
  const KeyException(this.problem, [this.detail]);

  final KeyProblem problem;
  final String? detail;

  @override
  String toString() => 'KeyException(${problem.name}, $detail)';
}

/// Keeps the key the saved history is encrypted with somewhere the system
/// protects, apart from the history itself.
///
/// What that protects against is someone who gets hold of the files: from a
/// backup, a copied folder, or the disk. A program running as the user can
/// ask the system for the key just as this app does.
abstract interface class KeyKeeper {
  /// The stored key. Throws a [KeyException] when there is none to be had.
  Future<Uint8List> read();

  Future<void> write(Uint8List key);
}

class MemoryKeyKeeper implements KeyKeeper {
  MemoryKeyKeeper([this.key]);

  Uint8List? key;

  /// When true, the key is there but not handed over, as with a keychain the
  /// user has not unlocked.
  bool refuse = false;

  @override
  Future<Uint8List> read() async {
    if (refuse) throw const KeyException(KeyProblem.refused);
    return key ?? (throw const KeyException(KeyProblem.missing));
  }

  @override
  Future<void> write(Uint8List key) async => this.key = key;
}

/// The user's login keychain on macOS, by way of the system's own `security`
/// tool.
///
/// The keychain ties an item to the exact program that made it. This app is
/// not signed with a developer certificate, so every update would count as a
/// different program and the user would be asked for their password after
/// each one. The tool stays the same program.
class MacKeychain implements KeyKeeper {
  const MacKeychain({
    this.service = 'com.example.pastehive',
    this.account = 'history-key',
  });

  final String service;
  final String account;

  static const _tool = '/usr/bin/security';
  static const _patience = Duration(seconds: 20);
  static const _notFound = 44;

  @override
  Future<Uint8List> read() async {
    final (code, output) = await _run([
      'find-generic-password',
      '-s',
      service,
      '-a',
      account,
      '-w',
    ]);
    if (code == _notFound) throw const KeyException(KeyProblem.missing);
    if (code != 0) throw KeyException(KeyProblem.refused, 'exit code $code');
    try {
      return base64Decode(output.trim());
    } on FormatException {
      throw const KeyException(KeyProblem.refused, 'not a key');
    }
  }

  @override
  Future<void> write(Uint8List key) async {
    // Handed over on standard input: arguments can be seen by other users.
    await _run(
      ['-i'],
      input:
          'add-generic-password -s "$service" -a "$account" '
          '-l "PasteHive history key" -w "${base64Encode(key)}"\n',
    );
    // In this mode the tool does not report failure; see for ourselves.
    if (!listEquals(await read(), key)) {
      throw const KeyException(KeyProblem.refused, 'was not stored');
    }
  }

  static Future<(int, String)> _run(
    List<String> arguments, {
    String? input,
  }) async {
    final Process process;
    try {
      process = await Process.start(_tool, arguments);
    } on ProcessException catch (error) {
      throw KeyException(KeyProblem.refused, error.message);
    }
    unawaited(process.stderr.drain<void>());
    final output = process.stdout.transform(utf8.decoder).join();
    if (input != null) process.stdin.write(input);
    await process.stdin.close();
    final code = await process.exitCode.timeout(
      _patience,
      onTimeout: () {
        process.kill();
        throw const KeyException(KeyProblem.refused, 'no answer');
      },
    );
    return (code, await output);
  }
}

/// A file holding the key, encrypted by Windows for this user account.
class WindowsProtectedKey implements KeyKeeper {
  const WindowsProtectedKey(this.file);

  final File file;

  @override
  Future<Uint8List> read() async {
    if (!await file.exists()) throw const KeyException(KeyProblem.missing);
    final key = dpapi.unprotect(await file.readAsBytes());
    return key ?? (throw const KeyException(KeyProblem.refused));
  }

  @override
  Future<void> write(Uint8List key) async {
    final sealed = dpapi.protect(key);
    if (sealed == null) throw const KeyException(KeyProblem.refused);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(sealed, flush: true);
  }
}
