import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../application/settings_feedback.dart';

Uri _feedbackEndpoint(Uri origin) {
  if (origin.scheme != 'https' ||
      origin.host.isEmpty ||
      origin.userInfo.isNotEmpty ||
      origin.hasQuery ||
      origin.hasFragment ||
      (origin.path.isNotEmpty && origin.path != '/')) {
    throw ArgumentError('Feedback service must be a trusted HTTPS origin');
  }
  return origin.replace(path: '/v1/apps/bookee/feedback');
}

/// Adapter for the Bookee feedback service.
/// The service owns the GitHub installation and issue selection.
class HttpFeedbackTransport implements FeedbackTransport {
  HttpFeedbackTransport({
    required Uri origin,
    required http.Client client,
    Duration timeout = const Duration(seconds: 35),
  })  : _endpoint = _feedbackEndpoint(origin),
        _client = client,
        _timeout = timeout;

  final Uri _endpoint;
  final http.Client _client;
  final Duration _timeout;

  @override
  Future<FeedbackResult> submit(String body, String submissionId) async {
    if (utf8.encode(body).length > 16384) return FeedbackResult.tooLong;
    final abort = Completer<void>();
    final request =
        http.AbortableRequest('POST', _endpoint, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers.addAll({
            'Idempotency-Key': submissionId,
            'Content-Type': 'application/json; charset=utf-8',
            'User-Agent': 'Bookee-Feedback/1.0',
          })
          ..body = jsonEncode({'body': body});
    try {
      final response = await _send(request).timeout(_timeout, onTimeout: () {
        abort.complete();
        throw TimeoutException('Feedback request timed out');
      });
      if (response.statusCode == 413) return FeedbackResult.tooLong;
      if (response.statusCode == 429) return FeedbackResult.rateLimited;
      if (response.statusCode == 503) return FeedbackResult.unavailable;
      final receipt = jsonDecode(response.body);
      if (receipt is Map && receipt['submissionId'] == submissionId) {
        if ((response.statusCode == 200 || response.statusCode == 201) &&
            receipt['status'] == 'sent') {
          return FeedbackResult.sent;
        }
        if (response.statusCode == 422 && receipt['status'] == 'rejected') {
          return FeedbackResult.rejected;
        }
      }
    } catch (_) {
      // A timeout, network error or malformed receipt may follow a write.
    }
    return FeedbackResult.uncertain;
  }

  Future<http.Response> _send(http.Request request) async =>
      http.Response.fromStream(await _client.send(request));
}
