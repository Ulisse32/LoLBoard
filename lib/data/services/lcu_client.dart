import 'dart:convert';
import 'dart:io';

import 'lcu_discovery.dart';

class LcuException implements Exception {
  LcuException(this.statusCode, this.body);
  final int statusCode;
  final String body;

  @override
  String toString() => 'LCU error $statusCode: $body';
}

/// Small client for the League Client API on 127.0.0.1.
/// The LCU uses a self-signed certificate, so we only trust it for localhost.
class LcuClient {
  LcuClient(this._creds) : _http = _createHttpClient();

  final LcuCredentials _creds;
  final HttpClient _http;

  static HttpClient _createHttpClient() {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 2);
    client.badCertificateCallback = (cert, host, port) => host == '127.0.0.1';
    return client;
  }

  String get _authHeader =>
      'Basic ${base64Encode(utf8.encode('riot:${_creds.password}'))}';

  Future<dynamic> get(String path) => _send('GET', path);

  Future<dynamic> post(String path, [Object? body]) =>
      _send('POST', path, body);

  Future<dynamic> put(String path, [Object? body]) =>
      _send('PUT', path, body);

  Future<dynamic> patch(String path, Object body) => _send('PATCH', path, body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path, [Object? body]) async {
    final request = await _http
        .openUrl(method, Uri.parse('https://127.0.0.1:${_creds.port}$path'));
    request.headers.set(HttpHeaders.authorizationHeader, _authHeader);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(const Duration(seconds: 5));
    final text = await utf8.decodeStream(response);
    if (response.statusCode >= 400) {
      throw LcuException(response.statusCode, text);
    }
    if (text.isEmpty) return null;
    return jsonDecode(text);
  }

  void close() => _http.close(force: true);
}
