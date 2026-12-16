import 'package:dio/dio.dart';

import 'chatwoot_api_exception.dart';
import 'chatwoot_contact_session.dart';

/// Calls of the Chatwoot public client API for an existing contact session.
///
/// The [Dio] instance is injected (F1/F4), so the host app decides timeouts,
/// logging and, above all, which interceptors run. This class never adds an
/// `Authorization` header: the public client API is authenticated only by the
/// identifiers in the path.
///
/// Every method returns the decoded JSON from Chatwoot, unchanged, and throws
/// [ChatwootApiException] on failure.
///
/// {@category FlutterClientSdk}
class ChatwootPublicApi {
  final ChatwootContactSession session;
  final Dio _dio;

  ChatwootPublicApi({required this.session, required Dio dio}) : _dio = dio;

  String get _inboxPath =>
      '${_trimSlash(session.baseUrl)}/public/api/v1/inboxes/'
      '${Uri.encodeComponent(session.inboxIdentifier)}';

  String get _contactPath =>
      '$_inboxPath/contacts/${Uri.encodeComponent(session.contactIdentifier)}';

  String _conversationPath(int conversationId) =>
      '$_contactPath/conversations/$conversationId';

  /// `identifier` + `identifier_hash` for the calls with a contact, required
  /// by Chatwoot when the inbox has identity validation (HMAC) on. Empty
  /// unless BOTH are present and non-empty: half a pair is never sent. Goes in
  /// the query of GETs and in the body of the other calls, because Chatwoot
  /// reads it from `params` (never from a header).
  Map<String, String> get _identity {
    final identifier = session.identifier;
    final hash = session.identifierHash;
    if (identifier == null || identifier.isEmpty) return const {};
    if (hash == null || hash.isEmpty) return const {};
    return <String, String>{'identifier': identifier, 'identifier_hash': hash};
  }

  /// Body of the POSTs that carry nothing but the identity: `null` (no body,
  /// as before) when there is no pair.
  Map<String, String>? get _identityBody =>
      _identity.isEmpty ? null : _identity;

  /// `GET /contacts/{contact}/conversations`.
  Future<List<Map<String, dynamic>>> listConversations() async => _list(
    await _send(
      () => _dio.get<dynamic>(
        '$_contactPath/conversations',
        queryParameters: _identity,
      ),
    ),
  );

  /// `GET /contacts/{contact}/conversations/{id}`: resumes a conversation by
  /// id (F2).
  Future<Map<String, dynamic>> getConversation(int conversationId) async =>
      _map(
        await _send(
          () => _dio.get<dynamic>(
            _conversationPath(conversationId),
            queryParameters: _identity,
          ),
        ),
      );

  /// `POST /contacts/{contact}/conversations`, optionally with
  /// `custom_attributes`.
  Future<Map<String, dynamic>> createConversation({
    Map<String, dynamic>? customAttributes,
  }) async => _map(
    await _send(
      () => _dio.post<dynamic>(
        '$_contactPath/conversations',
        data: <String, dynamic>{
          if (customAttributes != null) 'custom_attributes': customAttributes,
          ..._identity,
        },
      ),
    ),
  );

  /// `GET /conversations/{id}/messages`, optionally only the messages older
  /// than [before] (a message id).
  Future<List<Map<String, dynamic>>> listMessages(
    int conversationId, {
    int? before,
  }) async => _list(
    await _send(
      () => _dio.get<dynamic>(
        '${_conversationPath(conversationId)}/messages',
        queryParameters: <String, dynamic>{
          if (before != null) 'before': before,
          ..._identity,
        },
      ),
    ),
  );

  /// `POST /conversations/{id}/messages` with `content` and `echo_id`.
  Future<Map<String, dynamic>> createMessage(
    int conversationId, {
    required String content,
    required String echoId,
  }) async => _map(
    await _send(
      () => _dio.post<dynamic>(
        '${_conversationPath(conversationId)}/messages',
        data: <String, dynamic>{
          'content': content,
          'echo_id': echoId,
          ..._identity,
        },
      ),
    ),
  );

  /// The same `POST /conversations/{id}/messages`, as multipart with one file
  /// in `attachments[]` (F4). [content] is optional.
  Future<Map<String, dynamic>> createAttachmentMessage(
    int conversationId, {
    required String filePath,
    required String echoId,
    String? content,
    String? fileName,
  }) async {
    final file = await MultipartFile.fromFile(filePath, filename: fileName);
    final form = FormData()
      ..fields.add(MapEntry('echo_id', echoId))
      ..files.add(MapEntry('attachments[]', file));
    if (content != null && content.isNotEmpty) {
      form.fields.add(MapEntry('content', content));
    }
    form.fields.addAll(_identity.entries);
    return _map(
      await _send(
        () => _dio.post<dynamic>(
          '${_conversationPath(conversationId)}/messages',
          data: form,
        ),
      ),
    );
  }

  /// `PATCH /conversations/{id}/messages/{message}` answering an `input_csat`
  /// message (F3). [feedbackMessage] is omitted when `null`.
  Future<Map<String, dynamic>> submitCsat(
    int conversationId,
    int messageId, {
    required int rating,
    String? feedbackMessage,
  }) async => _map(
    await _send(
      () => _dio.patch<dynamic>(
        '${_conversationPath(conversationId)}/messages/$messageId',
        data: <String, dynamic>{
          'submitted_values': <String, dynamic>{
            'csat_survey_response': <String, dynamic>{
              'rating': rating,
              if (feedbackMessage != null) 'feedback_message': feedbackMessage,
            },
          },
          ..._identity,
        },
      ),
    ),
  );

  /// `POST /conversations/{id}/toggle_status` (F5).
  Future<void> toggleStatus(int conversationId) async {
    await _send(
      () => _dio.post<dynamic>(
        '${_conversationPath(conversationId)}/toggle_status',
        data: _identityBody,
      ),
    );
  }

  /// `POST /conversations/{id}/toggle_typing` with `typing_status` `on` or
  /// `off` (F5).
  Future<void> toggleTyping(int conversationId, {required bool typing}) async {
    await _send(
      () => _dio.post<dynamic>(
        '${_conversationPath(conversationId)}/toggle_typing',
        data: <String, dynamic>{
          'typing_status': typing ? 'on' : 'off',
          ..._identity,
        },
      ),
    );
  }

  /// `POST /conversations/{id}/update_last_seen` (F5).
  Future<void> updateLastSeen(int conversationId) async {
    await _send(
      () => _dio.post<dynamic>(
        '${_conversationPath(conversationId)}/update_last_seen',
        data: _identityBody,
      ),
    );
  }

  /// `GET /public/api/v1/inboxes/{inbox}`: name, timezone, working hours and
  /// CSAT settings of the inbox (F7).
  Future<Map<String, dynamic>> getInbox() async =>
      _map(await _send(() => _dio.get<dynamic>(_inboxPath)));

  Future<Response<dynamic>> _send(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw ChatwootApiException(
        e.message ?? e.type.name,
        statusCode: e.response?.statusCode,
      );
    }
  }

  static Map<String, dynamic> _map(Response<dynamic> response) {
    final data = response.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw ChatwootApiException(
      'unexpected response body',
      statusCode: response.statusCode,
    );
  }

  static List<Map<String, dynamic>> _list(Response<dynamic> response) {
    var data = response.data;
    // Some Chatwoot versions wrap lists in `{"payload": [...]}`.
    if (data is Map && data['payload'] is List) data = data['payload'];
    if (data is List) {
      return data
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    throw ChatwootApiException(
      'unexpected response body',
      statusCode: response.statusCode,
    );
  }

  static String _trimSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}
