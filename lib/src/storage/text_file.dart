import 'dart:io';

/// A file of text that is read and replaced as a whole.
abstract interface class TextFile {
  File get file;

  Future<bool> exists();

  Future<String> read();

  Future<void> write(String text);
}

/// One that anybody who can open the file can read.
class PlainTextFile implements TextFile {
  const PlainTextFile(this.file);

  @override
  final File file;

  @override
  Future<bool> exists() => file.exists();

  @override
  Future<String> read() => file.readAsString();

  @override
  Future<void> write(String text) async {
    await file.parent.create(recursive: true);
    // A crash halfway must not leave half a file.
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(text, flush: true);
    await temporary.rename(file.path);
  }
}
