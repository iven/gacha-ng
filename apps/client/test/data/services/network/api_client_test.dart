import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/network/api_client.dart';
import 'package:gacha/data/services/network/api_exception.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';

Matcher apiException({
  required ApiExceptionKind kind,
  required String code,
  int? statusCode,
  Object? message,
  Object? retryAfter = _unset,
}) {
  var matcher = isA<ApiException>()
      .having((error) => error.kind, 'kind', kind)
      .having((error) => error.code, 'code', code)
      .having((error) => error.statusCode, 'statusCode', statusCode);
  if (message != null) {
    matcher = matcher.having((error) => error.message, 'message', message);
  }
  if (!identical(retryAfter, _unset)) {
    matcher = matcher.having(
      (error) => error.retryAfter,
      'retryAfter',
      retryAfter,
    );
  }
  return throwsA(matcher);
}

const _unset = Object();

String? headerValue(http.BaseRequest request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      return entry.value;
    }
  }
  return null;
}

int headerCount(http.BaseRequest request, String name) {
  return request.headers.keys
      .where((key) => key.toLowerCase() == name.toLowerCase())
      .length;
}

List<int> responseBodyBytes(Object? body) {
  return switch (body) {
    null => const <int>[],
    String() => utf8.encode(body),
    List<int>() => body,
    _ => utf8.encode(jsonEncode(body)),
  };
}

class _HangingClient extends http.BaseClient {
  _HangingClient({this.headersThenHang = false});

  final bool headersThenHang;
  final List<http.BaseRequest> requests = [];
  final Completer<void> triggerFired = Completer<void>();
  StreamController<List<int>>? _bodyController;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    final trigger = (request as http.AbortableRequest).abortTrigger;
    trigger?.then((_) {
      if (!triggerFired.isCompleted) {
        triggerFired.complete();
      }
    });
    if (headersThenHang) {
      _bodyController = StreamController<List<int>>();
      return Future.value(http.StreamedResponse(_bodyController!.stream, 200));
    }
    return Completer<http.StreamedResponse>().future;
  }

  Future<void> closeBody() async {
    await _bodyController?.close();
  }
}

class _ThrowingClient extends http.BaseClient {
  _ThrowingClient(this.error);

  final Object error;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return Future.error(error);
  }
}

class _StreamErrorClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final controller = StreamController<List<int>>();
    scheduleMicrotask(
      () => controller.addError(const SocketException('stream failed')),
    );
    return http.StreamedResponse(controller.stream, 200);
  }
}

class _AbortAwareClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final trigger = (request as http.AbortableRequest).abortTrigger;
    if (trigger != null) {
      await trigger;
    }
    throw http.RequestAbortedException(request.url);
  }
}

class _TrackingClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({'ok': true}))),
      200,
    );
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  group('URL, headers and body', () {
    test(
      'uses default Accept, disables redirects and joins base URL',
      () async {
        http.BaseRequest? seen;
        final client = ApiClient(
          baseUrl: 'https://api.example.test/',
          httpClient: MockClient((request) async {
            seen = request;
            return http.Response('{}', 200);
          }),
        );

        await client.get('cards');

        expect(seen, isNotNull);
        expect(seen!.method, 'GET');
        expect(seen!.url.toString(), 'https://api.example.test/cards');
        expect(seen!.followRedirects, isFalse);
        expect(headerValue(seen!, 'accept'), 'application/json');
        expect(headerValue(seen!, 'content-type'), isNull);
      },
    );

    test('keeps base URL path and encodes query parameters', () async {
      http.BaseRequest? seen;
      final client = ApiClient(
        baseUrl: 'https://api.example.test/api/',
        httpClient: MockClient((request) async {
          seen = request;
          return http.Response('{}', 200);
        }),
      );

      await client.get(
        '/cards',
        queryParameters: {'limit': '10', 'query': '卡 牌'},
      );

      expect(seen!.url.path, '/api/cards');
      expect(seen!.url.queryParameters, {'limit': '10', 'query': '卡 牌'});
      expect(seen!.url.query, contains('query=%E5%8D%A1+%E7%89%8C'));
    });

    test('merges custom headers with defaults and allows overriding', () async {
      http.BaseRequest? seen;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          seen = request;
          return http.Response('', 204);
        }),
      );

      await client.patch(
        'cards/1',
        body: {'front': 'x'},
        headers: {
          'Accept': 'application/vnd.gacha+json',
          'content-type': 'application/merge-patch+json',
          'X-Request-Id': 'abc',
        },
      );

      expect(headerValue(seen!, 'accept'), 'application/vnd.gacha+json');
      expect(
        headerValue(seen!, 'content-type'),
        'application/merge-patch+json',
      );
      expect(headerValue(seen!, 'x-request-id'), 'abc');
      expect(headerCount(seen!, 'accept'), 1);
      expect(headerCount(seen!, 'content-type'), 1);
    });

    test(
      'sends JSON body with UTF-8 content type for POST and PATCH',
      () async {
        final requests = <http.Request>[];
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: MockClient((request) async {
            requests.add(request);
            return http.Response('{}', 200);
          }),
        );

        final postBody = {
          'front': '你好',
          'tags': ['语言', '测试'],
        };
        await client.post('cards', body: postBody);
        final patchBody = {'front': '更新'};
        await client.patch('cards/1', body: patchBody);

        expect(requests.map((request) => request.method), ['POST', 'PATCH']);

        final postRequest = requests[0];
        expect(
          headerValue(postRequest, 'content-type'),
          'application/json; charset=utf-8',
        );
        expect(headerValue(postRequest, 'accept'), 'application/json');
        final expectedPostBytes = utf8.encode(jsonEncode(postBody));
        expect(postRequest.bodyBytes, expectedPostBytes);
        expect(postRequest.contentLength, expectedPostBytes.length);

        final patchRequest = requests[1];
        expect(
          headerValue(patchRequest, 'content-type'),
          'application/json; charset=utf-8',
        );
        expect(patchRequest.bodyBytes, utf8.encode(jsonEncode(patchBody)));
      },
    );

    test('does not set Content-Type when POST has no body', () async {
      http.BaseRequest? seen;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          seen = request;
          return http.Response('', 201);
        }),
      );

      await client.post('cards');

      expect(headerValue(seen!, 'content-type'), isNull);
    });

    test('supports DELETE with query parameters', () async {
      http.BaseRequest? seen;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          seen = request;
          return http.Response('', 204);
        }),
      );

      await client.delete('cards/1', queryParameters: {'force': 'true'});

      expect(seen!.method, 'DELETE');
      expect(
        seen!.url.toString(),
        'https://api.example.test/cards/1?force=true',
      );
    });
  });

  group('response decoding', () {
    test('decodes 2xx JSON object and list', () async {
      final responses = <Object?>[
        {'id': '1', 'front': '你好'},
        [1, 2, 3],
      ];
      var index = 0;
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          final body = responses[index++];
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );

      expect(await client.get('object'), responses[0]);
      expect(await client.get('list'), responses[1]);
    });

    test('returns null for empty 2xx responses', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async => http.Response('', 204)),
      );

      expect(await client.delete('cards/1'), isNull);

      final emptyOkClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async => http.Response('', 200)),
      );
      expect(await emptyOkClient.get('empty'), isNull);
    });

    test(
      'maps invalid UTF-8, JSON or whitespace to invalid_response',
      () async {
        final bodies = <List<int>>[
          [0xff, 0xfe],
          utf8.encode('{bad'),
          utf8.encode('   '),
        ];
        var index = 0;
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: MockClient((request) async {
            return http.Response.bytes(bodies[index++], 200);
          }),
        );

        for (var i = 0; i < bodies.length; i++) {
          await expectLater(
            client.get('x'),
            apiException(
              kind: ApiExceptionKind.response,
              code: 'invalid_response',
              statusCode: 200,
            ),
          );
        }
        expect(index, bodies.length);
      },
    );
  });

  group('server error responses', () {
    test('parses structured error and preserves status code', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({'code': 'card_not_found', 'message': '卡片不存在'}),
            ),
            404,
          );
        }),
      );

      await expectLater(
        client.get('cards/1'),
        apiException(
          kind: ApiExceptionKind.server,
          code: 'card_not_found',
          statusCode: 404,
          message: '卡片不存在',
          retryAfter: isNull,
        ),
      );
    });

    test('parses Retry-After seconds on 429', () async {
      for (final entry in <String, Duration>{
        '0': Duration.zero,
        '120': Duration(seconds: 120),
        ' 5 ': Duration(seconds: 5),
      }.entries) {
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({'code': 'rate_limited', 'message': 'too many'}),
              429,
              headers: {'retry-after': entry.key},
            );
          }),
        );

        await expectLater(
          client.get('cards'),
          apiException(
            kind: ApiExceptionKind.server,
            code: 'rate_limited',
            statusCode: 429,
            retryAfter: entry.value,
          ),
        );
      }
    });

    test('leaves retryAfter null for invalid or missing Retry-After', () async {
      final values = <String?>[
        null,
        '',
        '   ',
        'abc',
        '-1',
        '1.5',
        '+5',
        'Wed, 21 Oct 2015 07:28:00 GMT',
        '9223372036854775',
        '999999999999999999999999999999',
      ];
      for (final value in values) {
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: MockClient((request) async {
            return http.Response(
              jsonEncode({'code': 'rate_limited', 'message': 'too many'}),
              429,
              headers: value == null ? const {} : {'retry-after': value},
            );
          }),
        );

        await expectLater(
          client.get('cards'),
          apiException(
            kind: ApiExceptionKind.server,
            code: 'rate_limited',
            statusCode: 429,
            retryAfter: isNull,
          ),
        );
      }
    });

    test('ignores Retry-After on non-429 responses', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({'code': 'unavailable', 'message': 'try later'}),
            503,
            headers: {'retry-after': '30'},
          );
        }),
      );

      await expectLater(
        client.get('cards'),
        apiException(
          kind: ApiExceptionKind.server,
          code: 'unavailable',
          statusCode: 503,
          retryAfter: isNull,
        ),
      );
    });

    test('maps malformed error bodies to http_error', () async {
      final bodies = <Object?>[
        null,
        '',
        '[]',
        '{}',
        {'code': 1, 'message': 'bad'},
        {'code': '', 'message': 'bad'},
        {'code': 'x', 'message': ''},
        {'code': 'x'},
        {'message': 'bad'},
        {'code': 'x', 'message': 1},
        'not json',
      ];
      for (final body in bodies) {
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: MockClient((request) async {
            return http.Response.bytes(responseBodyBytes(body), 500);
          }),
        );

        await expectLater(
          client.get('cards'),
          apiException(
            kind: ApiExceptionKind.response,
            code: 'http_error',
            statusCode: 500,
            message: 'HTTP 500',
            retryAfter: isNull,
          ),
        );
      }
    });

    test('does not follow 3xx redirects or parse their body', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({'code': 'redirected', 'message': 'moved'}),
            302,
            headers: {'location': 'https://other.example.test/'},
          );
        }),
      );

      await expectLater(
        client.get('cards'),
        apiException(
          kind: ApiExceptionKind.response,
          code: 'http_error',
          statusCode: 302,
          message: 'HTTP 302',
          retryAfter: isNull,
        ),
      );
    });
  });

  group('transport errors, timeout and cancellation', () {
    test('maps ClientException to network', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: _ThrowingClient(http.ClientException('connection refused')),
      );

      await expectLater(
        client.get('cards'),
        apiException(
          kind: ApiExceptionKind.network,
          code: 'network',
          message: 'connection refused',
          retryAfter: isNull,
        ),
      );
    });

    test('maps non-ClientException transport failures to network', () async {
      final handshakeClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: _ThrowingClient(HandshakeException('TLS failed')),
      );
      await expectLater(
        handshakeClient.get('cards'),
        apiException(
          kind: ApiExceptionKind.network,
          code: 'network',
          message: contains('TLS failed'),
        ),
      );

      final streamClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: _StreamErrorClient(),
      );
      await expectLater(
        streamClient.get('cards'),
        apiException(
          kind: ApiExceptionKind.network,
          code: 'network',
          message: contains('stream failed'),
        ),
      );
    });

    test('does not catch programming errors as network errors', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: _ThrowingClient(StateError('programming error')),
      );

      await expectLater(client.get('cards'), throwsA(isA<StateError>()));
    });

    test('times out even when injected client ignores abort', () async {
      final httpClient = _HangingClient();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: httpClient,
        timeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        client.get('cards'),
        apiException(
          kind: ApiExceptionKind.timeout,
          code: 'timeout',
          message: contains('20 ms'),
        ),
      );
      await httpClient.triggerFired.future.timeout(const Duration(seconds: 1));
    });

    test(
      'times out when response headers arrive but body stream hangs',
      () async {
        final httpClient = _HangingClient(headersThenHang: true);
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: httpClient,
          timeout: const Duration(milliseconds: 20),
        );

        await expectLater(
          client.get('cards'),
          apiException(
            kind: ApiExceptionKind.timeout,
            code: 'timeout',
            message: contains('20 ms'),
          ),
        );
        await httpClient.triggerFired.future.timeout(
          const Duration(seconds: 1),
        );
        await httpClient.closeBody();
      },
    );

    test('cancels when caller abortTrigger completes', () async {
      final httpClient = _HangingClient();
      final abort = Completer<void>();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: httpClient,
        timeout: const Duration(seconds: 5),
      );

      final future = client.get('cards', abortTrigger: abort.future);
      scheduleMicrotask(abort.complete);

      await expectLater(
        future,
        apiException(
          kind: ApiExceptionKind.cancelled,
          code: 'cancelled',
          message: 'Request cancelled',
        ),
      );
      await httpClient.triggerFired.future.timeout(const Duration(seconds: 1));
    });

    test('treats abortTrigger error as cancellation', () async {
      final httpClient = _HangingClient();
      final abort = Completer<void>();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: httpClient,
        timeout: const Duration(seconds: 5),
      );

      final future = client.get('cards', abortTrigger: abort.future);
      scheduleMicrotask(() => abort.completeError(StateError('cancelled')));

      await expectLater(
        future,
        apiException(
          kind: ApiExceptionKind.cancelled,
          code: 'cancelled',
          message: 'Request cancelled',
        ),
      );
      await httpClient.triggerFired.future.timeout(const Duration(seconds: 1));
    });

    test(
      'maps RequestAbortedException from abort-aware client by cause',
      () async {
        final client = ApiClient(
          baseUrl: 'https://api.example.test',
          httpClient: _AbortAwareClient(),
          timeout: const Duration(seconds: 5),
        );
        final abort = Completer<void>();
        final future = client.get('cards', abortTrigger: abort.future);
        scheduleMicrotask(abort.complete);

        await expectLater(
          future,
          apiException(
            kind: ApiExceptionKind.cancelled,
            code: 'cancelled',
            message: 'Request cancelled',
          ),
        );
      },
    );

    test('completing abortTrigger after success has no side effect', () async {
      final abort = Completer<void>();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      );

      final result = await client.get('cards', abortTrigger: abort.future);
      expect(result, {'ok': true});

      abort.complete();
      await Future<void>.delayed(Duration.zero);
      expect(await client.get('cards'), {'ok': true});
    });

    test('close closes the underlying client', () {
      final httpClient = _TrackingClient();
      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: httpClient,
      );

      client.close();

      expect(httpClient.closed, isTrue);
    });
  });

  group('logging', () {
    late Level originalLevel;

    setUp(() {
      originalLevel = Logger.root.level;
    });

    tearDown(() {
      Logger.root.level = originalLevel;
    });

    test('logs success and cancellation at debug level', () async {
      configureAppLogging(debugMode: true);
      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);

      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      );
      expect(await client.get('cards'), {'ok': true});

      final httpClient = _HangingClient();
      final abort = Completer<void>();
      final cancelClient = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: httpClient,
        timeout: const Duration(seconds: 5),
      );
      final future = cancelClient.get('cards', abortTrigger: abort.future);
      scheduleMicrotask(abort.complete);
      await expectLater(
        future,
        apiException(
          kind: ApiExceptionKind.cancelled,
          code: 'cancelled',
          message: 'Request cancelled',
        ),
      );
      await httpClient.triggerFired.future.timeout(const Duration(seconds: 1));

      expect(records, hasLength(2));
      expect(records[0].level, Level.FINE);
      expect(records[0].loggerName, 'ApiClient');
      expect(records[0].message, 'GET /cards succeeded');
      expect(records[1].level, Level.FINE);
      expect(records[1].message, 'GET /cards cancelled');
    });

    const sensitiveValues = [
      'secret-path',
      'secret-fragment',
      'secret-query',
      'secret-header',
      'secret-body',
      'secret-message',
    ];

    ApiClient sensitiveFailureClient() {
      return ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'code': 'rate_limited',
              'message': 'too many secret-message',
            }),
            429,
          );
        }),
      );
    }

    Future<void> sendSensitiveRequest(ApiClient client) async {
      await expectLater(
        client.post(
          '/cards?raw=secret-path#secret-fragment',
          queryParameters: {'token': 'secret-query'},
          headers: {'Authorization': 'Bearer secret-header'},
          body: {'front': 'secret-body'},
        ),
        apiException(
          kind: ApiExceptionKind.server,
          code: 'rate_limited',
          statusCode: 429,
        ),
      );
    }

    test('logs failures without status code', () async {
      configureAppLogging(debugMode: true);
      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);

      final client = ApiClient(
        baseUrl: 'https://api.example.test',
        httpClient: _ThrowingClient(
          http.ClientException('secret-network-error'),
        ),
      );

      await expectLater(
        client.get('cards'),
        apiException(kind: ApiExceptionKind.network, code: 'network'),
      );

      expect(records, hasLength(1));
      final record = records.single;
      expect(record.level, Level.WARNING);
      expect(record.message, 'GET /cards failed: network/network');
      expect(record.error, isNull);
      expect(record.stackTrace, isNotNull);
    });

    test(
      'logs status failures without sensitive request data in debug mode',
      () async {
        configureAppLogging(debugMode: true);
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);

        await sendSensitiveRequest(sensitiveFailureClient());

        expect(records, hasLength(1));
        final record = records.single;
        expect(record.level, Level.WARNING);
        expect(record.loggerName, 'ApiClient');
        expect(
          record.message,
          'POST /cards failed: server/rate_limited (HTTP 429)',
        );
        expect(record.error, isNull);
        expect(record.stackTrace, isNotNull);
      },
    );

    test(
      'prints status failures through debugPrint without sensitive data',
      () async {
        final originalDebugPrint = debugPrint;
        addTearDown(() => debugPrint = originalDebugPrint);
        final outputs = <String>[];
        debugPrint = (String? message, {int? wrapWidth}) {
          outputs.add(message ?? '');
        };
        configureAppLogging(debugMode: false);

        await sendSensitiveRequest(sensitiveFailureClient());

        expect(outputs, hasLength(1));
        final output = outputs.single;
        expect(
          output,
          contains(
            ' [WARNING] ApiClient: POST /cards failed: '
            'server/rate_limited (HTTP 429)',
          ),
        );
        for (final secret in sensitiveValues) {
          expect(output, isNot(contains(secret)));
        }
      },
    );
  });

  test('ApiException toString includes kind, code and message', () {
    const error = ApiException(
      kind: ApiExceptionKind.server,
      code: 'rate_limited',
      message: 'too many',
      statusCode: 429,
      retryAfter: Duration(seconds: 2),
    );

    expect(error.toString(), 'ApiException(server, rate_limited): too many');
  });
}
