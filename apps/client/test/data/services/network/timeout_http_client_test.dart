import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/network/network_timeouts.dart';
import 'package:gacha/data/services/network/timeout_http_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('uses the shared default timeout', () {
    final inner = MockClient((request) async => http.Response('', 200));
    final client = TimeoutHttpClient(inner);

    expect(client.timeout, defaultNetworkTimeout);
    expect(defaultNetworkTimeout, const Duration(seconds: 15));
    client.close();
  });

  test('times out while sending a request', () async {
    final pending = Completer<http.StreamedResponse>();
    final client = TimeoutHttpClient(
      MockClient.streaming((request, bodyStream) => pending.future),
      timeout: const Duration(milliseconds: 50),
    );
    addTearDown(client.close);

    await expectLater(
      client.get(Uri.parse('https://example.test/slow')),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('times out while reading a response body', () async {
    final controller = StreamController<List<int>>();
    addTearDown(controller.close);
    final client = TimeoutHttpClient(
      MockClient.streaming(
        (request, bodyStream) async =>
            http.StreamedResponse(controller.stream, 200, request: request),
      ),
      timeout: const Duration(milliseconds: 50),
    );
    addTearDown(client.close);

    await expectLater(
      client.get(Uri.parse('https://example.test/body')),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('returns responses that complete before the timeout', () async {
    final client = TimeoutHttpClient(
      MockClient((request) async => http.Response('ok', 200)),
      timeout: const Duration(seconds: 1),
    );
    addTearDown(client.close);

    final response = await client.get(Uri.parse('https://example.test/ok'));

    expect(response.statusCode, 200);
    expect(response.body, 'ok');
  });

  test('forwards close to the inner client', () {
    final inner = _RecordingClient();
    final client = TimeoutHttpClient(inner);

    client.close();

    expect(inner.closed, isTrue);
  });
}

class _RecordingClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw UnimplementedError();
  }

  @override
  void close() {
    closed = true;
  }
}
