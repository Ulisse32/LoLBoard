import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../../data/services/ddragon_service.dart';
import '../../../../data/services/settings_store.dart';
import '../../../core/i18n.dart';

enum RemoteStatus { disconnected, connecting, connected }

/// Phone side: connects to the PC over the local network.
class RemoteViewModel extends ChangeNotifier {
  static const int port = 8787;

  RemoteStatus status = RemoteStatus.disconnected;

  /// 'unreachable', 'wrong_code' or 'lost' (null when no error).
  String? error;
  Map<String, dynamic> state = const {};

  /// Last error reported by the PC for a command (e.g. lock in failed).
  String? commandError;

  // Profile state received from PC.
  Map<String, dynamic>? profileData;
  bool profileLoading = false;
  String? profileError;

  // Runes state received from PC.
  List<Map<String, dynamic>> runePages = const [];
  int? currentRunePageId;
  bool runesLoading = false;
  String? runesError;

  ChampionCatalog? catalog;
  bool catalogFailed = false;

  WebSocketChannel? _channel;
  Timer? _retryTimer;
  bool _wantConnected = false;
  String _host = '';
  String _code = '';

  Future<PairingInfo?> loadSaved() => SettingsStore.loadPairing();

  Future<void> connect(String host, String code, {bool retry = false}) async {
    _retryTimer?.cancel();
    await _closeChannel();
    _host = host.trim();
    _code = code.trim().toUpperCase();
    _wantConnected = true;
    status = RemoteStatus.connecting;
    if (!retry) error = null;
    notifyListeners();
    try {
      final channel = WebSocketChannel.connect(Uri.parse('ws://$_host:$port'));
      await channel.ready.timeout(const Duration(seconds: 5));
      _channel = channel;
      channel.stream.listen(
        _onMessage,
        onDone: _onClosed,
        onError: (_) => _onClosed(),
      );
      channel.sink.add(jsonEncode({'type': 'auth', 'code': _code}));
    } catch (_) {
      status = RemoteStatus.disconnected;
      if (retry && _wantConnected) {
        error = 'lost';
        _scheduleRetry();
      } else {
        error = 'unreachable';
        _wantConnected = false;
      }
      notifyListeners();
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 3), () {
      if (_wantConnected && status == RemoteStatus.disconnected) {
        connect(_host, _code, retry: true);
      }
    });
  }

  void _onMessage(dynamic raw) {
    try {
      final msg = jsonDecode(raw as String) as Map<String, dynamic>;
      final type = msg['type'];
      if (type == 'auth_ok') {
        status = RemoteStatus.connected;
        error = null;
        SettingsStore.savePairing(_host, _code);
        loadCatalog();
      } else if (type == 'auth_failed') {
        error = 'wrong_code';
        status = RemoteStatus.disconnected;
        _wantConnected = false;
        final c = _channel;
        _channel = null;
        c?.sink.close();
      } else if (type == 'state') {
        state = msg;
      } else if (type == 'error') {
        commandError = msg['message'] as String?;
      } else if (type == 'profile_data') {
        profileLoading = false;
        profileError = null;
        profileData = msg['data'] as Map<String, dynamic>?;
      } else if (type == 'profile_error') {
        profileLoading = false;
        profileError = msg['message'] as String?;
      } else if (type == 'runes_data') {
        runesLoading = false;
        runesError = null;
        final rawPages = msg['pages'];
        if (rawPages is List) {
          runePages = rawPages.whereType<Map<String, dynamic>>().toList();
        }
        currentRunePageId = msg['currentId'] as int?;
      } else if (type == 'runes_error') {
        runesLoading = false;
        runesError = msg['message'] as String?;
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
    state = const {};
    if (wasConnected && _wantConnected) {
      error = 'lost';
      _scheduleRetry();
    }
    notifyListeners();
  }

  String? _catalogLocale;

  Future<void> loadCatalog() async {
    final locale = isTurkish ? 'tr_TR' : 'en_US';
    if (catalog != null && _catalogLocale == locale) return;
    catalogFailed = false;
    try {
      catalog = await DdragonService.load(locale);
      _catalogLocale = locale;
    } catch (_) {
      catalogFailed = true;
    }
    notifyListeners();
  }

  void requestProfile({
    String? gameName,
    String? tagLine,
    String? platform,
    bool forceRefresh = false,
  }) {
    if (status != RemoteStatus.connected) {
      profileError = t(
        'Connect to PC first to view profiles.',
        'Profili görmek için önce PC\'ye bağlan.',
      );
      notifyListeners();
      return;
    }
    profileLoading = true;
    profileError = null;
    notifyListeners();
    _send({
      'type': 'profile_request',
      if (gameName != null) 'gameName': gameName,
      if (tagLine != null) 'tagLine': tagLine,
      if (platform != null) 'platform': platform,
      'forceRefresh': forceRefresh,
    });
  }

  void requestRunePages() {
    if (status != RemoteStatus.connected) {
      runesError = t(
        'Connect to PC first to manage rune pages.',
        'Rün sayfalarını yönetmek için önce PC\'ye bağlan.',
      );
      notifyListeners();
      return;
    }
    runesLoading = true;
    runesError = null;
    notifyListeners();
    _send({'type': 'runes_request'});
  }

  void selectRunePage(int pageId) {
    if (status != RemoteStatus.connected) return;
    runesLoading = true;
    runesError = null;
    notifyListeners();
    _send({'type': 'rune_select', 'pageId': pageId});
  }

  void applyRunePreset(String presetId) {
    if (status != RemoteStatus.connected) return;
    runesLoading = true;
    runesError = null;
    notifyListeners();
    _send({'type': 'rune_apply_preset', 'presetId': presetId});
  }

  void accept() => _send({'type': 'accept'});
  void decline() => _send({'type': 'decline'});
  void hover(int championId) =>
      _send({'type': 'hover', 'championId': championId});
  void lock(int championId) =>
      _send({'type': 'lock', 'championId': championId});

  void _send(Map<String, dynamic> msg) {
    commandError = null;
    try {
      _channel?.sink.add(jsonEncode(msg));
    } catch (_) {
      // connection lost; _onClosed handles the UI
    }
  }

  Future<void> _closeChannel() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close();
      } catch (_) {
        // ignore
      }
    }
  }

  Future<void> disconnect() async {
    _wantConnected = false;
    _retryTimer?.cancel();
    await _closeChannel();
    status = RemoteStatus.disconnected;
    state = const {};
    notifyListeners();
  }

  @override
  void dispose() {
    _wantConnected = false;
    _retryTimer?.cancel();
    _channel?.sink.close();
    super.dispose();
  }
}
