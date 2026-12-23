import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:logging/logging.dart';

void main() {
  test('maps four log levels and passes record fields', () {
    final originalLevel = Logger.root.level;
    final records = <LogRecord>[];
    final subscription = Logger.root.onRecord.listen(records.add);
    addTearDown(() async {
      await subscription.cancel();
      Logger.root.level = originalLevel;
    });

    configureAppLogging(debugMode: true);
    final logger = AppLogger('TestLogger');
    final error = StateError('boom');
    final stackTrace = StackTrace.current;

    logger.debug('d');
    logger.info('i');
    logger.warning('w', error: error, stackTrace: stackTrace);
    logger.error('e', error: error, stackTrace: stackTrace);

    expect(records.map((record) => record.level).toList(), [
      Level.FINE,
      Level.INFO,
      Level.WARNING,
      Level.SEVERE,
    ]);
    expect(records.map((record) => record.message).toList(), [
      'd',
      'i',
      'w',
      'e',
    ]);
    expect(records.map((record) => record.loggerName).toSet(), {'TestLogger'});
    expect(records[0].error, isNull);
    expect(records[0].stackTrace, isNull);
    expect(records[1].error, isNull);
    expect(records[1].stackTrace, isNull);
    expect(records[2].error, same(error));
    expect(records[2].stackTrace, same(stackTrace));
    expect(records[3].error, same(error));
    expect(records[3].stackTrace, same(stackTrace));
  });
}
