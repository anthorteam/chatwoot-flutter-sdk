import 'dart:convert';

import 'package:chatwoot_client_sdk/chatwoot_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';

/// Fake server side of each socket the cable opens.
class _Sockets {
  final List<StreamChannelController<dynamic>> opened =
      <StreamChannelController<dynamic>>[];
  final List<Uri> urls = <Uri>[];
  final List<List<dynamic>> sent = <List<dynamic>>[];

  StreamChannel<dynamic> open(Uri uri) {
    final controller = StreamChannelController<dynamic>(sync: true);
    final frames = <dynamic>[];
    sent.add(frames);
    controller.foreign.stream.listen(frames.add);
    opened.add(controller);
    urls.add(uri);
    return controller.local;
  }

  void push(Map<String, dynamic> frame, {int socket = -1}) {
    final controller = socket < 0 ? opened.last : opened[socket];
    controller.foreign.sink.add(jsonEncode(frame));
  }

  void confirm() => push(<String, dynamic>{'type': 'confirm_subscription'});

  Future<void> dropLast() => opened.last.foreign.sink.close();
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  late _Sockets sockets;
  late ChatwootCable cable;
  late List<ChatwootCableEvent> events;

  setUp(() {
    sockets = _Sockets();
    cable = ChatwootCable(
      baseUrl: 'https://chat.example.test',
      pubsubToken: 'pubsub-1',
      channelFactory: sockets.open,
      backoff: (_) => const Duration(milliseconds: 1),
      staleAfter: null,
    );
    events = <ChatwootCableEvent>[];
    cable.events.listen(events.add);
  });

  tearDown(() => cable.close());

  test('cable url is derived from the base url', () {
    expect(
      ChatwootCable.cableUrlFor('https://chat.example.test/').toString(),
      'wss://chat.example.test/cable',
    );
    expect(
      ChatwootCable.cableUrlFor('http://mac.local:3000').toString(),
      'ws://mac.local:3000/cable',
    );
  });

  test('subscribes to the RoomChannel with the pubsub token', () async {
    cable.connect();
    await _settle();

    expect(sockets.urls.single.toString(), 'wss://chat.example.test/cable');
    final subscribe =
        jsonDecode(sockets.sent.single.single as String)
            as Map<String, dynamic>;
    expect(subscribe['command'], 'subscribe');
    expect(jsonDecode(subscribe['identifier'] as String), <String, dynamic>{
      'channel': 'RoomChannel',
      'pubsub_token': 'pubsub-1',
    });
  });

  test('confirmation, room events and pings', () async {
    cable.connect();
    sockets.push(<String, dynamic>{'type': 'welcome'});
    sockets.confirm();
    sockets.push(<String, dynamic>{'type': 'ping', 'message': 1});
    sockets.push(<String, dynamic>{
      'identifier': '{}',
      'message': <String, dynamic>{
        'event': 'message.created',
        'data': <String, dynamic>{'id': 10, 'echo_id': 'e-1'},
      },
    });
    await _settle();

    expect(cable.isConnected, isTrue);
    expect(events.first, isA<ChatwootCableConnected>());
    final message = events.last as ChatwootCableMessage;
    expect(message.event, 'message.created');
    expect(message.data['echo_id'], 'e-1');
    expect(events, hasLength(2));
  });

  test(
    'F6: a drop emits Disconnected, reconnects and emits Reconnected',
    () async {
      cable.connect();
      sockets.confirm();
      await _settle();

      await sockets.dropLast();
      await _settle();
      expect(events.whereType<ChatwootCableDisconnected>(), hasLength(1));
      expect(cable.isConnected, isFalse);
      expect(sockets.opened, hasLength(2), reason: 'reconnected by itself');

      sockets.confirm();
      await _settle();
      expect(events.last, isA<ChatwootCableReconnected>());
      expect(cable.isConnected, isTrue);
    },
  );

  test('a silent socket is treated as a drop', () async {
    final silent = ChatwootCable(
      baseUrl: 'https://chat.example.test',
      pubsubToken: 'pubsub-1',
      channelFactory: sockets.open,
      backoff: (_) => const Duration(milliseconds: 1),
      staleAfter: const Duration(milliseconds: 20),
    );
    addTearDown(silent.close);
    final seen = <ChatwootCableEvent>[];
    silent.events.listen(seen.add);

    silent.connect();
    sockets.confirm();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(seen.whereType<ChatwootCableDisconnected>(), isNotEmpty);
    expect(sockets.opened.length, greaterThan(1));
  });

  test('close stops reconnecting', () async {
    cable.connect();
    sockets.confirm();
    await _settle();

    await cable.close();
    await _settle();

    expect(sockets.opened, hasLength(1));
    expect(cable.isConnected, isFalse);
  });
}
