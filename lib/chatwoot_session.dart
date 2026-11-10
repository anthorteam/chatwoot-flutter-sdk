/// Client for contact sessions created outside of the SDK, without the WebView
/// widget and without riverpod.
///
/// Import this library (and `chatwoot_client.dart` for
/// `ChatwootClient.fromSession`) instead of `chatwoot_client_sdk.dart` when the
/// app draws its own chat screen.
library chatwoot_session;

export 'session/chatwoot_api_exception.dart';
export 'session/chatwoot_cable.dart';
export 'session/chatwoot_contact_session.dart';
export 'session/chatwoot_encrypted_store.dart';
export 'session/chatwoot_public_api.dart';
export 'session/chatwoot_session_client.dart';
