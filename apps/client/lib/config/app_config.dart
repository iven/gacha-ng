class AppConfig {
  AppConfig({
    required String apiBaseUrl,
    required String supabaseUrl,
    required String supabasePublishableKey,
  }) : apiBaseUrl = _requireUrl(apiBaseUrlKey, apiBaseUrl),
       supabaseUrl = _requireUrl(supabaseUrlKey, supabaseUrl),
       supabasePublishableKey = _requirePublishableKey(supabasePublishableKey);

  static const apiBaseUrlKey = 'API_BASE_URL';
  static const supabaseUrlKey = 'SUPABASE_URL';
  static const supabasePublishableKeyKey = 'SUPABASE_PUBLISHABLE_KEY';

  static const requiredKeys = [
    apiBaseUrlKey,
    supabaseUrlKey,
    supabasePublishableKeyKey,
  ];

  static final AppConfig current = AppConfig.fromEnvironment();

  factory AppConfig.fromEnvironment() {
    return AppConfig(
      apiBaseUrl: const String.fromEnvironment(apiBaseUrlKey),
      supabaseUrl: const String.fromEnvironment(supabaseUrlKey),
      supabasePublishableKey: const String.fromEnvironment(
        supabasePublishableKeyKey,
      ),
    );
  }

  final String apiBaseUrl;
  final String supabaseUrl;
  final String supabasePublishableKey;

  static String _requireNonEmpty(String key, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw StateError('Missing client config: $key');
    }
    return trimmed;
  }

  static String _requireUrl(String key, String value) {
    final trimmed = _requireNonEmpty(key, value);
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) {
      throw StateError('Invalid client config: $key must have a host');
    }
    if (uri.userInfo.isNotEmpty) {
      throw StateError('Invalid client config: $key must not have user info');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') {
      return trimmed;
    }
    if (scheme == 'http' && _isLoopbackHost(uri.host)) {
      return trimmed;
    }
    throw StateError(
      'Invalid client config: $key must use https (http is allowed only for loopback hosts)',
    );
  }

  static String _requirePublishableKey(String value) {
    final trimmed = _requireNonEmpty(supabasePublishableKeyKey, value);
    if (trimmed.startsWith('sb_secret_')) {
      throw StateError(
        'Invalid client config: $supabasePublishableKeyKey must not be a secret key',
      );
    }
    const prefix = 'sb_publishable_';
    if (!trimmed.startsWith(prefix) || trimmed.length == prefix.length) {
      throw StateError(
        'Invalid client config: $supabasePublishableKeyKey must be a publishable key',
      );
    }
    return trimmed;
  }

  static bool _isLoopbackHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == '127.0.0.1' ||
        normalized == 'localhost' ||
        normalized == '::1';
  }
}
