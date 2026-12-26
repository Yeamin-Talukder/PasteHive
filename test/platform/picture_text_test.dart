@TestOn('mac-os')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/platform/picture_text.dart';

void main() {
  const reader = MacPictureText();

  test('finds the words in a picture', () async {
    final text = await reader.read(
      File('test/fixtures/words.png').absolute.path,
    );
    expect(text, contains('48213'));
    expect(text, contains('Total due Friday'));
  });

  test('says when there is no picture to read', () async {
    expect(await reader.read('/no/such/picture.png'), isNull);
  });
}
