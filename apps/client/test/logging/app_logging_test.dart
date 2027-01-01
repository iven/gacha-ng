import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:logging/logging.dart';

void preserveLoggingState() {
  final originalLevel = Logger.root.level;
  final originalDebugPrint = debugPrint;
  addTearDown(() {
    Logger.root.level = originalLevel;
    debugPrint = originalDebugPrint;
  });
}

List<String> captureDebugPrint() {
  final outputs = <String>[];
  debugPrint = (String? message, {int? wrapWidth}) {
    outputs.add(message ?? '');
  };
  return outputs;
}

void main() {
  test('debug mode enables all four levels', () {
    preserveLoggingState();
    configureAppLogging(debugMode: true);
    final records = <LogRecord>[];
    final subscription = Logger.root.onRecord.listen(records.add);
    addTearDown(subscription.cancel);
    final logger = AppLogger('DebugLogger');

    logger.debug('d');
    logger.info('i');
    logger.warning('w');
    logger.error('e');

    expect(Logger.root.level, Level.ALL);
    expect(records.map((record) => record.level).toList(), [
      Level.FINE,
      Level.INFO,
      Level.WARNING,
      Level.SEVERE,
    ]);
  });

  test('non-debug mode filters levels and formats console output', () {
    preserveLoggingState();
    final outputs = captureDebugPrint();
    configureAppLogging(debugMode: false);
    final records = <LogRecord>[];
    final subscription = Logger.root.onRecord.listen(records.add);
    addTearDown(subscription.cancel);
    final logger = AppLogger('ReleaseLogger');

    logger.debug('d');
    logger.info('i');
    logger.warning('w');
    logger.error('e');

    expect(Logger.root.level, Level.WARNING);
    expect(records.map((record) => record.level).toList(), [
      Level.WARNING,
      Level.SEVERE,
    ]);
    expect(outputs, hasLength(2));
    expect(
      outputs[0],
      matches(
        RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)? \[WARNING\] '
          r'ReleaseLogger: w$',
        ),
      ),
    );
    expect(
      outputs[1],
      matches(
        RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)? \[SEVERE\] '
          r'ReleaseLogger: e$',
        ),
      ),
    );
  });

  test('non-debug output appends stack traces and omits error objects', () {
    preserveLoggingState();
    final outputs = captureDebugPrint();
    configureAppLogging(debugMode: false);
    final logger = AppLogger('FormatLogger');
    final stackTrace = StackTrace.fromString('#0 Example.run (file.dart:1:1)');

    logger.warning(
      'failed',
      error: 'secret-error-with-trace',
      stackTrace: stackTrace,
    );
    logger.error('failed', error: 'secret-error-without-trace');

    expect(outputs, hasLength(2));
    final withTrace = outputs[0];
    expect(
      withTrace,
      matches(
        RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)? \[WARNING\] '
          r'FormatLogger: failed\n#0 Example\.run \(file\.dart:1:1\)$',
        ),
      ),
    );
    expect(withTrace, isNot(contains('secret-error')));
    expect(withTrace, isNot(contains('null')));

    final withoutTrace = outputs[1];
    expect(
      withoutTrace,
      matches(
        RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)? \[SEVERE\] '
          r'FormatLogger: failed$',
        ),
      ),
    );
    expect(withoutTrace, isNot(contains('secret-error')));
    expect(withoutTrace, isNot(contains('null')));
  });

  test('reconfiguring replaces the root subscription', () {
    preserveLoggingState();
    final outputs = captureDebugPrint();
    configureAppLogging(debugMode: false);
    configureAppLogging(debugMode: false);

    AppLogger('ReconfigureLogger').warning('once');

    expect(outputs, hasLength(1));
    expect(outputs.single, endsWith(' [WARNING] ReconfigureLogger: once'));
  });

  test('switching modes cancels the old output subscription', () {
    preserveLoggingState();
    final outputs = captureDebugPrint();
    configureAppLogging(debugMode: false);
    configureAppLogging(debugMode: true);

    AppLogger('SwitchLogger').warning('after switch');

    expect(Logger.root.level, Level.ALL);
    expect(outputs, isEmpty);
  });

  test('drops supabase logs below warning while keeping other loggers', () {
    preserveLoggingState();
    final outputs = captureDebugPrint();
    configureAppLogging(debugMode: false);
    Logger.root.level = Level.ALL;

    Logger('supabase').fine('sdk fine');
    Logger('supabase.auth').finest(
      'Saving session: Session(accessToken: secret-access-token, '
      'refreshToken: secret-refresh-token)',
    );
    Logger('supabase.auth').info('sdk info');
    Logger('supabase.auth').warning('sdk warning');
    Logger('supabase.other').severe('sdk severe');
    AppLogger('AppLogger').info('app info');
    AppLogger('supabaseish').info('app info with similar name');

    expect(outputs, hasLength(4));
    expect(outputs[0], contains('supabase.auth: sdk warning'));
    expect(outputs[1], contains('supabase.other: sdk severe'));
    expect(outputs[2], contains('AppLogger: app info'));
    expect(outputs[3], contains('supabaseish: app info with similar name'));
    final combined = outputs.join('\n');
    expect(combined, isNot(contains('Saving session')));
    expect(combined, isNot(contains('sdk fine')));
    expect(combined, isNot(contains('sdk info')));
    expect(combined, isNot(contains('secret-access-token')));
    expect(combined, isNot(contains('secret-refresh-token')));
  });
}
