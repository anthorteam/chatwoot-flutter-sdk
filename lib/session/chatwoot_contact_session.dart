/// Identifiers of a contact session created outside of the SDK (for example by
/// a backend that already created or matched the contact through the Chatwoot
/// public API).
///
/// With a [ChatwootContactSession] the SDK skips `createNewContact` entirely:
/// every call goes straight to the contact identified by [contactIdentifier]
/// (the `source_id` of the contact inbox).
///
/// {@category FlutterClientSdk}
class ChatwootContactSession {
  /// Base url of the Chatwoot installation, e.g. `https://chat.example.com`.
  final String baseUrl;

  /// Identifier of the API inbox (`inbox_identifier`).
  final String inboxIdentifier;

  /// The contact inbox `source_id`, used in every public API path.
  final String contactIdentifier;

  /// The contact `pubsub_token`, used to subscribe to the `RoomChannel`.
  final String pubsubToken;

  /// Conversation to resume, when the session already has one.
  final int? conversationId;

  /// The contact `identifier` checked by Chatwoot's identity validation
  /// (HMAC). Sent together with [identifierHash], never alone.
  final String? identifier;

  /// HMAC of [identifier] computed by the backend with the inbox `hmac_token`.
  /// The SDK never computes it: it only forwards the value it received.
  final String? identifierHash;

  const ChatwootContactSession({
    required this.baseUrl,
    required this.inboxIdentifier,
    required this.contactIdentifier,
    required this.pubsubToken,
    this.conversationId,
    this.identifier,
    this.identifierHash,
  });
}
