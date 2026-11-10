import 'dart:convert';
import 'dart:io';

import 'package:chatwoot_client_sdk/chatwoot_session.dart';
import 'package:flutter_test/flutter_test.dart';

String _bytesUnder(Directory dir) => dir
    .listSync(recursive: true)
    .whereType<File>()
    .map((f) => latin1.decode(f.readAsBytesSync()))
    .join();

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('cw_store_'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('F8: values are encrypted with the injected key', () async {
    final key = ChatwootEncryptedStore.generateKey();
    final store = await ChatwootEncryptedStore.open(
      directoryPath: dir.path,
      name: 'history',
      encryptionKey: key,
    );
    await store.write('k1', 'secret text 123');
    expect(store.read('k1'), 'secret text 123');
    await store.close();

    expect(_bytesUnder(dir), isNot(contains('secret text 123')));

    final reopened = await ChatwootEncryptedStore.open(
      directoryPath: dir.path,
      name: 'history',
      encryptionKey: key,
    );
    expect(reopened.read('k1'), 'secret text 123');
    await reopened.close();
  });

  test('another key does not read the content', () async {
    final store = await ChatwootEncryptedStore.open(
      directoryPath: dir.path,
      name: 'history',
      encryptionKey: ChatwootEncryptedStore.generateKey(),
    );
    await store.write('k1', 'secret text 123');
    await store.close();

    String? value;
    try {
      final other = await ChatwootEncryptedStore.open(
        directoryPath: dir.path,
        name: 'history',
        encryptionKey: ChatwootEncryptedStore.generateKey(),
      );
      value = other.read('k1');
      await other.close();
    } catch (_) {
      value = null;
    }
    expect(value, isNot('secret text 123'));
  });

  test('a key with the wrong length is refused', () async {
    await expectLater(
      ChatwootEncryptedStore.open(
        directoryPath: dir.path,
        name: 'history',
        encryptionKey: <int>[1, 2, 3],
      ),
      throwsArgumentError,
    );
  });

  test('delete, deleteAll and clear', () async {
    final store = await ChatwootEncryptedStore.open(
      directoryPath: dir.path,
      name: 'history',
      encryptionKey: ChatwootEncryptedStore.generateKey(),
    );
    await store.write('a', '1');
    await store.write('b', '2');
    await store.write('c', '3');

    await store.delete('a');
    expect(store.keys.toSet(), <String>{'b', 'c'});
    await store.deleteAll(<String>['b']);
    expect(store.keys.toSet(), <String>{'c'});
    await store.clear();
    expect(store.keys, isEmpty);
    await store.close();
  });
}
