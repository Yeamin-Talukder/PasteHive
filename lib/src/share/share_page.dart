import 'dart:convert';

/// How a phone's browser can show something.
enum ShareKind { picture, video, audio, pdf, plain, other, folder, text }

/// One thing on the page.
class SharePageItem {
  const SharePageItem({
    required this.index,
    required this.name,
    required this.kind,
    this.size,
    this.text,
  });

  final int index;
  final String name;
  final ShareKind kind;

  /// In bytes; null when it is not known.
  final int? size;

  /// For [ShareKind.text].
  final String? text;

  String get link => 'f/$index/${Uri.encodeComponent(name)}';
}

/// What a file is sent as, and how it can be shown. Whatever could run code
/// in the browser, such as a web page or an SVG, is only ever downloaded.
(String, ShareKind) shareTypeOf(String name) {
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return switch (extension) {
    'png' => ('image/png', ShareKind.picture),
    'jpg' || 'jpeg' => ('image/jpeg', ShareKind.picture),
    'gif' => ('image/gif', ShareKind.picture),
    'webp' => ('image/webp', ShareKind.picture),
    'bmp' => ('image/bmp', ShareKind.picture),
    'heic' || 'heif' => ('image/heic', ShareKind.picture),
    'avif' => ('image/avif', ShareKind.picture),
    'mp4' || 'm4v' => ('video/mp4', ShareKind.video),
    'mov' => ('video/quicktime', ShareKind.video),
    'webm' => ('video/webm', ShareKind.video),
    'mp3' => ('audio/mpeg', ShareKind.audio),
    'm4a' || 'aac' => ('audio/mp4', ShareKind.audio),
    'wav' => ('audio/wav', ShareKind.audio),
    'ogg' => ('audio/ogg', ShareKind.audio),
    'flac' => ('audio/flac', ShareKind.audio),
    'pdf' => ('application/pdf', ShareKind.pdf),
    'txt' ||
    'md' ||
    'csv' ||
    'log' ||
    'json' ||
    'yaml' ||
    'yml' => ('text/plain; charset=utf-8', ShareKind.plain),
    _ => ('application/octet-stream', ShareKind.other),
  };
}

/// A size as people write it.
String describeSize(int bytes) {
  if (bytes < 1000) return '$bytes bytes';
  var value = bytes / 1000;
  for (final unit in const ['KB', 'MB', 'GB']) {
    if (value < 999.95 || unit == 'GB') {
      return '${value.toStringAsFixed(value < 10 ? 1 : 0)} $unit';
    }
    value /= 1000;
  }
  return '';
}

const _escape = HtmlEscape();

/// The page a phone opens. It needs nothing from elsewhere, and works
/// without its script, which only copies texts.
String buildSharePage(
  List<SharePageItem> items, {
  required String from,
  required String nonce,
}) {
  final body = StringBuffer();
  for (final item in items) {
    final name = _escape.convert(item.name);
    final link = _escape.convert(item.link);
    final what = switch (item.kind) {
      ShareKind.text => 'Text',
      ShareKind.folder => 'Folder, downloads as a zip',
      _ => item.size == null ? 'File' : describeSize(item.size!),
    };
    body.write('<li>');
    switch (item.kind) {
      case ShareKind.picture:
        body.write(
          '<a href="$link"><img src="$link" alt="$name" loading="lazy"></a>',
        );
      case ShareKind.video:
        body.write(
          '<video src="$link" controls playsinline preload="metadata"></video>',
        );
      case ShareKind.audio:
        body.write('<audio src="$link" controls preload="none"></audio>');
      case ShareKind.text:
        body.write('<pre>${_escape.convert(item.text!)}</pre>');
      case ShareKind.pdf ||
          ShareKind.plain ||
          ShareKind.other ||
          ShareKind.folder:
        break;
    }
    if (item.kind == ShareKind.text) {
      body.write(
        '<div class="row"><span class="name"><small>$what</small></span>'
        '<button type="button">Copy</button></div>',
      );
    } else {
      final viewable = switch (item.kind) {
        ShareKind.picture ||
        ShareKind.video ||
        ShareKind.pdf ||
        ShareKind.plain => true,
        _ => false,
      };
      body
        ..write('<div class="row${viewable ? ' two' : ''}">')
        ..write('<span class="name">$name')
        ..write('<small>$what</small></span>');
      if (viewable) body.write('<a class="button" href="$link">View</a>');
      body.write(
        '<a class="button main" href="$link?download" download>Download</a>'
        '</div>',
      );
    }
    body.write('</li>');
  }
  final count = items.length == 1 ? 'One item' : '${items.length} items';
  final all = items.length > 1
      ? '<a class="button main all" href="all.zip" download>'
            'Download All as a Zip</a>'
      : '';
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<meta name="color-scheme" content="light dark">
<title>PasteHive: $count</title>
<style nonce="$nonce">
:root { --bg:#f2f2f7; --card:#fff; --text:#111; --dim:#63636a; --fill:#e6e6eb; --accent:#0066d6 }
@media (prefers-color-scheme: dark) { :root { --bg:#0b0b0d; --card:#1c1c1f; --text:#f4f4f6; --dim:#a2a2aa; --fill:#303035; --accent:#0a6fe0 } }
* { box-sizing: border-box }
body { margin:0; background:var(--bg); color:var(--text); font:17px/1.4 -apple-system, system-ui, "Segoe UI", Roboto, sans-serif }
main { max-width:640px; margin:0 auto; padding:24px 16px 48px }
h1 { font-size:26px; line-height:1.2; margin:0 0 4px }
p { color:var(--dim); margin:0 0 20px; font-size:15px }
ul { list-style:none; margin:0; padding:0; display:grid; gap:14px }
li { background:var(--card); border-radius:18px; overflow:hidden }
img, video { display:block; width:100%; max-height:70vh; object-fit:contain; background:#000 }
audio { display:block; width:calc(100% - 24px); margin:14px 12px 0 }
pre { margin:0; padding:16px 16px 4px; white-space:pre-wrap; overflow-wrap:anywhere; font:inherit; max-height:60vh; overflow:auto }
.row { display:flex; flex-wrap:wrap; align-items:center; gap:8px; padding:12px 12px 12px 16px }
.two .button { flex:1; text-align:center }
.name { flex:1 1 140px; min-width:0; overflow-wrap:anywhere; font-weight:600 }
.two .name { flex-basis:100% }
small { display:block; color:var(--dim); font-weight:400; font-size:14px }
.button, button { display:inline-block; border:0; border-radius:22px; padding:11px 18px; font:600 16px/1.3 inherit; font-family:inherit; text-decoration:none; background:var(--fill); color:var(--text) }
.main { background:var(--accent); color:#fff }
.all { display:block; text-align:center; margin:0 0 20px; padding:14px }
</style>
</head>
<body>
<main>
<h1>$count for you</h1>
<p>From ${_escape.convert(from)}, straight over your network with PasteHive. This page works until sharing stops there.</p>
$all
<ul>
$body
</ul>
</main>
<script nonce="$nonce">
document.addEventListener('click', function (event) {
  var button = event.target.closest('button');
  if (!button) return;
  var range = document.createRange();
  range.selectNodeContents(button.closest('li').querySelector('pre'));
  var selection = getSelection();
  selection.removeAllRanges();
  selection.addRange(range);
  if (document.execCommand('copy')) {
    button.textContent = 'Copied';
    setTimeout(function () { button.textContent = 'Copy'; }, 1500);
  }
});
</script>
</body>
</html>
''';
}
