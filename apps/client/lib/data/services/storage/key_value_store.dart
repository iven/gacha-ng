/// A string key-value store.
///
/// Keys are lowercase ASCII identifiers separated by dots, such as
/// `auth.session`. Missing keys read as `null`; an empty string is a valid
/// stored value. A `null` read means no data is stored, while a thrown
/// exception means storage is unavailable.
///
/// Platform failures propagate as exceptions. On Android, secure storage reads
/// and writes clear corrupted data and retry, so a corrupted entry reads as
/// `null` and the next write recovers.
abstract interface class KeyValueStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}
