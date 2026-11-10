import 'dart:convert';

import 'package:dio/dio.dart';

import 'chatwoot_cable.dart';
import 'chatwoot_contact_session.dart';
import 'chatwoot_encrypted_store.dart';
import 'chatwoot_public_api.dart';

/// Client for a contact session created outside of the SDK (F1). Built by
/// `ChatwootClient.fromSession`.
///
/// It never creates a contact: [api] talks to the contact of [session], and
/// [createCable] subscribes with its `pubsub_token`. Nothing reaches the disk
/// unless persistence is enabled AND an encrypted [store] is given (F8); then
/// only the messages loaded by [loadMessages] are kept, per conversation.
///
/// This library does not depend on riverpod nor on the WebView widget.
///
/// {@category FlutterClientSdk}
class ChatwootSessionClient {
  final ChatwootContactSession session;
  final ChatwootPublicApi api;
  final bool isPersistenceEnabled;
  final ChatwootEncryptedStore? store;
  final ChatwootCableChannelFactory? _channelFactory;

  ChatwootSessionClient({
    required this.session,
    required Dio dio,
    this.isPersistenceEnabled = true,
    this.store,
    ChatwootCableChannelFactory? channelFactory,
  }) : api = ChatwootPublicApi(session: session, dio: dio),
       _channelFactory = channelFactory;

  bool get _persists => isPersistenceEnabled && store != null;

  /// A new [ChatwootCable] for this contact. Call `connect()` on it.
  ChatwootCable createCable({
    Duration Function(int attempt)? backoff,
    Duration? staleAfter = const Duration(seconds: 15),
  }) => ChatwootCable(
    baseUrl: session.baseUrl,
    pubsubToken: session.pubsubToken,
    channelFactory: _channelFactory,
    backoff: backoff,
    staleAfter: staleAfter,
  );

  /// Loads the messages of [conversationId] from the API and, with
  /// persistence, keeps the result in the encrypted store.
  Future<List<Map<String, dynamic>>> loadMessages(
    int conversationId, {
    int? before,
  }) async {
    final messages = await api.listMessages(conversationId, before: before);
    if (_persists && before == null) {
      await store!.write(_key(conversationId), jsonEncode(messages));
    }
    return messages;
  }

  /// Messages kept by [loadMessages], or an empty list.
  List<Map<String, dynamic>> persistedMessages(int conversationId) {
    if (!_persists) return const <Map<String, dynamic>>[];
    final raw = store!.read(_key(conversationId));
    if (raw == null) return const <Map<String, dynamic>>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <Map<String, dynamic>>[];
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  /// Removes what [loadMessages] kept for this session.
  Future<void> clearPersistedData() async {
    if (!_persists) return;
    await store!.clear();
  }

  String _key(int conversationId) => 'conversation_$conversationId';
}
