import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

/// The rules for taking [file] apart: Windows ones for a path that starts
/// with a drive letter or a network share, whatever system this runs on, and
/// this system's own for any other.
path.Context pathStyleOf(String file) =>
    file.startsWith(RegExp(r'[A-Za-z]:[\\/]|\\\\'))
    ? path.windows
    : path.context;

/// What a copied thing is.
enum EntryKind {
  /// Text that is not one of the more specific kinds below.
  text,

  /// A single web address.
  link,

  /// A single email address.
  email,

  /// A colour written as a hex code, such as `#1E90FF`.
  color,

  /// A picture: a screenshot, or an image copied from a page or an editor.
  image,

  /// One or more files or folders, as copied in a file manager.
  files,
}

/// The looks of a copied text: fonts, colours, links and tables, in the
/// forms other apps put on the clipboard next to the plain text.
@immutable
class TextFormatting {
  const TextFormatting({this.html, this.rtf});

  /// An HTML fragment.
  final String? html;

  /// Rich Text Format, one character per byte. Only on a Mac.
  final String? rtf;

  bool get isEmpty => (html ?? '').isEmpty && (rtf ?? '').isEmpty;

  int get length => (html?.length ?? 0) + (rtf?.length ?? 0);

  @override
  bool operator ==(Object other) =>
      other is TextFormatting && other.html == html && other.rtf == rtf;

  @override
  int get hashCode => Object.hash(html, rtf);
}

/// One thing that was copied: some text, an image, or a set of files.
@immutable
class ClipboardEntry {
  const ClipboardEntry({
    required this.id,
    required this.text,
    required this.copiedAt,
    this.pinned = false,
    this.source,
    this.imagePath,
    this.imageWidth,
    this.imageHeight,
    this.files = const [],
    this.formatting,
    this.imageText,
  });

  factory ClipboardEntry.fromJson(Map<String, Object?> json) {
    final formatting = TextFormatting(
      html: json['html'] as String?,
      rtf: json['rtf'] as String?,
    );
    return ClipboardEntry(
      id: json['id']! as String,
      text: json['text']! as String,
      copiedAt: DateTime.fromMillisecondsSinceEpoch(
        json['copiedAt']! as int,
        isUtc: true,
      ),
      pinned: json['pinned'] as bool? ?? false,
      source: json['source'] as String?,
      imagePath: json['imagePath'] as String?,
      imageWidth: json['imageWidth'] as int?,
      imageHeight: json['imageHeight'] as int?,
      files: [
        for (final file in json['files'] as List? ?? const []) file as String,
      ],
      formatting: formatting.isEmpty ? null : formatting,
      imageText: json['imageText'] as String?,
    );
  }

  static final _emailPattern = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );
  static final _colorPattern = RegExp(
    r'^#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
  );

  final String id;

  /// The copied text. For files it is their paths, one per line, so a search
  /// finds them by name; for an image it is empty.
  final String text;

  /// When this was last copied, in UTC.
  final DateTime copiedAt;

  /// Pinned entries sort first and survive "Clear History".
  final bool pinned;

  /// The name of the device this was copied on, or null for this one.
  final String? source;

  /// Where the copied image is kept, as a PNG file; null unless this is an
  /// image.
  final String? imagePath;

  /// The image's size in pixels.
  final int? imageWidth;
  final int? imageHeight;

  /// The full paths of the copied files and folders; empty unless this is a
  /// set of files.
  final List<String> files;

  /// How the copied text looked, when it came with formatting. It stays on
  /// this device: only the text itself is synced.
  final TextFormatting? formatting;

  /// The words found in the image; empty when there are none, and null as
  /// long as nobody has looked.
  final String? imageText;

  /// Whether this arrived from another device.
  bool get isSynced => source != null;

  /// What makes two copies "the same thing", so that copying it again moves
  /// the entry up instead of adding a second one.
  String get signature {
    if (imagePath != null) return 'image:${path.basename(imagePath!)}';
    if (files.isNotEmpty) return 'files:${files.join('\n')}';
    return 'text:$text';
  }

  /// One line that stands for the entry in a list row.
  String get preview {
    switch (kind) {
      case EntryKind.image:
        return 'Image';
      case EntryKind.files:
        final first = pathStyleOf(files.first).basename(files.first);
        return switch (files.length) {
          1 => first,
          2 => '$first and 1 more',
          final count => '$first and ${count - 1} more',
        };
      case EntryKind.text ||
          EntryKind.link ||
          EntryKind.email ||
          EntryKind.color:
        // The first non-empty line, with runs of whitespace collapsed.
        for (final line in text.split('\n')) {
          final collapsed = line.trim().replaceAll(RegExp(r'\s+'), ' ');
          if (collapsed.isNotEmpty) return collapsed;
        }
        return '';
    }
  }

  EntryKind get kind {
    if (imagePath != null) return EntryKind.image;
    if (files.isNotEmpty) return EntryKind.files;
    final trimmed = text.trim();
    if (trimmed.contains(RegExp(r'\s'))) return EntryKind.text;
    if (_colorPattern.hasMatch(trimmed)) return EntryKind.color;
    if (_emailPattern.hasMatch(trimmed)) return EntryKind.email;
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return EntryKind.link;
    }
    return EntryKind.text;
  }

  /// Whether the whole entry is a single web address.
  bool get isLink => kind == EntryKind.link;

  /// The colour this entry spells out, or null when it is not a colour.
  Color? get color {
    if (kind != EntryKind.color) return null;
    var hex = text.trim().substring(1);
    if (hex.length == 3) {
      hex = hex.split('').map((digit) => '$digit$digit').join();
    }
    // Written as RRGGBB or RRGGBBAA; Color wants the alpha first.
    final value = int.parse(hex, radix: 16);
    return hex.length == 8
        ? Color(((value & 0xFF) << 24) | (value >> 8))
        : Color(0xFF000000 | value);
  }

  int get lineCount => '\n'.allMatches(text.trimRight()).length + 1;

  ClipboardEntry copyWith({
    DateTime? copiedAt,
    bool? pinned,
    String? Function()? source,
    String? imagePath,
    TextFormatting? formatting,
    String? imageText,
  }) {
    return ClipboardEntry(
      id: id,
      text: text,
      copiedAt: copiedAt ?? this.copiedAt,
      pinned: pinned ?? this.pinned,
      source: source == null ? this.source : source(),
      imagePath: imagePath ?? this.imagePath,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      files: files,
      formatting: formatting ?? this.formatting,
      imageText: imageText ?? this.imageText,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'copiedAt': copiedAt.toUtc().millisecondsSinceEpoch,
    'pinned': pinned,
    if (source != null) 'source': source,
    if (imagePath != null) 'imagePath': imagePath,
    if (imageWidth != null) 'imageWidth': imageWidth,
    if (imageHeight != null) 'imageHeight': imageHeight,
    if (files.isNotEmpty) 'files': files,
    if (formatting?.html != null) 'html': formatting!.html,
    if (formatting?.rtf != null) 'rtf': formatting!.rtf,
    if (imageText != null) 'imageText': imageText,
  };

  @override
  bool operator ==(Object other) =>
      other is ClipboardEntry &&
      other.id == id &&
      other.text == text &&
      other.copiedAt == copiedAt &&
      other.pinned == pinned &&
      other.source == source &&
      other.imagePath == imagePath &&
      other.imageWidth == imageWidth &&
      other.imageHeight == imageHeight &&
      other.formatting == formatting &&
      other.imageText == imageText &&
      listEquals(other.files, files);

  @override
  int get hashCode => Object.hash(
    id,
    text,
    copiedAt,
    pinned,
    source,
    imagePath,
    formatting,
    imageText,
    Object.hashAll(files),
  );

  @override
  String toString() => 'ClipboardEntry($id, pinned: $pinned, "$preview")';
}
