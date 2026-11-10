import 'dart:io';

import 'package:chatwoot_client_sdk/chatwoot_client.dart';
import 'package:chatwoot_client_sdk/chatwoot_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_http.dart';

const _session = ChatwootContactSession(
  baseUrl: 'https://chat.example.test',
  inboxIdentifier: 'inbox-1',
  contactIdentifier: 'source-1',
  pubsubToken: 'pubsub-1',
  conversationId: 42,
);

void main() {
  late Directory dir;
  late RecordingAdapter adapter;
  late Dio dio;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cw_session_');
    adapter = RecordingAdapter(
      (_) => const FakeResponse(200, <Object>[
        <String, dynamic>{'id': 1, 'content': 'hello'},
      ]),
    );
    dio = Dio()..httpClientAdapter = adapter;
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test(
    'F1: fromSession uses the injected Dio and never creates a contact',
    () async {
      final client = ChatwootClient.fromSession(
        session: _session,
        dio: dio,
        enablePersistence: false,
      );

      await client.loadMessages(42);

      expect(adapter.requests, hasLength(1));
      expect(
        adapter.requests.single.uri.path,
        '/public/api/v1/inboxes/inbox-1/contacts/source-1/conversations/42/messages',
      );
      expect(
        adapter.requests.where(
          (r) => r.method == 'POST' && r.uri.path.endsWith('/contacts'),
        ),
        isEmpty,
      );
      expect(client.session.conversationId, 42);
    },
  );

  test('persistence disabled writes nothing, even with a store', () async {
    final store = await ChatwootEncryptedStore.open(
      directoryPath: dir.path,
      name: 'disabled',
      encryptionKey: ChatwootEncryptedStore.generateKey(),
    );
    addTearDown(store.close);
    final client = ChatwootClient.fromSession(
      session: _session,
      dio: dio,
      enablePersistence: false,
      store: store,
    );

    await client.loadMessages(42);

    expect(store.keys, isEmpty);
    expect(client.persistedMessages(42), isEmpty);
  });

  test('F8: persistence enabled keeps the loaded messages encrypted', () async {
    final store = await ChatwootEncryptedStore.open(
      directoryPath: dir.path,
      name: 'enabled',
      encryptionKey: ChatwootEncryptedStore.generateKey(),
    );
    addTearDown(store.close);
    final client = ChatwootClient.fromSession(
      session: _session,
      dio: dio,
      store: store,
    );

    await client.loadMessages(42);

    expect(client.persistedMessages(42).single['content'], 'hello');
    await client.clearPersistedData();
    expect(client.persistedMessages(42), isEmpty);
  });

  test('createCable targets the session base url and token', () {
    final cable = ChatwootClient.fromSession(
      session: _session,
      dio: dio,
    ).createCable();
    addTearDown(cable.close);

    expect(cable.url.toString(), 'wss://chat.example.test/cable');
    expect(cable.pubsubToken, 'pubsub-1');
  });
}
