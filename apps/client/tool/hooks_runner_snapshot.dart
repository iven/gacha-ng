// Copies, rewrites and validates a `.dart_tool/hooks_runner` snapshot.
//
// Only uses `dart:io` so it can run before `flutter pub get`.
import 'dart:convert';
import 'dart:io';

const String _worktreeHooksRunnerMarker = '/.dart_tool/hooks_runner/';

class HooksRunnerSnapshotException implements Exception {
  HooksRunnerSnapshotException(this.message);

  final String message;

  @override
  String toString() => 'HooksRunnerSnapshotException: $message';
}

/// Copies [source] into [destination], preserving file modification times.
///
/// Symbolic links are skipped.
void copySnapshot(Directory source, Directory destination) {
  destination.createSync(recursive: true);
  for (final entity in source.listSync(followLinks: false)) {
    if (entity is Link) {
      continue;
    }
    final targetPath = '${destination.path}/${_baseName(entity.path)}';
    if (entity is Directory) {
      copySnapshot(entity, Directory(targetPath));
    } else if (entity is File) {
      entity.copySync(targetPath);
      File(targetPath).setLastModifiedSync(entity.lastModifiedSync());
    }
  }
}

/// Replaces [sourceRoot] with [targetRoot] in text files under [snapshot].
///
/// Binary files containing NUL bytes and symbolic links are skipped.
void rewriteSnapshotRoots(
  Directory snapshot, {
  required String sourceRoot,
  required String targetRoot,
}) {
  final from = _normalizeRoot(sourceRoot);
  final to = _normalizeRoot(targetRoot);
  if (from == to) {
    return;
  }
  for (final entity in snapshot.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) {
      continue;
    }
    final bytes = entity.readAsBytesSync();
    if (bytes.contains(0)) {
      continue;
    }
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      continue;
    }
    if (!text.contains(from)) {
      continue;
    }
    final modified = entity.lastModifiedSync();
    entity.writeAsStringSync(text.replaceAll(from, to), flush: true);
    entity.setLastModifiedSync(modified);
  }
}

/// Replaces [target] with [replacement], backing up an existing [target]
/// beside it and restoring the backup if the swap fails.
///
/// Deletes the backup after a successful swap.
void replaceDirectory(Directory replacement, Directory target) {
  final backup = target.existsSync()
      ? Directory(
          uniquePath(
            Directory(target.parent.path),
            '${_baseName(target.path)}.old',
          ),
        )
      : null;
  if (backup != null) {
    target.renameSync(backup.path);
  }
  try {
    replacement.renameSync(target.path);
  } on Object {
    if (backup != null) {
      backup.renameSync(target.path);
    }
    rethrow;
  }
  if (backup != null) {
    deleteDirectoryIfExists(backup);
  }
}

/// Returns a unique path under [parent] starting with [prefix].
String uniquePath(Directory parent, String prefix) =>
    '${parent.path}/$prefix-$pid-${DateTime.now().microsecondsSinceEpoch}';

/// Deletes [directory] recursively, ignoring cleanup failures.
void deleteDirectoryIfExists(Directory directory) {
  if (!directory.existsSync()) {
    return;
  }
  try {
    directory.deleteSync(recursive: true);
  } on FileSystemException {
    // Leave cleanup failures for the next run.
  }
}

/// Checks JSON metadata and the hook outputs it records under [snapshot].
void validateSnapshot(Directory snapshot) {
  final files = <File>[];
  for (final entity in snapshot.listSync(recursive: true, followLinks: false)) {
    if (entity is File) {
      files.add(entity);
    }
  }
  for (final file in files) {
    if (file.path.endsWith('.json')) {
      _decodeJson(file);
    }
    if (_baseName(file.path) == 'input.json') {
      final output = File('${file.parent.path}/output.json');
      if (!output.existsSync()) {
        throw HooksRunnerSnapshotException(
          'missing output.json for ${file.path}',
        );
      }
    }
  }
  for (final file in files) {
    if (_baseName(file.path) == 'output.json') {
      _validateOutput(snapshot, file);
    }
  }
}

void _validateOutput(Directory snapshot, File file) {
  final decoded = _decodeJson(file);
  if (decoded is! Map<String, Object?>) {
    throw HooksRunnerSnapshotException('${file.path} is not a JSON object');
  }
  if (decoded['status'] != 'success') {
    throw HooksRunnerSnapshotException(
      '${file.path} has status ${decoded['status']}',
    );
  }
  _checkAssets(snapshot, decoded['assets']);
  final assetsForLinking = decoded['assets_for_linking'];
  if (assetsForLinking is Map<String, Object?>) {
    for (final assets in assetsForLinking.values) {
      _checkAssets(snapshot, assets);
    }
  }
}

void _checkAssets(Directory snapshot, Object? assets) {
  if (assets is! List<Object?>) {
    return;
  }
  for (final asset in assets) {
    if (asset is! Map<String, Object?>) {
      continue;
    }
    if (asset['type'] != 'code_assets/code') {
      continue;
    }
    final encoding = asset['encoding'];
    if (encoding is! Map<String, Object?>) {
      throw HooksRunnerSnapshotException('code asset is missing encoding');
    }
    final outputPath = encoding['file'];
    if (outputPath is! String) {
      throw HooksRunnerSnapshotException('code asset is missing file');
    }
    _checkOutputFile(snapshot, outputPath);
  }
}

void _checkOutputFile(Directory snapshot, String recordedPath) {
  final normalized = recordedPath.replaceAll('\\', '/');
  final markerIndex = normalized.indexOf(_worktreeHooksRunnerMarker);
  if (markerIndex < 0) {
    throw HooksRunnerSnapshotException(
      'output $recordedPath is outside hooks_runner',
    );
  }
  final relative = normalized.substring(
    markerIndex + _worktreeHooksRunnerMarker.length,
  );
  if (relative.isEmpty || relative.split('/').contains('..')) {
    throw HooksRunnerSnapshotException(
      'invalid output path $recordedPath in snapshot',
    );
  }
  final output = File('${snapshot.path}/$relative');
  if (!output.existsSync()) {
    throw HooksRunnerSnapshotException(
      'missing output file $recordedPath in snapshot',
    );
  }
}

Object? _decodeJson(File file) {
  try {
    return jsonDecode(file.readAsStringSync());
  } on FormatException catch (error) {
    throw HooksRunnerSnapshotException(
      'invalid JSON in ${file.path}: ${error.message}',
    );
  }
}

String _normalizeRoot(String root) {
  var normalized = root;
  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

String _baseName(String path) => path.substring(path.lastIndexOf('/') + 1);
