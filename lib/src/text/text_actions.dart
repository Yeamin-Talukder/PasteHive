import 'dart:convert';

/// The changes that can be made to a copied text before pasting it.
enum TextAction {
  upperCase('UPPERCASE'),
  lowerCase('lowercase'),
  titleCase('Title Case'),
  sentenceCase('Sentence case'),
  trim('Trim Spaces'),
  joinLines('Join Lines'),
  tidyJson('Tidy JSON'),
  cleanLinks('Clean Links');

  const TextAction(this.label);

  final String label;

  /// [text] changed, or null when this would not change anything (or, for
  /// JSON, when the text is not JSON).
  String? apply(String text) {
    final changed = switch (this) {
      upperCase => text.toUpperCase(),
      lowerCase => text.toLowerCase(),
      titleCase => _titleCase(text),
      sentenceCase => _sentenceCase(text),
      trim => _trim(text),
      joinLines => text.trim().replaceAll(RegExp(r'\s*\n\s*'), ' '),
      tidyJson => _tidyJson(text),
      cleanLinks => _cleanLinks(text),
    };
    return changed == text ? null : changed;
  }
}

final _word = RegExp(r"[\p{L}\p{N}][\p{L}\p{N}\p{M}'’]*", unicode: true);

String _titleCase(String text) => text.replaceAllMapped(_word, (match) {
  final word = match[0]!;
  final first = String.fromCharCode(word.runes.first);
  return first.toUpperCase() + word.substring(first.length).toLowerCase();
});

final _sentenceStart = RegExp(
  r'(^|[.!?]\s+|\n\s*)([^\p{L}\p{N}\s]*)(\p{L})',
  unicode: true,
);

String _sentenceCase(String text) => text.toLowerCase().replaceAllMapped(
  _sentenceStart,
  (match) => '${match[1]}${match[2]}${match[3]!.toUpperCase()}',
);

/// Without spaces at the ends of lines, and without empty lines at the start
/// and the end.
String _trim(String text) => text
    .split('\n')
    .map((line) => line.trimRight())
    .join('\n')
    .replaceAll(RegExp(r'^\n+|\n+$'), '')
    .trimLeft();

/// Lays JSON out with one value on a line. Only the spaces change: numbers,
/// the order of the names and even repeated ones are left as they were.
String? _tidyJson(String text) {
  final source = text.trim();
  if (!source.startsWith(RegExp(r'[\[{]'))) return null;
  try {
    jsonDecode(source);
  } on FormatException {
    return null;
  }
  final out = StringBuffer();
  var depth = 0;
  void newLine() => out.write('\n${'  ' * depth}');

  final tokens = [for (final match in _jsonToken.allMatches(source)) match[0]!];
  for (final (index, token) in tokens.indexed) {
    switch (token) {
      case '{' || '[':
        out.write(token);
        final next = tokens[index + 1];
        if (next == '}' || next == ']') break;
        depth++;
        newLine();
      case '}' || ']':
        final previous = tokens[index - 1];
        if (previous != '{' && previous != '[') {
          depth--;
          newLine();
        }
        out.write(token);
      case ',':
        out.write(token);
        newLine();
      case ':':
        out.write(': ');
      default:
        out.write(token);
    }
  }
  return out.toString();
}

// A string, a mark, or a run of anything else (a number or a word).
final _jsonToken = RegExp(r'"(?:[^"\\]|\\.)*"|[{}\[\],:]|[^\s{}\[\],:"]+');

final _link = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false);
final _trailingMarks = RegExp(r'[).,;:!?\]]+$');

/// Names that only say where a visitor came from. The page is the same
/// without them.
const _trackers = {
  'fbclid',
  'gclid',
  'gclsrc',
  'dclid',
  'wbraid',
  'gbraid',
  'msclkid',
  'yclid',
  'ttclid',
  'twclid',
  'li_fat_id',
  'igshid',
  'igsh',
  'mc_cid',
  'mc_eid',
  '_hsenc',
  '_hsmi',
  '_ga',
  '_gl',
  'mkt_tok',
  'vero_id',
  'oly_enc_id',
  'oly_anon_id',
  'ref_src',
  'ref_url',
};

/// Sites where `si` is a tracker; elsewhere it may mean something.
final _sharesWithSi = RegExp(r'(^|\.)(youtube\.com|youtu\.be|spotify\.com)$');

String _cleanLinks(String text) => text.replaceAllMapped(_link, (match) {
  final found = match[0]!;
  final marks = _trailingMarks.stringMatch(found) ?? '';
  final link = found.substring(0, found.length - marks.length);
  final hash = link.indexOf('#');
  final fragment = hash < 0 ? '' : link.substring(hash);
  final address = hash < 0 ? link : link.substring(0, hash);
  final question = address.indexOf('?');
  if (question < 0) return found;

  final host = Uri.tryParse(address)?.host ?? '';
  bool tracks(String parameter) {
    final name = parameter.split('=').first.toLowerCase();
    return name.startsWith('utm_') ||
        _trackers.contains(name) ||
        name == 'si' && _sharesWithSi.hasMatch(host);
  }

  final all = address.substring(question + 1).split('&');
  final kept = all.where((parameter) => !tracks(parameter)).toList();
  if (kept.length == all.length) return found;
  final query = kept.isEmpty ? '' : '?${kept.join('&')}';
  return '${address.substring(0, question)}$query$fragment$marks';
});
