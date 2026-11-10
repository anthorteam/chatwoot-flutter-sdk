/// Failure of a call to the Chatwoot public client API.
///
/// [statusCode] is the HTTP status of the response, or `null` when no response
/// arrived (no network, timeout, cancelled request).
///
/// {@category FlutterClientSdk}
class ChatwootApiException implements Exception {
  final int? statusCode;
  final String message;

  const ChatwootApiException(this.message, {this.statusCode});

  /// `true` for the statuses Chatwoot returns when the contact or the
  /// conversation is no longer valid for this session (401, 403 and 404).
  bool get isContactInvalid =>
      statusCode == 401 || statusCode == 403 || statusCode == 404;

  @override
  String toString() => 'ChatwootApiException($statusCode): $message';
}
