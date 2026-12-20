import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../../data/services/lcu_client.dart';
import '../../../../data/services/lcu_discovery.dart';

/// PC side: talks to the League Client and serves the phone over Wi-Fi.
/// The LCU password never leaves this PC; phones only send simple commands
/// after entering the pairing code shown on screen.
class HostViewModel extends ChangeNotifier {
  static const int port = 8787;

  String pairingCode = _newCode();
  List<String> addresses = const [];
  String? serverError;
  bool lcuConnected = false;
  String phase = 'None';
  Map<String, dynamic>? readyCheck;

  LcuClient? _lcu;
  HttpServer? _server;
  Timer? _timer;
  bool _polling = false;
  int _tick = 0;
  int _failedPairings = 0;
  String _lastJson = '';
  final Set<WebSocketChannel> _phones = {};

  int get phoneCount => _phones.length;

  static String _newCode() =>
      (Random.secure().nextInt(900000) + 100000).toString();

  Future<void> start() async {
    addresses = await _findAddresses();
    await _startServer();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    _poll();
    notifyListeners();
  }

  Future<List<String>> _findAddresses() async {
    final result = <String>[];
    try {
      final interfaces =
          await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.isLinkLocal) {
            result.add(addr.address);
          }
        }
      }
    } catch (_) {
      // ignore
    }
    result.sort((a, b) {
      final aHome = a.startsWith('192.168.') ? 0 : 1;
      final bHome = b.startsWith('192.168.') ? 0 : 1;
      return aHome.compareTo(bHome);
    });
    return result;
  }

  Future<void> _startServer() async {
    final handler = webSocketHandler((WebSocketChannel channel, String? _) {
      _onPhone(channel);
    });
    try {
      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
    } catch (e) {
      serverError = e.toString();
    }
  }

  void _onPhone(WebSocketChannel channel) {
    var authed = false;
    channel.stream.listen(
      (raw) async {
        try {
          final msg = jsonDecode(raw as String) as Map<String, dynamic>;
          if (!authed) {
            if (msg['type'] == 'auth' && msg['code'] == pairingCode) {
              authed = true;
              _phones.add(channel);
              channel.sink.add(jsonEncode({'type': 'auth_ok'}));
              channel.sink.add(_snapshotJson());
              notifyListeners();
            } else {
              channel.sink.add(jsonEncode({'type': 'auth_failed'}));
              await channel.sink.close();
              _failedPairings++;
              if (_failedPairings >= 5) {
                // Too many wrong guesses: rotate the code.
                pairingCode = _newCode();
                _failedPairings = 0;
                notifyListeners();
              }
            }
            return;
          }
          await _runCommand(msg['type'] as String?);
        } catch (_) {
          // ignore malformed messages
        }
      },
      onDone: () {
        if (_phones.remove(channel)) notifyListeners();
      },
      onError: (_) {
        if (_phones.remove(channel)) notifyListeners();
      },
      cancelOnError: true,
    );
  }

  Future<void> _runCommand(String? type) async {
    final lcu = _lcu;
    if (lcu == null || phase != 'ReadyCheck') return;
    if (type == 'accept') {
      await lcu.post('/lol-matchmaking/v1/ready-check/accept');
    } else if (type == 'decline') {
      await lcu.post('/lol-matchmaking/v1/ready-check/decline');
    }
    _poll();
  }

  String _snapshotJson() => jsonEncode({
        'type': 'state',
        'lcu': lcuConnected,
        'phase': phase,
        'readyCheck': readyCheck,
      });

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      if (_lcu == null) {
        // Look for the client only every 5 seconds while disconnected.
        if (_tick++ % 5 != 0) return;
        final creds = await findLcuCredentials();
        if (creds == null) return;
        _lcu = LcuClient(creds);
      }
      final lcu = _lcu!;
      final p = await lcu.get('/lol-gameflow/v1/gameflow-phase');
      final newPhase = p is String ? p : 'None';
      Map<String, dynamic>? rc;
      if (newPhase == 'ReadyCheck') {
        final r = await lcu.get('/lol-matchmaking/v1/ready-check');
        if (r is Map<String, dynamic>) {
          rc = {
            'state': r['state'],
            'playerResponse': r['playerResponse'],
            'timer': r['timer'],
          };
        }
      }
      _setState(connected: true, newPhase: newPhase, rc: rc);
    } catch (_) {
      _lcu?.close();
      _lcu = null;
      _setState(connected: false, newPhase: 'None', rc: null);
    } finally {
      _polling = false;
    }
  }

  void _setState({
    required bool connected,
    required String newPhase,
    required Map<String, dynamic>? rc,
  }) {
    lcuConnected = connected;
    phase = newPhase;
    readyCheck = rc;
    final json = _snapshotJson();
    if (json == _lastJson) return;
    _lastJson = json;
    for (final phone in _phones.toList()) {
      try {
        phone.sink.add(json);
      } catch (_) {
        _phones.remove(phone);
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lcu?.close();
    for (final phone in _phones) {
      phone.sink.close();
    }
    _server?.close(force: true);
    super.dispose();
  }
}
