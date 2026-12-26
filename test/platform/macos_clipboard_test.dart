@TestOn('mac-os')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/platform/macos.dart' as macos;

void main() {
  // On a clipboard of its own: the real one is not touched.
  final board = 'pastehive-test-$pid';

  test('RTF goes onto a clipboard and comes back', () {
    expect(macos.readRtf(pasteboard: board), isNull);
    const rtf = r"{\rtf1\ansi {\b bold} caf\'e9 ÿ}";
    expect(macos.addRtf(rtf, pasteboard: board), isTrue);
    expect(macos.readRtf(pasteboard: board), rtf);
  });

  test('held keys can be asked about', () {
    expect(macos.modifiersHeld(), isA<bool>());
  });
}
