// Builds the Dart kernel for the Windows debug shell on Linux.
//
// Run from apps/client through `make build-client-windows-kernel`.
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final stopwatch = Stopwatch()..start();
  try {
    await _build();
  } on Object catch (error) {
    _cleanOutput();
    stderr.writeln('build_windows_kernel: $error');
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'Finished in ${(stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
  );
}

Future<void> _build() async {
  final projectDir = Directory.current;
  final outputDir = Directory('${projectDir.path}/build/windows-kernel');
  if (outputDir.existsSync()) {
    outputDir.deleteSync(recursive: true);
  }
  outputDir.createSync(recursive: true);

  final defines = _readDartDefines(File('${projectDir.path}/config/prod.json'));
  final assembleStartedAt = DateTime.now();
  // `flutter assemble` decodes each --dart-define value from base64
  // (decodeDartDefines); its --help shows `<foo=bar>`, which does not match
  // the implementation. --dart-define-from-file is not supported there. Do
  // not use `flutter build bundle`: it runs LinkHooks for windows-x64 on
  // Linux and fails looking for %PROGRAMFILES(X86)%.
  final assemble = await Process.start(
    'flutter',
    [
      'assemble',
      '--output=build/windows-kernel',
      '-dTargetPlatform=windows-x64',
      '-dBuildMode=debug',
      '-dTargetFile=lib/main.dart',
      '-dTrackWidgetCreation=true',
      ...defines,
      'kernel_snapshot_program',
    ],
    workingDirectory: projectDir.path,
    mode: ProcessStartMode.inheritStdio,
  );
  final assembleExitCode = await assemble.exitCode;
  if (assembleExitCode != 0) {
    throw StateError('flutter assemble exited with code $assembleExitCode');
  }

  // Flutter skips KernelSnapshot on a cache hit but still writes the current
  // `.last_build_id`, so an unchanged app.dill is valid. Read the build id
  // from this run's --output directory, not from a Linux build directory.
  final buildIdFile = File('${outputDir.path}/.last_build_id');
  if (!buildIdFile.existsSync()) {
    throw StateError('${buildIdFile.path} not found');
  }
  final buildId = buildIdFile.readAsStringSync().trim();
  if (buildId.isEmpty) {
    throw StateError('${buildIdFile.path} is empty');
  }
  final appDill = File(
    '${projectDir.path}/.dart_tool/flutter_build/$buildId/app.dill',
  );
  if (!appDill.existsSync() || appDill.lengthSync() == 0) {
    throw StateError('missing or empty kernel: ${appDill.path}');
  }
  final rewritten = !appDill.lastModifiedSync().isBefore(assembleStartedAt);

  final kernelBlob = appDill.copySync('${outputDir.path}/kernel_blob.bin');
  final version = await _flutterVersion(projectDir);
  final shortHash = _gitShortHash(projectDir);
  final gzFile = File(
    '${outputDir.path}/kernel_blob.bin-${version.flutterVersion}-$shortHash.gz',
  );
  await _gzip(kernelBlob, gzFile, outputDir);

  final versionFile = File('${outputDir.path}/flutter-version.txt');
  versionFile.writeAsStringSync(
    'flutterVersion=${version.flutterVersion}\n'
    'engineRevision=${version.engineRevision}\n',
    encoding: utf8,
    flush: true,
  );

  stdout.writeln('build id: $buildId');
  stdout.writeln(
    'app.dill: ${(appDill.lengthSync() / (1024 * 1024)).toStringAsFixed(1)} MB '
    '(rewritten: $rewritten)',
  );
  for (final file in [kernelBlob, gzFile, versionFile]) {
    stdout.writeln('output: ${file.path} (${file.lengthSync()} bytes)');
  }
}

List<String> _readDartDefines(File configFile) {
  final Object? decoded = jsonDecode(configFile.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    throw FormatException('${configFile.path} must be a JSON object');
  }
  final defines = <String>[];
  for (final entry in decoded.entries) {
    final value = entry.value;
    if (value is! String) {
      throw FormatException(
        '${configFile.path}: ${entry.key} must be a string',
      );
    }
    defines.add(
      '--dart-define=${base64.encode(utf8.encode('${entry.key}=$value'))}',
    );
  }
  return defines;
}

Future<({String flutterVersion, String engineRevision})> _flutterVersion(
  Directory projectDir,
) async {
  final result = await Process.run('flutter', [
    '--version',
    '--machine',
  ], workingDirectory: projectDir.path);
  if (result.exitCode != 0) {
    throw StateError(
      'flutter --version --machine exited with code ${result.exitCode}',
    );
  }
  final Object? output = result.stdout;
  if (output is! String) {
    throw StateError('flutter --version --machine returned no text');
  }
  final Object? decoded = jsonDecode(output);
  if (decoded is! Map<String, dynamic>) {
    throw FormatException(
      'flutter --version --machine did not return a JSON object',
    );
  }
  final flutterVersion = _requiredString(decoded, 'flutterVersion');
  final engineRevision = _requiredString(decoded, 'engineRevision');
  _rejectControlCharacters(flutterVersion, 'flutterVersion');
  _rejectControlCharacters(engineRevision, 'engineRevision');
  return (flutterVersion: flutterVersion, engineRevision: engineRevision);
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('flutter --version --machine is missing $key');
  }
  return value;
}

void _rejectControlCharacters(String value, String field) {
  for (final codeUnit in value.codeUnits) {
    if (codeUnit < 0x20 || codeUnit == 0x7f) {
      throw FormatException('$field contains control characters');
    }
  }
}

String _gitShortHash(Directory projectDir) {
  final result = Process.runSync('git', [
    'rev-parse',
    '--short',
    'HEAD',
  ], workingDirectory: projectDir.path);
  if (result.exitCode != 0) {
    throw StateError(
      'git rev-parse --short HEAD exited with code ${result.exitCode}',
    );
  }
  final Object? output = result.stdout;
  final hash = output is String ? output.trim() : '';
  if (hash.isEmpty) {
    throw StateError('git rev-parse --short HEAD returned no hash');
  }
  return hash;
}

Future<void> _gzip(File kernelBlob, File gzFile, Directory outputDir) async {
  final process = await Process.start('gzip', [
    '-1',
    '-c',
    kernelBlob.uri.pathSegments.last,
  ], workingDirectory: outputDir.path);
  final stderrFuture = process.stderr.transform(utf8.decoder).join();
  await process.stdout.pipe(gzFile.openWrite());
  final exitCode = await process.exitCode;
  final stderrText = await stderrFuture;
  if (exitCode != 0) {
    if (gzFile.existsSync()) {
      gzFile.deleteSync();
    }
    throw StateError('gzip exited with code $exitCode: ${stderrText.trim()}');
  }
}

void _cleanOutput() {
  final outputDir = Directory('build/windows-kernel');
  if (!outputDir.existsSync()) {
    return;
  }
  try {
    outputDir.deleteSync(recursive: true);
  } on FileSystemException {
    // Keep the original build error.
  }
}
