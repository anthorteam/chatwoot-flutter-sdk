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
}
