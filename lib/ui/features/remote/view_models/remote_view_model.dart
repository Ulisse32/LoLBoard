import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

enum RemoteStatus { disconnected, connecting, connected }

/// Phone side: connects to the PC over the local network.
class RemoteViewModel extends ChangeNotifier {
  static const int port = 8787;

  RemoteStatus status = RemoteStatus.disconnected;

  /// 'unreachable', 'wrong_code' or 'lost' (null when no error).
  String? error;
  Map<String, dynamic> state = const {};

  WebSocketChannel? _channel;

  Future<void> connect(String host, String code) async {
    await disconnect();
    status = RemoteStatus.connecting;
    error = null;
    notifyListeners();
    try {
      final channel = WebSocketChannel.connect(
        Uri.parse('ws://${host.trim()}:$port'),
      );
      await channel.ready.timeout(const Duration(seconds: 5));
      _channel = channel;
      channel.stream.listen(
        _onMessage,
        onDone: _onClosed,
        onError: (_) => _onClosed(),
      );
      channel.sink.add(jsonEncode({'type': 'auth', 'code': code.trim()}));
    } catch (_) {
      status = RemoteStatus.disconnected;
      error = 'unreachable';
      notifyListeners();
    }
  }

  void _onMessage(dynamic raw) {
    try {
      final msg = jsonDecode(raw as String) as Map<String, dynamic>;
      final type = msg['type'];
      if (type == 'auth_ok') {
        status = RemoteStatus.connected;
      } else if (type == 'auth_failed') {
        error = 'wrong_code';
        status = RemoteStatus.disconnected;
        _channel?.sink.close();
        _channel = null;
      } else if (type == 'state') {
        state = msg;
      }
      notifyListeners();
    } catch (_) {
      // ignore malformed messages
    }
  }

  void _onClosed() {
    if (_channel == null) return;
    final wasConnected = status == RemoteStatus.connected;
    _channel = null;
    status = RemoteStatus.disconnected;
    if (wasConnected) error = 'lost';
    state = const {};
    notifyListeners();
  }

  void accept() => _send('accept');
  void decline() => _send('decline');

  void _send(String type) {
    try {
      _channel?.sink.add(jsonEncode({'type': type}));
    } catch (_) {
      // connection lost; _onClosed handles the UI
    }
  }

  Future<void> disconnect() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close();
      } catch (_) {
        // ignore
      }
    }
    status = RemoteStatus.disconnected;
    state = const {};
    notifyListeners();
  }

  @override
  void dispose() {
    _channel?.sink.close();
    super.dispose();
  }
}
