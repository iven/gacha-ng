import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

StreamSubscription<LogRecord>? _subscription;

void configureAppLogging({bool debugMode = kDebugMode}) {
  _subscription?.cancel();
  Logger.root.level = debugMode ? Level.ALL : Level.WARNING;
  _subscription = Logger.root.onRecord.listen((record) {
    if (!_shouldOutput(record)) return;
    if (debugMode) {
      _writeToDeveloperLog(record);
    } else {
      _writeToDebugPrint(record);
    }
  });
}

bool _shouldOutput(LogRecord record) {
  final name = record.loggerName;
  if (name != 'supabase' && !name.startsWith('supabase.')) return true;
  return record.level >= Level.WARNING;
}

void _writeToDeveloperLog(LogRecord record) {
  developer.log(
    record.message,
    name: record.loggerName,
    level: record.level.value,
    time: record.time,
    sequenceNumber: record.sequenceNumber,
    zone: record.zone,
    error: record.error,
    stackTrace: record.stackTrace,
  );
}

void _writeToDebugPrint(LogRecord record) {
  debugPrint(_formatConsoleRecord(record));
}

String _formatConsoleRecord(LogRecord record) {
  final buffer = StringBuffer()
    ..write(record.time.toIso8601String())
    ..write(' [${record.level.name}] ')
    ..write('${record.loggerName}: ')
    ..write(record.message);
  final stackTrace = record.stackTrace;
  if (stackTrace != null) {
    final text = stackTrace.toString().trimRight();
    if (text.isNotEmpty) {
      buffer
        ..write('\n')
        ..write(text);
    }
  }
  return buffer.toString();
}
