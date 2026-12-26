import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'objc.dart';
import 'ports.dart';

/// What this system has for finding the words in a picture; null when it has
/// nothing. Everything happens on this device.
PictureTextPort? systemPictureText() {
  if (Platform.isMacOS) return const MacPictureText();
  if (Platform.isWindows) return const WindowsPictureText();
  return null;
}

/// Apple's Vision framework.
class MacPictureText implements PictureTextPort {
  const MacPictureText();

  // It takes up to a second or so, and works while the caller waits: not
  // something to do on the thread that draws.
  @override
  Future<String?> read(String file) => Isolate.run(() => _read(file));

  static String? _read(String file) {
    DynamicLibrary.open('/System/Library/Frameworks/Vision.framework/Vision')
        .handle;
    return withPool(() {
      final request = _make('VNRecognizeTextRequest')
          .call0('init')
          .call0('autorelease');
      if (request == nullptr) return null;
      // Since macOS 13; without it only English is expected.
      const detect = 'setAutomaticallyDetectsLanguage:';
      if (respondsTo(request, detect)) request.callInt(detect, 1);

      final handler = _make('VNImageRequestHandler')
          .call2(
            'initWithURL:options:',
            classNamed('NSURL').call1('fileURLWithPath:', nsString(file)),
            classNamed('NSDictionary').call0('dictionary'),
          )
          .call0('autorelease');
      final done = handler.call2ForBool(
        'performRequests:error:',
        classNamed('NSArray').call1('arrayWithObject:', request),
        nullptr,
      );
      if (!done) return null;

      final results = request.call0('results');
      final lines = <String>[];
      for (var i = 0; i < results.callForInt('count'); i++) {
        final best = results
            .callInt('objectAtIndex:', i)
            .callInt('topCandidates:', 1)
            .call0('firstObject');
        if (dartString(best.call0('string')) case final line?) lines.add(line);
      }
      return lines.join('\n');
    });
  }

  static Id _make(String name) => classNamed(name).call0('alloc');
}

/// The text recognition that comes with Windows 10 and later.
///
/// It is only offered to WinRT programs; Windows PowerShell, which every
/// Windows has, is the shortest way there.
class WindowsPictureText implements PictureTextPort {
  const WindowsPictureText();

  static const _patience = Duration(seconds: 30);
  static const _fileVariable = 'PASTEHIVE_PICTURE';

  // Written without double quotes, which would not survive the command line.
  static const _script = r'''
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
  $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
function Await($operation, $type) {
  $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
  $task.Wait()
  $task.Result
}
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $engine) { exit 3 }
$file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($env:PASTEHIVE_PICTURE)) ([Windows.Storage.StorageFile])
$stream = Await ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
$decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
$bitmap = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
$result = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
$result.Lines | ForEach-Object { $_.Text }
''';

  @override
  Future<String?> read(String file) async {
    final process = await Process.start(
      'powershell.exe',
      const [
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        _script,
      ],
      // The path goes in apart from the script, so that nothing in a file
      // name can be taken for a command.
      environment: {_fileVariable: file.replaceAll('/', r'\')},
    );
    unawaited(process.stdin.close());
    unawaited(process.stderr.drain<void>());
    final output = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final code = await process.exitCode.timeout(
      _patience,
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    if (code != 0) return null;
    return (await output).replaceAll('\r\n', '\n').trim();
  }
}
