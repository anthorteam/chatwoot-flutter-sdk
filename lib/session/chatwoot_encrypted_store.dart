import 'package:hive_ce/hive_ce.dart';

/// Optional, encrypted key/value storage for data the host app decides to keep
/// on disk, e.g. a message history (F8).
///
/// The AES-256 key is injected by the caller (it never lives in the box), so
/// the host app keeps it in its own secure storage. Values are strings (JSON
/// is up to the caller). Keys are stored in clear by Hive: never use a secret
/// or a personal identifier as key, hash it first.
///
/// {@category FlutterClientSdk}
class ChatwootEncryptedStore {
  final Box<String> _box;

  ChatwootEncryptedStore._(this._box);

  /// Length, in bytes, of the key [open] expects.
  static const int keyLength = 32;

  /// A new random key with [keyLength] bytes.
  static List<int> generateKey() => Hive.generateSecureKey();

  /// Opens (or creates) the box [name] inside [directoryPath], encrypted with
  /// [encryptionKey].
  ///
  /// With a different key than the one used to write the box, the previous
  /// content is not readable and is discarded by Hive's recovery.
  static Future<ChatwootEncryptedStore> open({
    required String directoryPath,
    required String name,
    required List<int> encryptionKey,
  }) async {
    if (encryptionKey.length != keyLength) {
      throw ArgumentError.value(
        encryptionKey.length,
        'encryptionKey',
        'must have $keyLength bytes',
      );
    }
    final box = await Hive.openBox<String>(
      name,
      path: directoryPath,
      encryptionCipher: HiveAesCipher(encryptionKey),
    );
    return ChatwootEncryptedStore._(box);
  }

  Iterable<String> get keys => _box.keys.map((key) => key.toString());

  String? read(String key) => _box.get(key);

  Future<void> write(String key, String value) => _box.put(key, value);

  Future<void> delete(String key) => _box.delete(key);

  Future<void> deleteAll(Iterable<String> keys) => _box.deleteAll(keys);

  Future<void> clear() async {
    await _box.clear();
  }

  /// Rewrites the file without the removed entries.
  Future<void> compact() => _box.compact();

  Future<void> close() => _box.close();
}
