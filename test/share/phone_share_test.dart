import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pastehive/src/share/phone_share.dart';
import 'package:pastehive/src/share/share_page.dart';
import 'package:pastehive/src/shelf/shelf.dart';

const _here = (network: 'lo', address: '127.0.0.1');

void main() {
  late Directory folder;
  late PhoneShare share;
  late HttpClient client;
  late List<ShareAddress> addresses;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('pastehive-share');
    addresses = [_here];
    share = PhoneShare(
      name: () => 'Sam’s <Mac>',
      findAddresses: () async => addresses,
      networkCheck: const Duration(milliseconds: 60),
    );
    client = HttpClient()..autoUncompress = false;
  });

  tearDown(() async {
    client.close(force: true);
    await share.stop();
    await folder.delete(recursive: true);
  });

  Future<ShelfItem> file(String name, List<int> bytes) async {
    final file = File('${folder.path}/$name');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
    return ShelfItem.file(name, file.path);
  }

  Future<(HttpClientResponse, List<int>)> get(
    String address, {
    String method = 'GET',
    String? range,
  }) async {
    final request = await client.openUrl(method, Uri.parse(address));
    if (range != null) request.headers.set('range', range);
    final response = await request.close();
    return (response, [for (final part in await response.toList()) ...part]);
  }

  test('shows a page, and gives each file as it is', () async {
    final bytes = [for (var i = 0; i < 200000; i++) i * 7 % 256];
    await share.start([
      await file('photo ü (1).png', bytes),
      await file('data.bin', [1, 2, 3]),
      const ShelfItem.text('t', 'a <b>bold</b> text'),
    ]);
    expect(share.isSharing, isTrue);
    expect(share.visitors, 0);

    final (page, body) = await get(share.url!);
    final html = utf8.decode(body);
    expect(page.statusCode, 200);
    expect(html, contains('Sam’s &lt;Mac&gt;'));
    expect(html, contains('a &lt;b&gt;bold&lt;&#47;b&gt; text'));
    expect(html, isNot(contains('<b>')));
    expect(share.visitors, 1);

    final link = RegExp(r'<img src="([^"]+)"')
        .firstMatch(html)![1]!
        .replaceAll('&#47;', '/');
    final (shown, picture) = await get('${share.url!}$link');
    expect(shown.headers.value('content-type'), 'image/png');
    expect(shown.headers.value('content-disposition'), startsWith('inline'));
    expect(shown.contentLength, bytes.length);
    expect(picture, bytes);

    final (saved, _) = await get('${share.url!}$link?download');
    expect(
      saved.headers.value('content-disposition'),
      'attachment; filename="photo _ (1).png"; '
      "filename*=UTF-8''photo%20%C3%BC%20%281%29.png",
    );
    final (other, _) = await get('${share.url!}f/1/data.bin');
    expect(other.headers.value('content-disposition'), startsWith('attach'));
  });

  test('gives nothing without the secret, and nothing that was not '
      'chosen', () async {
    await file('private.txt', [1]);
    await share.start([await file('a.txt', utf8.encode('hi'))]);
    final url = Uri.parse(share.url!);
    final secret = url.pathSegments.first;
    expect(secret.length, 16);
    String at(String path) => url.replace(path: path).toString();
    for (final path in [
      '/',
      '/f/0/a.txt',
      '/${secret.substring(1)}x/',
      '/$secret/f/1/private.txt',
      '/$secret/f/-1/a.txt',
      '/$secret/f/0x/a.txt',
      '/$secret/private.txt',
    ]) {
      expect((await get(at(path))).$1.statusCode, 404, reason: path);
    }
    // The name in the link is only for show; the number decides.
    final (_, body) = await get('${share.url!}f/0/..%2F..%2Fprivate.txt');
    expect(utf8.decode(body), 'hi');
    expect((await get(share.url!, method: 'POST')).$1.statusCode, 405);
    expect((await get(share.url!, method: 'DELETE')).$1.statusCode, 405);
  });

  test('what could run code is only downloaded', () async {
    await share.start([
      await file('page.html', utf8.encode('<script>1</script>')),
      await file('drawing.svg', utf8.encode('<svg/>')),
    ]);
    for (final link in ['f/0/page.html', 'f/1/drawing.svg']) {
      final (response, _) = await get('${share.url!}$link');
      expect(response.headers.value('content-type'), contains('octet-stream'));
      expect(response.headers.value('content-disposition'), contains('attach'));
      expect(response.headers.value('x-content-type-options'), 'nosniff');
      expect(
        response.headers.value('content-security-policy'),
        "default-src 'none'",
      );
    }
  });

  test('gives a piece of a file, as a video player asks for', () async {
    final bytes = [for (var i = 0; i < 1000; i++) i % 256];
    await share.start([await file('film.mp4', bytes)]);
    final film = '${share.url!}f/0/film.mp4';
    final (piece, body) = await get(film, range: 'bytes=10-19');
    expect(piece.statusCode, 206);
    expect(piece.headers.value('content-range'), 'bytes 10-19/1000');
    expect(body, bytes.sublist(10, 20));
    expect((await get(film, range: 'bytes=990-')).$2, bytes.sublist(990));
    expect((await get(film, range: 'bytes=-5')).$2, bytes.sublist(995));
    expect((await get(film, range: 'bytes=1000-')).$1.statusCode, 416);
    final (head, nothing) = await get(film, method: 'HEAD');
    expect(head.contentLength, 1000);
    expect(nothing, isEmpty);
  });

  test('zips everything, folders included, for any unzipper', () async {
    final big = [for (var i = 0; i < 300000; i++) i % 251];
    await file('trip/one.txt', utf8.encode('one'));
    await file('trip/deep/zwei ü.bin', big);
    await file('outside.txt', utf8.encode('private'));
    await Link('${folder.path}/trip/way out').create('${folder.path}/sub');
    await Directory('${folder.path}/sub').create();
    await file('sub/hidden.txt', utf8.encode('private'));
    await file('other/a.txt', utf8.encode('second'));
    await share.start([
      ShelfItem.file('1', '${folder.path}/trip'),
      await file('a.txt', utf8.encode('first')),
      ShelfItem.file('2', '${folder.path}/other/a.txt'),
      const ShelfItem.text('t', 'note'),
      ShelfItem.file('3', '${folder.path}/gone.txt'),
    ]);
    final (_, zip) = await get('${share.url!}all.zip');
    final saved = File('${folder.path}/out.zip')..writeAsBytesSync(zip);
    // Read back by a tool that had no part in writing it.
    final check = await Process.run('python3', [
      '-I',
      '-c',
      'import sys,zipfile,json\n'
          'z=zipfile.ZipFile(sys.argv[1])\n'
          'assert z.testzip() is None\n'
          'print(json.dumps({i.filename:i.file_size for i in z.infolist()}))',
      saved.path,
    ]);
    expect(check.stderr, isEmpty);
    expect(jsonDecode(check.stdout as String), {
      'trip/one.txt': 3,
      'trip/deep/zwei ü.bin': big.length,
      'a.txt': 5,
      'a (2).txt': 6,
      'Text 1.txt': 4,
    });
    final (alone, _) = await get('${share.url!}f/0/trip');
    expect(alone.headers.value('content-disposition'), contains('"trip.zip"'));
  }, skip: Platform.isWindows ? 'needs python3 and links' : false);

  test('half a zip is not passed off as a whole one', () async {
    await file('trip/a.bin', List.filled(500000, 1));
    await file('trip/b.bin', List.filled(500000, 2));
    await Process.run('chmod', ['000', '${folder.path}/trip/b.bin']);
    await share.start([ShelfItem.file('1', '${folder.path}/trip')]);
    await expectLater(
      get('${share.url!}all.zip'),
      throwsA(isA<HttpException>()),
    );
    // And the rest goes on.
    expect((await get(share.url!)).$1.statusCode, 200);
  }, skip: Platform.isWindows ? 'needs chmod' : false);

  test('stops when told to, and the old link stays dead', () async {
    await share.start([const ShelfItem.text('t', 'one')]);
    final old = share.url!;
    await share.stop();
    expect(share.isSharing, isFalse);
    expect(share.url, isNull);
    await expectLater(get(old), throwsA(isA<SocketException>()));
    await share.start([const ShelfItem.text('t', 'one')]);
    expect(
      Uri.parse(share.url!).pathSegments.first,
      isNot(Uri.parse(old).pathSegments.first),
    );
  });

  test('stops by itself when nobody asks for anything', () async {
    final brief = PhoneShare(
      findAddresses: () async => [_here],
      idleLimit: const Duration(milliseconds: 400),
    );
    addTearDown(brief.stop);
    await brief.start([const ShelfItem.text('t', 'one')]);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await get(brief.url!);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(brief.isSharing, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(brief.isSharing, isFalse);
  });

  test('says so without a network, and starts once there is one', () async {
    addresses = [];
    await share.start([const ShelfItem.text('t', 'one')]);
    expect(share.isSharing, isTrue);
    expect(share.url, isNull);
    expect(share.problem, contains('not on a network'));
    addresses = [_here];
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(share.problem, isNull);
    expect((await get(share.url!)).$1.statusCode, 200);
  });

  test('looks at home networks first and leaves out the rest', () {
    expect(
      rankAddresses([
        (network: 'utun4', address: '10.8.0.2'),
        (network: 'vEthernet (WSL)', address: '172.20.0.1'),
        (network: 'en5', address: '169.254.3.4'),
        (network: 'pdp', address: '100.64.1.2'),
        (network: 'en0', address: '192.168.1.20'),
      ]).map((address) => address.network),
      ['en0', 'utun4', 'vEthernet (WSL)'],
    );
  });

  test('sizes are written as people do', () {
    expect(describeSize(12), '12 bytes');
    expect(describeSize(1500), '1.5 KB');
    expect(describeSize(999999), '1.0 MB');
    expect(describeSize(48000000), '48 MB');
    expect(describeSize(5200000000), '5.2 GB');
  });
}
