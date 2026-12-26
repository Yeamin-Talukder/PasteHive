/// The blanks in a snippet: `{{Name}}` is asked for when it is pasted, and
/// `{{date}}`, `{{short date}}`, `{{time}}` and `{{clipboard}}` fill
/// themselves in.
library;

/// A snippet's text, with its blanks found.
class SnippetTemplate {
  SnippetTemplate(this.text);

  static const date = 'date';
  static const shortDate = 'short date';
  static const time = 'time';
  static const clipboard = 'clipboard';

  static final _blank = RegExp(r'\{\{([^{}\n]{1,60})\}\}');

  final String text;

  static String _key(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// What fills itself in at [now]. The copied text is left out when there is
  /// none, which makes it something to ask for.
  static Map<String, String> automatic({
    required DateTime now,
    String? copied,
    bool use24Hours = false,
  }) {
    String two(int number) => '$number'.padLeft(2, '0');
    final hour = now.hour % 12 == 0 ? 12 : now.hour % 12;
    return {
      date: '${now.day} ${_months[now.month - 1]} ${now.year}',
      shortDate: '${now.year}-${two(now.month)}-${two(now.day)}',
      time: use24Hours
          ? '${two(now.hour)}:${two(now.minute)}'
          : '$hour:${two(now.minute)} ${now.hour < 12 ? 'AM' : 'PM'}',
      clipboard: ?copied,
    };
  }

  /// Whether there is anything to fill in.
  bool get hasBlanks => _names.isNotEmpty;

  Iterable<String> get _names => _blank
      .allMatches(text)
      .map((match) => match[1]!.trim())
      .where((name) => name.isNotEmpty);

  /// What has to be asked for, each once and in the order they come, given
  /// what fills itself in.
  List<String> questions(Map<String, String> automatic) {
    final asked = <String>{};
    return [
      for (final name in _names)
        if (!automatic.containsKey(_key(name)) && asked.add(_key(name))) name,
    ];
  }

  /// The text with everything filled in. What is filled in is not looked at
  /// again, so braces in it stay as they are. A question without an answer is
  /// left standing.
  String fill(Map<String, String> automatic, Map<String, String> answers) {
    final values = {
      ...automatic,
      for (final MapEntry(:key, :value) in answers.entries) _key(key): value,
    };
    return text.replaceAllMapped(
      _blank,
      (match) => values[_key(match[1]!)] ?? match[0]!,
    );
  }

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
}
