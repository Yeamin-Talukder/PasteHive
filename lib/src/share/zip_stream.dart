import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A file or a text to go into a zip, under [name].
class ZipSource {
  ZipSource(this.name, this.open, this.modified);

  final String name;
  final Stream<List<int>> Function() open;
  final DateTime modified;
}

/// More than this does not fit the plain zip format, which every phone reads.
const kMaxZipBytes = 0xFFFFFFFF - 64 * 1024 * 1024;
const kMaxZipEntries = 65000;

/// Writes a zip while the files are being read, so that nothing has to fit in
/// memory or be put on the disk first.
Stream<List<int>> zipStream(Iterable<ZipSource> sources) async* {
  final directory = BytesBuilder();
  var offset = 0;
  var count = 0;
  for (final source in sources) {
    final name = utf8.encode(source.name);
    final (time, date) = _dosTime(source.modified);
    // Bit 3: the sizes and the checksum come after the data. Bit 11: the
    // name is UTF-8. Method 8 is deflate.
    List<int> shared(int crc, int packed, int size) => [
      ..._u16(20),
      ..._u16(0x0808),
      ..._u16(8),
      ..._u16(time),
      ..._u16(date),
      ..._u32(crc),
      ..._u32(packed),
      ..._u32(size),
      ..._u16(name.length),
      ..._u16(0),
    ];
    final header = [..._u32(0x04034b50), ...shared(0, 0, 0), ...name];
    yield header;

    var crc = 0xFFFFFFFF;
    var size = 0;
    var packed = 0;
    // Most of what is shared is packed already; the lightest setting is
    // nearly as small and much faster.
    final deflated = source
        .open()
        .map((bytes) {
          crc = _crc32(crc, bytes);
          size += bytes.length;
          return bytes;
        })
        .transform(ZLibEncoder(raw: true, level: 1));
    await for (final bytes in deflated) {
      packed += bytes.length;
      yield bytes;
    }
    crc ^= 0xFFFFFFFF;
    final descriptor = [
      ..._u32(0x08074b50),
      ..._u32(crc),
      ..._u32(packed),
      ..._u32(size),
    ];
    yield descriptor;

    directory
      ..add([..._u32(0x02014b50), ..._u16(20)])
      ..add(shared(crc, packed, size))
      ..add([
        ..._u16(0),
        ..._u16(0),
        ..._u16(0),
        ..._u32(0),
        ..._u32(offset),
        ...name,
      ]);
    offset += header.length + packed + descriptor.length;
    count++;
    if (offset > 0xFFFFFFFF || count > 0xFFFF) {
      throw const FileSystemException('Too much for one zip');
    }
  }
  final central = directory.takeBytes();
  yield central;
  yield [
    ..._u32(0x06054b50),
    ..._u16(0),
    ..._u16(0),
    ..._u16(count),
    ..._u16(count),
    ..._u32(central.length),
    ..._u32(offset),
    ..._u16(0),
  ];
}

List<int> _u16(int value) => [value & 0xFF, (value >> 8) & 0xFF];

List<int> _u32(int value) => [..._u16(value), ..._u16(value >> 16)];

(int, int) _dosTime(DateTime when) {
  final year = when.year.clamp(1980, 2107);
  return (
    when.hour << 11 | when.minute << 5 | when.second >> 1,
    (year - 1980) << 9 | when.month << 5 | when.day,
  );
}

final Uint32List _crcTable = Uint32List.fromList([
  for (var i = 0; i < 256; i++)
    [for (var bit = 0; bit < 8; bit++) bit]
        .fold(i, (c, _) => c.isOdd ? 0xEDB88320 ^ (c >> 1) : c >> 1),
]);

int _crc32(int crc, List<int> bytes) {
  for (final byte in bytes) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc;
}
