import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

import '../shelf/shelf.dart';
import 'share_page.dart';
import 'zip_stream.dart';

/// One of this computer's addresses on a network.
typedef ShareAddress = ({String network, String address});

/// Lets a phone on the same network open chosen files in its browser: a small
/// web server that hands out exactly what was chosen, and nothing else.
///
/// The address holds a secret that is new each time, so having the link, from
/// the QR code, is what lets someone in. It is plain HTTP: a certificate for
/// a computer at home would only make every browser warn.
class PhoneShare extends ChangeNotifier {
  PhoneShare({
    this.name = _noName,
    this.findAddresses = systemAddresses,
    this.idleLimit = const Duration(minutes: 30),
    this.networkCheck = const Duration(seconds: 10),
  });

  /// What the page says the files come from.
  final String Function() name;
  static String _noName() => 'a computer';

  /// The addresses a phone could reach this computer at, the likeliest first.
  final Future<List<ShareAddress>> Function() findAddresses;

  /// How long nobody has to ask for anything before sharing stops by itself.
  final Duration idleLimit;

  /// How often to see whether the computer has moved to another network.
  final Duration networkCheck;

  HttpServer? _server;
  String _secret = '';
  List<_Shared> _shared = const [];
  List<ShareAddress> _addresses = const [];
  ShareAddress? _address;
  final Set<String> _visitors = {};
  Timer? _idle;
  Timer? _network;
  int _busy = 0;
  Future<void> _last = Future.value();

  bool get isSharing => _shared.isNotEmpty;

  /// How many things are shared.
  int get count => _shared.length;

  /// What is shared, in the words a list would use.
  List<String> get titles => [for (final item in _shared) item.name];

  /// The address to open; null while there is none.
  String? get url {
    final server = _server;
    final address = _address;
    if (server == null || address == null) return null;
    return 'http://${address.address}:${server.port}/$_secret/';
  }

  /// Every network the phone could be on, and the one in use.
  List<ShareAddress> get addresses => _addresses;
  ShareAddress? get address => _address;

  /// How many devices have opened the page.
  int get visitors => _visitors.length;

  /// Why it cannot be opened right now, or null when all is well.
  String? get problem => _problem;
  String? _problem;

  /// Shares [items] in place of whatever was shared before.
  Future<void> start(List<ShelfItem> items) => _then(() async {
    await _close();
    _shared = _Shared.of(items);
    _visitors.clear();
    final random = Random.secure();
    _secret = base64Url.encode([
      for (var i = 0; i < 12; i++) random.nextInt(256),
    ]);
    if (_shared.isEmpty) return notifyListeners();
    await _open();
    _network = Timer.periodic(networkCheck, (_) => unawaited(_check()));
    _stayAwake();
  });

  /// Uses another of [addresses]; the link changes with it.
  Future<void> use(ShareAddress address) => _then(() async {
    if (!isSharing || address == _address) return;
    await _server?.close(force: true);
    _server = null;
    await _open(prefer: address);
  });

  Future<void> stop() => _then(() async {
    if (!isSharing) return;
    await _close();
    notifyListeners();
  });

  // One change at a time, so that a quick stop cannot overtake a start.
  Future<void> _then(Future<void> Function() change) =>
      _last = _last.then((_) => change());

  Future<void> _close() async {
    _idle?.cancel();
    _network?.cancel();
    _shared = const [];
    _address = null;
    _problem = null;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _open({ShareAddress? prefer}) async {
    _problem = null;
    _addresses = await findAddresses();
    final address = _addresses.contains(prefer)
        ? prefer
        : _addresses.firstOrNull;
    _address = address;
    if (address == null) {
      _problem =
          'This computer is not on a network. Connect it to the Wi-Fi your '
          'phone uses.';
    } else {
      try {
        // Only on the one network, not on every connection there is.
        final server = await HttpServer.bind(address.address, 0);
        server
          ..serverHeader = null
          ..idleTimeout = const Duration(seconds: 30)
          ..listen(
            (request) => unawaited(_answer(request)),
            onError: (Object error) => debugPrint('Sharing: $error'),
          );
        _server = server;
      } on SocketException catch (error) {
        debugPrint('Could not share: $error');
        _problem = 'The files could not be shared on this network.';
      }
    }
    notifyListeners();
  }

  // The old address is of no use on another network, so the link has to be
  // a new one.
  Future<void> _check() => _then(() async {
    if (!isSharing) return;
    final now = await findAddresses();
    if (listEquals(now, _addresses) && _server != null) return;
    if (_server != null && now.contains(_address)) {
      _addresses = now;
      return notifyListeners();
    }
    await _server?.close(force: true);
    _server = null;
    await _open();
  });

  // A long download counts as use for as long as it runs: the time starts
  // again when it ends.
  void _stayAwake() {
    _idle?.cancel();
    _idle = Timer(idleLimit, () {
      if (_busy == 0) unawaited(stop());
    });
  }

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    _busy++;
    try {
      response.headers
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('Cache-Control', 'no-store')
        // Nothing a shared file says may run, whatever kind it claims to be.
        ..set('Content-Security-Policy', "default-src 'none'")
        ..set('Cross-Origin-Resource-Policy', 'same-origin');
      await _route(request);
      await response.close();
    } on Object catch (error) {
      // The phone went away, or a file changed while it was being sent. The
      // connection has to break: ending it properly would pass off half a
      // file as a whole one.
      debugPrint('Sharing was interrupted: $error');
      try {
        (await response.detachSocket(writeHeaders: false)).destroy();
      } on Object catch (_) {
        // Gone already.
      }
    } finally {
      _busy--;
      if (isSharing) _stayAwake();
    }
  }

  Future<void> _route(HttpRequest request) async {
    final response = request.response;
    final List<String> parts;
    try {
      parts = request.uri.pathSegments;
    } on Object {
      return _refuse(response, HttpStatus.badRequest);
    }
    if (parts.isEmpty || !_isSecret(parts.first)) {
      return _refuse(response, HttpStatus.notFound);
    }
    if (request.method != 'GET' && request.method != 'HEAD') {
      return _refuse(response, HttpStatus.methodNotAllowed);
    }
    final head = request.method == 'HEAD';
    final shared = _shared;
    switch (parts.sublist(1)) {
      case []:
        await response.redirect(
          Uri(path: '/$_secret/'),
          status: HttpStatus.movedPermanently,
        );
      case ['']:
        final from = request.connectionInfo?.remoteAddress.address;
        if (from != null && _visitors.add(from)) notifyListeners();
        await _sendPage(response, shared, head: head);
      case ['all.zip']:
        await _sendZip(response, shared, 'PasteHive.zip', head: head);
      case ['f', final index, ...]:
        final number = int.tryParse(index) ?? -1;
        if (number < 0 || number >= shared.length) {
          return _refuse(response, HttpStatus.notFound);
        }
        final item = shared[number];
        if (item.file == null) return _refuse(response, HttpStatus.notFound);
        if (await FileSystemEntity.isDirectory(item.file!)) {
          await _sendZip(response, [item], '${item.name}.zip', head: head);
        } else {
          await _sendFile(request, item);
        }
      default:
        _refuse(response, HttpStatus.notFound);
    }
  }

  /// Compares without giving away, by how long it takes, how much was right.
  bool _isSecret(String given) {
    if (given.length != _secret.length) return false;
    var difference = 0;
    for (var i = 0; i < given.length; i++) {
      difference |= given.codeUnitAt(i) ^ _secret.codeUnitAt(i);
    }
    return difference == 0;
  }

  void _refuse(HttpResponse response, int status) {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.text
      ..write(
        status == HttpStatus.notFound
            ? 'Nothing is shared here. Scan the code again.'
            : 'This cannot be done.',
      );
  }

  Future<void> _sendPage(
    HttpResponse response,
    List<_Shared> shared, {
    required bool head,
  }) async {
    final random = Random.secure();
    final nonce = base64Url.encode([
      for (var i = 0; i < 12; i++) random.nextInt(256),
    ]);
    final page = buildSharePage(
      [for (final (index, item) in shared.indexed) await item.describe(index)],
      from: name(),
      nonce: nonce,
    );
    response.headers
      ..contentType = ContentType.html
      ..set(
        'Content-Security-Policy',
        "default-src 'none'; img-src 'self'; media-src 'self'; "
            "style-src 'nonce-$nonce'; script-src 'nonce-$nonce'; "
            "base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
      );
    if (!head) response.write(page);
  }

  Future<void> _sendFile(HttpRequest request, _Shared item) async {
    final response = request.response;
    final file = File(item.file!);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      return _refuse(response, HttpStatus.notFound);
    }
    final (type, kind) = shareTypeOf(item.name);
    final asDownload =
        kind == ShareKind.other || request.uri.query == 'download';
    response.headers
      ..set(HttpHeaders.contentTypeHeader, type)
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..set('Content-Disposition', _disposition(item.name, asDownload));
    // None of the kinds that are shown can run anything, and the browser's
    // own viewers do not all work under a policy that forbids everything.
    if (kind != ShareKind.other) {
      response.headers.removeAll('Content-Security-Policy');
    }
    final size = stat.size;
    var from = 0;
    var to = size;
    // Videos are asked for in pieces; without this an iPhone plays none.
    final range = request.headers.value(HttpHeaders.rangeHeader);
    if (range != null) {
      final wanted = readRange(range, size);
      if (wanted == null) {
        response
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        return;
      }
      (from, to) = wanted;
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $from-${to - 1}/$size',
        );
    }
    response.contentLength = to - from;
    if (request.method == 'HEAD' || to == from) return;
    await response.addStream(file.openRead(from, to));
  }

  Future<void> _sendZip(
    HttpResponse response,
    List<_Shared> shared,
    String name, {
    required bool head,
  }) async {
    final sources = <ZipSource>[];
    var total = 0;
    for (final item in shared) {
      await for (final (source, size) in item.forZip()) {
        sources.add(source);
        total += size;
        if (total > kMaxZipBytes || sources.length > kMaxZipEntries) {
          response
            ..statusCode = HttpStatus.requestEntityTooLarge
            ..headers.contentType = ContentType.text
            ..write('This is too much for one zip. Download fewer at a time.');
          return;
        }
      }
    }
    response.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/zip')
      ..set('Content-Disposition', _disposition(name, true));
    if (!head) await response.addStream(zipStream(sources));
  }

  static String _disposition(String name, bool asDownload) {
    // The plain form may hold only simple characters; the other holds all.
    final plain = name.replaceAll(RegExp(r'[^A-Za-z0-9 ._()-]'), '_');
    final full = Uri.encodeComponent(name)
        .replaceAll("'", '%27')
        .replaceAll('(', '%28')
        .replaceAll(')', '%29')
        .replaceAll('*', '%2A');
    return '${asDownload ? 'attachment' : 'inline'}; '
        'filename="$plain"; filename*=UTF-8\'\'$full';
  }

  @override
  void dispose() {
    unawaited(_close());
    super.dispose();
  }
}

/// Which bytes a Range header asks for, from the first up to but not
/// including the second; null when there are none such.
@visibleForTesting
(int, int)? readRange(String header, int size) {
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  // More than one piece at once is allowed to be answered with everything.
  if (match == null) return (0, size);
  final first = int.tryParse(match[1]!);
  final last = int.tryParse(match[2]!);
  if (first == null) {
    if (last == null || last == 0 || size == 0) return null;
    return (max(0, size - last), size);
  }
  if (first >= size || (last != null && last < first)) return null;
  return (first, last == null ? size : min(last + 1, size));
}

/// This computer's addresses that a phone could reach.
Future<List<ShareAddress>> systemAddresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return rankAddresses([
      for (final interface in interfaces)
        for (final address in interface.addresses)
          (network: interface.name, address: address.address),
    ]);
  } on SocketException {
    return const [];
  }
}

/// The addresses of home and office networks, with those that belong to
/// virtual machines and VPNs last.
@visibleForTesting
List<ShareAddress> rankAddresses(List<ShareAddress> all) {
  bool isLocal(String address) {
    final parts = address.split('.').map(int.parse).toList();
    return parts[0] == 10 ||
        parts[0] == 172 && parts[1] >= 16 && parts[1] < 32 ||
        parts[0] == 192 && parts[1] == 168;
  }

  final virtual = RegExp(
    'virtual|vethernet|vmware|vbox|docker|wsl|hyper-v|tailscale|wireguard|'
    'vpn|^utun|^tun|^tap|^bridge|^ppp|^zt',
    caseSensitive: false,
  );
  final local = [
    for (final address in all)
      if (isLocal(address.address)) address,
  ];
  return [
    for (final address in local)
      if (!virtual.hasMatch(address.network)) address,
    for (final address in local)
      if (virtual.hasMatch(address.network)) address,
  ];
}

/// Something being shared, under a name no other has.
class _Shared {
  const _Shared(this.name, {this.file, this.text});

  static List<_Shared> of(List<ShelfItem> items) {
    final used = <String>{};
    var texts = 0;
    String unique(String name) {
      final extension = path.extension(name);
      final stem = path.basenameWithoutExtension(name);
      var result = name;
      for (var i = 2; !used.add(result.toLowerCase()); i++) {
        result = '$stem ($i)$extension';
      }
      return result;
    }

    return [
      for (final item in items)
        item.file == null
            ? _Shared(unique('Text ${++texts}.txt'), text: item.text)
            : _Shared(unique(item.title), file: item.file),
    ];
  }

  final String name;
  final String? file;
  final String? text;

  Future<SharePageItem> describe(int index) async {
    final file = this.file;
    if (file == null) {
      return SharePageItem(
        index: index,
        name: name,
        kind: ShareKind.text,
        text: text,
      );
    }
    final stat = await FileStat.stat(file);
    return SharePageItem(
      index: index,
      name: name,
      kind: stat.type == FileSystemEntityType.directory
          ? ShareKind.folder
          : shareTypeOf(name).$2,
      size: stat.type == FileSystemEntityType.file ? stat.size : null,
    );
  }

  /// What goes into a zip for it, with the size of each.
  Stream<(ZipSource, int)> forZip() async* {
    final file = this.file;
    if (file == null) {
      final bytes = utf8.encode(text!);
      yield (
        ZipSource(name, () => Stream.value(bytes), DateTime.now()),
        bytes.length,
      );
      return;
    }
    if (!await FileSystemEntity.isDirectory(file)) {
      final stat = await FileStat.stat(file);
      // One that has gone since should not cost the others.
      if (stat.type != FileSystemEntityType.file) return;
      yield (ZipSource(name, File(file).openRead, stat.modified), stat.size);
      return;
    }
    // Links are not followed: they may lead out of the folder that was
    // chosen, or round in circles.
    final inside = Directory(file)
        .list(recursive: true, followLinks: false)
        .handleError(
          (Object error) => debugPrint('Left out of the zip: $error'),
          test: (error) => error is FileSystemException,
        );
    await for (final entity in inside) {
      if (entity is! File) continue;
      final stat = await entity.stat();
      final within = path.split(path.relative(entity.path, from: file));
      yield (
        ZipSource([name, ...within].join('/'), entity.openRead, stat.modified),
        stat.size,
      );
    }
  }
}
