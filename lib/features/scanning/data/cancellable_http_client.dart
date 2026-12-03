import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Abortable HTTP client wrapping `dart:io.HttpClient` so timed-out AI requests
/// close their underlying socket immediately instead of continuing in the background.
class CancellableHttpClient extends http.BaseClient {
  CancellableHttpClient({
    Duration connectionTimeout = const Duration(seconds: 15),
  }) : _ioClient = HttpClient()..connectionTimeout = connectionTimeout;

  final HttpClient _ioClient;
  bool _closed = false;

  bool get isCancelled => _closed;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) {
      throw const HttpException('Request cancelled after timeout.');
    }

    final ioRequest = await _ioClient.openUrl(request.method, request.url);
    request.headers.forEach((name, value) {
      ioRequest.headers.set(name, value);
    });

    final bodyBytes = await request.finalize().toBytes();
    if (_closed) {
      ioRequest.abort();
      throw const HttpException('Request cancelled after timeout.');
    }

    ioRequest.contentLength = bodyBytes.length;
    ioRequest.add(bodyBytes);

    final ioResponse = await ioRequest.close();
    final headers = <String, String>{};
    ioResponse.headers.forEach((name, values) {
      headers[name] = values.join(',');
    });

    return http.StreamedResponse(
      ioResponse,
      ioResponse.statusCode,
      contentLength:
          ioResponse.contentLength == -1 ? null : ioResponse.contentLength,
      request: request,
      headers: headers,
      isRedirect: ioResponse.isRedirect,
      persistentConnection: ioResponse.persistentConnection,
      reasonPhrase: ioResponse.reasonPhrase,
    );
  }

  /// Force-closes any active sockets so timed-out requests stop consuming resources.
  void cancel() {
    if (_closed) return;
    _closed = true;
    _ioClient.close(force: true);
  }

  @override
  void close() {
    cancel();
    super.close();
  }
}
