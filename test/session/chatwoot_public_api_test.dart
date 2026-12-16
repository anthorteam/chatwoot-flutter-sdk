import 'dart:convert';
import 'dart:io';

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

const _contactPath =
    'https://chat.example.test/public/api/v1/inboxes/inbox-1/contacts/source-1';

void main() {
  late RecordingAdapter adapter;
  late ChatwootPublicApi api;

  void answer(FakeResponse Function(RequestOptions o) respond) {
    adapter = RecordingAdapter(respond);
    api = ChatwootPublicApi(
      session: _session,
      dio: Dio()..httpClientAdapter = adapter,
    );
  }

  setUp(() => answer((_) => const FakeResponse(200, <String, dynamic>{})));

  Map<String, dynamic> jsonBody(int index) =>
      jsonDecode(utf8.decode(adapter.bodies[index])) as Map<String, dynamic>;

  group('F1 existing session', () {
    test(
      'every call uses the contact of the session and no Authorization',
      () async {
        answer((_) => const FakeResponse(200, <Object>[]));

        await api.listConversations();

        final request = adapter.requests.single;
        expect(request.method, 'GET');
        expect(request.uri.toString(), '$_contactPath/conversations');
        expect(
          request.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')),
        );
      },
    );

    test('creating a conversation sends custom_attributes', () async {
      answer((_) => const FakeResponse(200, <String, dynamic>{'id': 7}));

      final created = await api.createConversation(
        customAttributes: <String, dynamic>{'origin': 'help'},
      );

      expect(created['id'], 7);
      expect(adapter.requests.single.method, 'POST');
      expect(jsonBody(0), <String, dynamic>{
        'custom_attributes': <String, dynamic>{'origin': 'help'},
      });
    });

    test('sending a message carries content and echo_id', () async {
      await api.createMessage(42, content: 'hi', echoId: 'echo-1');

      expect(
        adapter.requests.single.uri.toString(),
        '$_contactPath/conversations/42/messages',
      );
      expect(jsonBody(0), <String, dynamic>{
        'content': 'hi',
        'echo_id': 'echo-1',
      });
    });

    test('history can be paged with before', () async {
      answer((_) => const FakeResponse(200, <Object>[]));

      await api.listMessages(42, before: 100);

      expect(adapter.requests.single.uri.queryParameters['before'], '100');
    });

    test('a list wrapped in payload is unwrapped', () async {
      answer(
        (_) => const FakeResponse(200, <String, dynamic>{
          'payload': <Object>[
            <String, dynamic>{'id': 1},
          ],
        }),
      );

      expect((await api.listMessages(42)).single['id'], 1);
    });
  });

  group('F2 resume a conversation by id', () {
    test('GET of the conversation returns its status', () async {
      answer(
        (_) => const FakeResponse(200, <String, dynamic>{
          'id': 42,
          'status': 'resolved',
        }),
      );

      final conversation = await api.getConversation(42);

      expect(
        adapter.requests.single.uri.toString(),
        '$_contactPath/conversations/42',
      );
      expect(conversation['status'], 'resolved');
    });
  });

  group('F3 CSAT', () {
    test('PATCH with rating and feedback_message', () async {
      await api.submitCsat(42, 60, rating: 4, feedbackMessage: 'fast');

      final request = adapter.requests.single;
      expect(request.method, 'PATCH');
      expect(
        request.uri.toString(),
        '$_contactPath/conversations/42/messages/60',
      );
      expect(jsonBody(0), <String, dynamic>{
        'submitted_values': <String, dynamic>{
          'csat_survey_response': <String, dynamic>{
            'rating': 4,
            'feedback_message': 'fast',
          },
        },
      });
    });

    test('feedback_message is omitted when null', () async {
      await api.submitCsat(42, 60, rating: 5);

      final response =
          (jsonBody(0)['submitted_values'] as Map)['csat_survey_response']
              as Map;
      expect(response.keys, <String>['rating']);
    });
  });

  group('F4 attachment', () {
    test('multipart with attachments[], echo_id and content', () async {
      final dir = Directory.systemTemp.createTempSync('cw_attach_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/receipt.pdf')..writeAsStringSync('%PDF-1');

      await api.createAttachmentMessage(
        42,
        filePath: file.path,
        echoId: 'echo-9',
        content: 'here it is',
      );

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.data, isA<FormData>());
      final form = request.data as FormData;
      expect(form.files.single.key, 'attachments[]');
      expect(form.files.single.value.filename, 'receipt.pdf');
      expect(Map<String, String>.fromEntries(form.fields), <String, String>{
        'echo_id': 'echo-9',
        'content': 'here it is',
      });
    });
  });

  group('F5 status, typing and last seen', () {
    test('toggle_status, toggle_typing and update_last_seen', () async {
      await api.toggleStatus(42);
      await api.toggleTyping(42, typing: true);
      await api.toggleTyping(42, typing: false);
      await api.updateLastSeen(42);

      expect(adapter.requests.map((r) => r.uri.path.split('/').last), <String>[
        'toggle_status',
        'toggle_typing',
        'toggle_typing',
        'update_last_seen',
      ]);
      expect(jsonBody(1), <String, dynamic>{'typing_status': 'on'});
      expect(jsonBody(2), <String, dynamic>{'typing_status': 'off'});
    });
  });

  group('F7 inbox', () {
    test('GET of the inbox without the contact', () async {
      answer(
        (_) => const FakeResponse(200, <String, dynamic>{
          'timezone': 'UTC',
          'working_hours_enabled': true,
        }),
      );

      final inbox = await api.getInbox();

      expect(
        adapter.requests.single.uri.toString(),
        'https://chat.example.test/public/api/v1/inboxes/inbox-1',
      );
      expect(inbox['working_hours_enabled'], isTrue);
    });
  });

  group('errors', () {
    test('HTTP failures become ChatwootApiException with the status', () async {
      answer((_) => const FakeResponse(404));

      await expectLater(
        api.listMessages(42),
        throwsA(
          isA<ChatwootApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.isContactInvalid, 'isContactInvalid', isTrue),
        ),
      );
    });

    test('a 500 is not an invalid contact', () async {
      answer((_) => const FakeResponse(500));

      await expectLater(
        api.getInbox(),
        throwsA(
          isA<ChatwootApiException>().having(
            (e) => e.isContactInvalid,
            'isContactInvalid',
            isFalse,
          ),
        ),
      );
    });
  });

  // DEV-4221 (SDD support/DEV-4221 §3 C3/C4, CA-7..CA-9): identity pair
  // `identifier` + `identifier_hash` required by Chatwoot 4.20.3 with HMAC
  // mandatory. WHY RED TODAY (compile-red): `ChatwootContactSession` has no
  // `identifier` / `identifierHash`.
  group('DEV-4221 identity pair', () {
    const hash =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    const paired = ChatwootContactSession(
      baseUrl: 'https://chat.example.test',
      inboxIdentifier: 'inbox-1',
      contactIdentifier: 'source-1',
      pubsubToken: 'pubsub-1',
      conversationId: 42,
      identifier: 'ident-1',
      identifierHash: hash,
    );
    const pair = <String, dynamic>{
      'identifier': 'ident-1',
      'identifier_hash': hash,
    };

    ChatwootPublicApi apiFor(
      ChatwootContactSession session, [
      FakeResponse Function(RequestOptions o)? respond,
    ]) {
      adapter = RecordingAdapter(
        respond ?? (_) => const FakeResponse(200, <String, dynamic>{}),
      );
      return ChatwootPublicApi(
        session: session,
        dio: Dio()..httpClientAdapter = adapter,
      );
    }

    FakeResponse listAnswer(RequestOptions _) =>
        const FakeResponse(200, <Object>[]);

    Map<String, String> query(int index) =>
        adapter.requests[index].uri.queryParameters;

    // C4: the pair goes ONLY where the route expects it.
    void expectNoQuery() =>
        expect(adapter.requests.single.uri.queryParameters, isEmpty);
    void expectNoBody() => expect(adapter.bodies.single, isEmpty);

    test('CA-7 listConversations carries the pair in the query', () async {
      await apiFor(paired, listAnswer).listConversations();

      expect(adapter.requests.single.method, 'GET');
      expect(
        adapter.requests.single.uri.path,
        '/public/api/v1/inboxes/inbox-1/contacts/source-1/conversations',
      );
      expect(query(0), <String, String>{
        'identifier': 'ident-1',
        'identifier_hash': hash,
      });
      expectNoBody();
    });

    test('CA-7 getConversation carries the pair in the query', () async {
      await apiFor(paired).getConversation(42);

      expect(adapter.requests.single.method, 'GET');
      expect(query(0), <String, String>{
        'identifier': 'ident-1',
        'identifier_hash': hash,
      });
      expectNoBody();
    });

    test('CA-7 listMessages with before carries before and the pair', () async {
      await apiFor(paired, listAnswer).listMessages(42, before: 100);

      expect(query(0), <String, String>{
        'before': '100',
        'identifier': 'ident-1',
        'identifier_hash': hash,
      });
      expectNoBody();
    });

    test('CA-7 listMessages without before carries only the pair', () async {
      await apiFor(paired, listAnswer).listMessages(42);

      expect(query(0), <String, String>{
        'identifier': 'ident-1',
        'identifier_hash': hash,
      });
      expectNoBody();
    });

    test('CA-7 createConversation adds the pair to the JSON body', () async {
      await apiFor(paired).createConversation(
        customAttributes: <String, dynamic>{'origin': 'help'},
      );

      expect(adapter.requests.single.uri.queryParameters, isEmpty);
      expect(jsonBody(0), <String, dynamic>{
        'custom_attributes': <String, dynamic>{'origin': 'help'},
        ...pair,
      });
    });

    test('CA-7 createMessage adds the pair to the JSON body', () async {
      await apiFor(paired).createMessage(42, content: 'hi', echoId: 'echo-1');

      expectNoQuery();
      expect(jsonBody(0), <String, dynamic>{
        'content': 'hi',
        'echo_id': 'echo-1',
        ...pair,
      });
    });

    test('CA-7 createAttachmentMessage adds the pair as form fields', () async {
      final dir = Directory.systemTemp.createTempSync('cw_pair_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/a.pdf')..writeAsStringSync('%PDF-1');

      await apiFor(paired).createAttachmentMessage(
        42,
        filePath: file.path,
        echoId: 'echo-9',
        content: 'here',
      );

      expectNoQuery();
      final form = adapter.requests.single.data as FormData;
      expect(form.files.single.key, 'attachments[]');
      // Compared as a list of entries: a duplicated key would not collapse.
      expect(
        form.fields.map((e) => '${e.key}=${e.value}').toList()..sort(),
        <String>[
          'content=here',
          'echo_id=echo-9',
          'identifier=ident-1',
          'identifier_hash=$hash',
        ],
      );
    });

    test('CA-7 submitCsat puts the pair beside submitted_values', () async {
      await apiFor(paired).submitCsat(42, 60, rating: 4);

      expect(adapter.requests.single.method, 'PATCH');
      expectNoQuery();
      expect(jsonBody(0), <String, dynamic>{
        'submitted_values': <String, dynamic>{
          'csat_survey_response': <String, dynamic>{'rating': 4},
        },
        ...pair,
      });
    });

    test('CA-7 toggleStatus sends a JSON body with only the pair', () async {
      await apiFor(paired).toggleStatus(42);

      expect(adapter.requests.single.uri.path.split('/').last, 'toggle_status');
      expectNoQuery();
      expect(jsonBody(0), pair);
    });

    test('CA-7 toggleTyping adds the pair to the JSON body', () async {
      await apiFor(paired).toggleTyping(42, typing: true);

      expectNoQuery();
      expect(jsonBody(0), <String, dynamic>{'typing_status': 'on', ...pair});
    });

    test('CA-7 updateLastSeen sends a JSON body with only the pair', () async {
      await apiFor(paired).updateLastSeen(42);

      expect(
        adapter.requests.single.uri.path.split('/').last,
        'update_last_seen',
      );
      expectNoQuery();
      expect(jsonBody(0), pair);
    });

    void expectUnpaired(ChatwootPublicApi api) {
      // The request of today: no identity in query, body or form.
      for (var i = 0; i < adapter.requests.length; i++) {
        final r = adapter.requests[i];
        expect(
          r.uri.queryParameters.keys,
          isNot(anyOf(contains('identifier'), contains('identifier_hash'))),
          reason: r.uri.path,
        );
        final raw = utf8.decode(adapter.bodies[i]);
        expect(raw, isNot(contains('identifier')), reason: r.uri.path);
        final last = r.uri.path.split('/').last;
        if (last == 'toggle_status' || last == 'update_last_seen') {
          // Today these POSTs carry no body at all.
          expect(r.data, isNull, reason: last);
          expect(adapter.bodies[i], isEmpty, reason: last);
        }
        if (r.method == 'GET' && last != 'messages') {
          expect(r.uri.queryParameters, isEmpty, reason: r.uri.path);
        }
        if (last == 'messages' && r.method == 'GET') {
          expect(r.uri.queryParameters, <String, String>{'before': '1'});
        }
      }
    }

    Future<void> callAll(ChatwootPublicApi api, Directory dir) async {
      final file = File('${dir.path}/a.pdf')..writeAsStringSync('%PDF-1');
      adapter = RecordingAdapter(
        (o) => o.method == 'GET' && !o.uri.path.endsWith('/42')
            ? const FakeResponse(200, <Object>[])
            : const FakeResponse(200, <String, dynamic>{}),
      );
      api = ChatwootPublicApi(
        session: api.session,
        dio: Dio()..httpClientAdapter = adapter,
      );
      await api.listConversations();
      await api.getConversation(42);
      await api.listMessages(42, before: 1);
      await api.createConversation(customAttributes: <String, dynamic>{});
      await api.createMessage(42, content: 'x', echoId: 'e');
      await api.createAttachmentMessage(42, filePath: file.path, echoId: 'e');
      await api.submitCsat(42, 1, rating: 5);
      await api.toggleStatus(42);
      await api.toggleTyping(42, typing: false);
      await api.updateLastSeen(42);
      expect(adapter.requests, hasLength(10));
      expectUnpaired(api);
    }

    for (final entry in <String, ChatwootContactSession>{
      'without the pair': const ChatwootContactSession(
        baseUrl: 'https://chat.example.test',
        inboxIdentifier: 'inbox-1',
        contactIdentifier: 'source-1',
        pubsubToken: 'pubsub-1',
      ),
      'with only identifier': const ChatwootContactSession(
        baseUrl: 'https://chat.example.test',
        inboxIdentifier: 'inbox-1',
        contactIdentifier: 'source-1',
        pubsubToken: 'pubsub-1',
        identifier: 'ident-1',
      ),
      'with only identifierHash': const ChatwootContactSession(
        baseUrl: 'https://chat.example.test',
        inboxIdentifier: 'inbox-1',
        contactIdentifier: 'source-1',
        pubsubToken: 'pubsub-1',
        identifierHash: hash,
      ),
      'with an empty identifier': const ChatwootContactSession(
        baseUrl: 'https://chat.example.test',
        inboxIdentifier: 'inbox-1',
        contactIdentifier: 'source-1',
        pubsubToken: 'pubsub-1',
        identifier: '',
        identifierHash: hash,
      ),
      'with an empty identifierHash': const ChatwootContactSession(
        baseUrl: 'https://chat.example.test',
        inboxIdentifier: 'inbox-1',
        contactIdentifier: 'source-1',
        pubsubToken: 'pubsub-1',
        identifier: 'ident-1',
        identifierHash: '',
      ),
    }.entries) {
      test('CA-8 ${entry.key}: the 10 routes send no identity', () async {
        final dir = Directory.systemTemp.createTempSync('cw_nopair_');
        addTearDown(() => dir.deleteSync(recursive: true));

        await callAll(apiFor(entry.value), dir);
      });
    }

    test(
      'CA-8 without the pair toggleStatus and updateLastSeen have no body',
      () async {
        final api = apiFor(_session);
        await api.toggleStatus(42);
        await api.updateLastSeen(42);

        expect(adapter.requests.map((r) => r.data), <Object?>[null, null]);
        expect(adapter.bodies.map((b) => b.length), <int>[0, 0]);
      },
    );

    test('CA-9 getInbox never carries the pair', () async {
      await apiFor(paired).getInbox();

      final request = adapter.requests.single;
      expect(
        request.uri.toString(),
        'https://chat.example.test/public/api/v1/inboxes/inbox-1',
      );
      expect(request.uri.queryParameters, isEmpty);
      expect(adapter.bodies.single, isEmpty);
    });

    test(
      'CA-4 (fork) a 401 on a GET with the pair does not expose it',
      () async {
        final api = apiFor(paired, (_) => const FakeResponse(401));

        try {
          await api.listMessages(42, before: 100);
          fail('expected ChatwootApiException');
        } on ChatwootApiException catch (e) {
          expect(e.statusCode, 401);
          expect(e.toString(), isNot(contains(hash)));
          expect(e.toString(), isNot(contains('ident-1')));
          expect(e.message, isNot(contains(hash)));
        }
      },
    );
  });
}
