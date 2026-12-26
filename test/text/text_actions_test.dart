import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/text/text_actions.dart';
import 'package:pastehive/src/ui/qr_view.dart';

void main() {
  test('case', () {
    expect(TextAction.upperCase.apply('héllo'), 'HÉLLO');
    expect(TextAction.lowerCase.apply('HÉLLO'), 'héllo');
    expect(TextAction.lowerCase.apply('hello'), isNull);
    expect(
      TextAction.titleCase.apply("don't STOP élan now"),
      "Don't Stop Élan Now",
    );
    expect(
      TextAction.sentenceCase.apply('HELLO THERE. “HOW ARE” YOU?\nFINE v1.2'),
      'Hello there. “How are” you?\nFine v1.2',
    );
  });

  test('spaces and lines', () {
    expect(TextAction.trim.apply('\n\n  a  \n  b\t\n\n'), 'a\n  b');
    expect(
      TextAction.joinLines.apply('one\n  two\n\nthree\n'),
      'one two three',
    );
    expect(TextAction.joinLines.apply('one'), isNull);
  });

  group('JSON', () {
    test('is laid out', () {
      expect(
        TextAction.tidyJson.apply('{"a":[1,{"b":null}],"c":{},"d":[]}'),
        '''
{
  "a": [
    1,
    {
      "b": null
    }
  ],
  "c": {},
  "d": []
}''',
      );
    });

    test('keeps every value exactly', () {
      const source =
          r'{"big":12345678901234567890,"x":1.0,"x":1e5,'
          r'"s":"a, {b}: \"c\" \\"}';
      final tidy = TextAction.tidyJson.apply(source)!;
      expect(tidy, contains('12345678901234567890'));
      expect(tidy, contains('"x": 1.0'));
      expect(tidy, contains('"x": 1e5'));
      expect(tidy, contains(r'"s": "a, {b}: \"c\" \\"'));
      // Done once, there is nothing left to do.
      expect(TextAction.tidyJson.apply(tidy), isNull);
    });

    test('that is not JSON is left alone', () {
      expect(TextAction.tidyJson.apply('{oops}'), isNull);
      expect(TextAction.tidyJson.apply('hello'), isNull);
      expect(TextAction.tidyJson.apply('42'), isNull);
    });
  });

  group('links', () {
    String? clean(String text) => TextAction.cleanLinks.apply(text);

    test('lose their trackers and nothing else', () {
      expect(
        clean('https://a.com/p?id=7&utm_source=x&q=a%20b&fbclid=Z#top'),
        'https://a.com/p?id=7&q=a%20b#top',
      );
      expect(clean('https://a.com/?UTM_Medium=x'), 'https://a.com/');
      expect(clean('https://a.com/?id=7'), isNull);
    });

    test('are found inside a text', () {
      expect(
        clean('See (https://a.com/?gclid=1), or https://b.com/?p=2&igsh=3.'),
        'See (https://a.com/), or https://b.com/?p=2.',
      );
    });

    test('keep “si” except where it is a tracker', () {
      expect(
        clean('https://youtu.be/abc?si=xyz&t=5'),
        'https://youtu.be/abc?t=5',
      );
      expect(clean('https://shop.example/?si=5'), isNull);
    });
  });

  group('QR code', () {
    test('is made for anything that fits', () {
      expect(qrImageOf('https://flutter.dev'), isNotNull);
      expect(qrImageOf('ü' * (kMaxQrBytes ~/ 2)), isNotNull);
      expect(qrImageOf('a' * kMaxQrBytes), isNotNull);
    });

    test('is not made for more, or for nothing', () {
      expect(qrImageOf('a' * (kMaxQrBytes + 1)), isNull);
      expect(qrImageOf(''), isNull);
    });
  });
}
