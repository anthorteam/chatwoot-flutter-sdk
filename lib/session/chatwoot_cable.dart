import 'dart:async';
import 'dart:convert';

import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Event emitted by [ChatwootCable].
///
/// {@category FlutterClientSdk}
sealed class ChatwootCableEvent {
  const ChatwootCableEvent();
}

/// The first subscription to the `RoomChannel` was confirmed.
class ChatwootCableConnected extends ChatwootCableEvent {
  const ChatwootCableConnected();
}

/// The connection dropped. [ChatwootCable] reconnects by itself.
class ChatwootCableDisconnected extends ChatwootCableEvent {
  const ChatwootCableDisconnected();
}

/// The subscription was confirmed again after a drop (F6). Events sent while
/// the socket was down are lost by ActionCable, so this is the signal to
/// reload the conversation history through the public API
/// (`ChatwootPublicApi.listMessages`) and merge it by message id.
class ChatwootCableReconnected extends ChatwootCableEvent {
  const ChatwootCableReconnected();
}

/// A Chatwoot event of the room, e.g. `message.created`, `message.updated`,
/// `conversation.status_changed`, `conversation.typing_on` and
/// `conversation.typing_off`. [data] is the raw event payload.
class ChatwootCableMessage extends ChatwootCableEvent {
  final String event;
  final Map<String, dynamic> data;

  const ChatwootCableMessage(this.event, this.data);
}

/// Opens a channel to the cable url.
typedef ChatwootCableChannelFactory = StreamChannel<dynamic> Function(Uri uri);

/// ActionCable connection to the `RoomChannel` of a contact, with automatic
/// reconnection (F6).
///
/// After [connect], the socket is reopened whenever it closes, errors or goes
/// silent for longer than [staleAfter] (Chatwoot pings every few seconds), with
/// the delay given by [backoff]. [close] stops it for good.
///
/// {@category FlutterClientSdk}
class ChatwootCable {
  final Uri url;
  final String pubsubToken;
  final ChatwootCableChannelFactory _channelFactory;
  final Duration Function(int attempt) _backoff;
  final Duration? staleAfter;

  final StreamController<ChatwootCableEvent> _events =
      StreamController<ChatwootCableEvent>.broadcast();

  StreamChannel<dynamic>? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _staleTimer;
  int _attempt = 0;
  bool _everConfirmed = false;
  bool _connected = false;
  bool _closed = false;

  ChatwootCable({
    required String baseUrl,
    required this.pubsubToken,
    ChatwootCableChannelFactory? channelFactory,
    Duration Function(int attempt)? backoff,
    this.staleAfter = const Duration(seconds: 15),
  }) : url = cableUrlFor(baseUrl),
       _channelFactory = channelFactory ?? _defaultChannel,
       _backoff = backoff ?? defaultBackoff;

  /// `https://host/x` -> `wss://host/x/cable`; `http` -> `ws`.
  static Uri cableUrlFor(String baseUrl) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$base/cable');
    final scheme = switch (uri.scheme) {
      'https' => 'wss',
      'http' => 'ws',
      final other => other,
    };
    return uri.replace(scheme: scheme);
  }

  /// 1 s, 2 s, 4 s ... up to 30 s.
  static Duration defaultBackoff(int attempt) {
    final seconds = 1 << (attempt.clamp(0, 5));
    return Duration(seconds: seconds > 30 ? 30 : seconds);
  }

  static StreamChannel<dynamic> _defaultChannel(Uri uri) =>
      WebSocketChannel.connect(uri);

  /// Events of the room. Broadcast: listen before [connect].
  Stream<ChatwootCableEvent> get events => _events.stream;

  /// `true` while the subscription is confirmed and the socket is up.
  bool get isConnected => _connected;

  String get _identifier => jsonEncode(<String, String>{
    'channel': 'RoomChannel',
    'pubsub_token': pubsubToken,
  });

  /// Opens the socket and subscribes. Idempotent while open.
  void connect() {
    if (_closed || _channel != null) return;
    _reconnectTimer?.cancel();
    final StreamChannel<dynamic> channel;
    try {
      channel = _channelFactory(url);
    } catch (_) {
      _scheduleReconnect();
      return;
    }
    _channel = channel;
    _subscription = channel.stream.listen(
      _onFrame,
      onError: (Object _) => _drop(),
      onDone: _drop,
      cancelOnError: true,
    );
    _armStaleTimer();
    channel.sink.add(
      jsonEncode(<String, String>{
        'command': 'subscribe',
        'identifier': _identifier,
      }),
    );
  }

  void _onFrame(dynamic frame) {
    _armStaleTimer();
    final Object? decoded;
    try {
      decoded = jsonDecode(
        frame is String ? frame : utf8.decode(frame as List<int>),
      );
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    if (type == 'confirm_subscription') {
      _attempt = 0;
      _connected = true;
      _events.add(
        _everConfirmed
            ? const ChatwootCableReconnected()
            : const ChatwootCableConnected(),
      );
      _everConfirmed = true;
      return;
    }
    if (type == 'disconnect' || type == 'reject_subscription') {
      _drop();
      return;
    }
    if (type != null) return; // welcome, ping
    final message = decoded['message'];
    if (message is! Map) return;
    final event = message['event'];
    final data = message['data'];
    if (event is String) {
      _events.add(
        ChatwootCableMessage(
          event,
          data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
        ),
      );
    }
  }

  void _armStaleTimer() {
    final stale = staleAfter;
    if (stale == null) return;
    _staleTimer?.cancel();
    _staleTimer = Timer(stale, _drop);
  }

  void _drop() {
    if (_channel == null) return;
    _tearDownChannel();
    if (_connected) {
      _connected = false;
    }
    if (!_closed) {
      _events.add(const ChatwootCableDisconnected());
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_closed) return;
    _reconnectTimer?.cancel();
    final delay = _backoff(_attempt++);
    _reconnectTimer = Timer(delay, connect);
  }

  void _tearDownChannel() {
    _staleTimer?.cancel();
    _staleTimer = null;
    final subscription = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    unawaited(subscription?.cancel());
    try {
      unawaited(channel?.sink.close());
    } catch (_) {
      // The sink may already be closed by the peer.
    }
  }

  /// Closes the socket and stops reconnecting. The [events] stream is closed.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _reconnectTimer?.cancel();
    _connected = false;
    _tearDownChannel();
    await _events.close();
  }
}
