import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/config/app_config.dart';

AppConfig buildConfig({
  String apiBaseUrl = 'https://api.example.test',
  String supabaseUrl = 'https://project.supabase.co',
  String supabasePublishableKey = 'sb_publishable_test',
}) {
  return AppConfig(
    apiBaseUrl: apiBaseUrl,
    supabaseUrl: supabaseUrl,
    supabasePublishableKey: supabasePublishableKey,
  );
}

Matcher throwsStateErrorContaining(String key) {
  return throwsA(
    isA<StateError>().having(
      (error) => error.message,
      'message',
      contains(key),
    ),
  );
}

void main() {
  test('current matches config/dev.json', () {
    final json = jsonDecode(
      File('config/dev.json').readAsStringSync(),
    ) as Map<String, dynamic>;

    expect(AppConfig.current.apiBaseUrl, json[AppConfig.apiBaseUrlKey]);
    expect(AppConfig.current.supabaseUrl, json[AppConfig.supabaseUrlKey]);
    expect(
      AppConfig.current.supabasePublishableKey,
      json[AppConfig.supabasePublishableKeyKey],
    );
  });

  for (final env in ['dev', 'prod']) {
    test('config/$env.json has all required keys and valid values', () {
      final json = jsonDecode(
        File('config/$env.json').readAsStringSync(),
      ) as Map<String, dynamic>;

      expect(json.keys, containsAll(AppConfig.requiredKeys));

      AppConfig(
        apiBaseUrl: json[AppConfig.apiBaseUrlKey] as String,
        supabaseUrl: json[AppConfig.supabaseUrlKey] as String,
        supabasePublishableKey:
            json[AppConfig.supabasePublishableKeyKey] as String,
      );
    });
  }

  group('rejects missing or blank values', () {
    test('apiBaseUrl', () {
      expect(
        () => buildConfig(apiBaseUrl: ''),
        throwsStateErrorContaining(AppConfig.apiBaseUrlKey),
      );
      expect(
        () => buildConfig(apiBaseUrl: '   '),
        throwsStateErrorContaining(AppConfig.apiBaseUrlKey),
      );
    });

    test('supabaseUrl', () {
      expect(
        () => buildConfig(supabaseUrl: ''),
        throwsStateErrorContaining(AppConfig.supabaseUrlKey),
      );
      expect(
        () => buildConfig(supabaseUrl: '   '),
        throwsStateErrorContaining(AppConfig.supabaseUrlKey),
      );
    });

    test('supabasePublishableKey', () {
      expect(
        () => buildConfig(supabasePublishableKey: ''),
        throwsStateErrorContaining(AppConfig.supabasePublishableKeyKey),
      );
      expect(
        () => buildConfig(supabasePublishableKey: '   '),
        throwsStateErrorContaining(AppConfig.supabasePublishableKeyKey),
      );
    });
  });

  group('rejects invalid URLs', () {
    test('apiBaseUrl and supabaseUrl', () {
      const invalidUrls = [
        'not a url',
        'ftp://example.test',
        'https://',
        'http://',
        'https://user:pass@example.test',
        'http://example.test',
      ];
      final fields = <String, AppConfig Function(String)>{
        AppConfig.apiBaseUrlKey: (value) => buildConfig(apiBaseUrl: value),
        AppConfig.supabaseUrlKey: (value) => buildConfig(supabaseUrl: value),
      };

      for (final field in fields.entries) {
        for (final value in invalidUrls) {
          expect(
            () => field.value(value),
            throwsStateErrorContaining(field.key),
            reason: '${field.key}: $value',
          );
        }
      }
    });

    test('allows http only on loopback hosts', () {
      for (final value in [
        'http://127.0.0.1:8080',
        'http://localhost:8080',
        'http://[::1]:8080',
      ]) {
        expect(buildConfig(apiBaseUrl: value).apiBaseUrl, value, reason: value);
      }
    });
  });

  test('rejects secret or non-publishable Supabase keys', () {
    for (final value in [
      'sb_secret_test',
      'sb_publishable_',
      'eyJhbGciOiJIUzI1NiJ9.test',
    ]) {
      expect(
        () => buildConfig(supabasePublishableKey: value),
        throwsStateErrorContaining(AppConfig.supabasePublishableKeyKey),
        reason: value,
      );
    }
  });
}
