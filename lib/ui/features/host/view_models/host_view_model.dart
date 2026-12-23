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
import '../../../../data/services/riot_api_service.dart';
import '../../../../data/services/rune_presets.dart';
import '../../../../data/services/settings_store.dart';
import '../../../core/build_info.dart';

/// PC side: talks to the League Client and serves the phone over Wi-Fi.
/// The LCU password and Riot API key never leave this PC.
class HostViewModel extends ChangeNotifier {
  static const int port = 8787;
  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  String pairingCode = '--------';
  List<String> addresses = const [];
  String? serverError;
  bool lcuConnected = false;
  String phase = 'None';
  Map<String, dynamic>? readyCheck;
  Map<String, dynamic>? champSelect;

  // Logged-in summoner info from LCU (used as default profile).
  String? myGameName;
  String? myTagLine;
  String myPlatform = 'tr1';

  // Profile state for the PC UI.
  Map<String, dynamic>? profileData;
  bool profileLoading = false;
  String? profileError;

  // Runes state for PC and phones.
  List<Map<String, dynamic>> runePages = const [];
  int? currentRunePageId;
  bool runesLoading = false;
  String? runesError;

  // In-memory cache (2 minutes) to respect Riot API rate limits.
  final Map<String, ({DateTime at, Map<String, dynamic> data})> _profileCache =
      {};

  LcuClient? _lcu;
  HttpServer? _server;
  Timer? _timer;
  bool _polling = false;
  int _tick = 0;
  int _failedPairings = 0;
  String _lastJson = '';
  final Set<WebSocketChannel> _phones = {};

  // Current champ select action of the local player (hover/lock target).
  int? _myActionId;
  int _myActionChampion = 0;
  Set<int> _selectable = {};
  bool _allowAny = false;

  bool _canUse(Object? champ) =>
      champ is int && champ > 0 && (_allowAny || _selectable.contains(champ));

  /// Last log lines, shown on the PC screen to help debugging.
  final List<String> logLines = [];

  int get phoneCount => _phones.length;

  void _log(String message) {
    debugPrint(message);
    final time = DateTime.now().toIso8601String().substring(11, 19);
    logLines.insert(0, '$time $message');
    if (logLines.length > 40) logLines.removeLast();
    notifyListeners();
  }

  /// Content of the QR code shown on the PC.
  String get pairingUri => addresses.isEmpty
      ? ''
      : 'lolboard://pair?h=${addresses.first}&c=$pairingCode';

  static String _newCode() {
    final rnd = Random.secure();
    return List.generate(8, (_) => _alphabet[rnd.nextInt(_alphabet.length)])
        .join();
  }

  Future<void> start() async {
    _log('[LoLBoard] build $kBuild started');
    final saved = await SettingsStore.loadHostCode();
    if (saved != null && saved.length == 8) {
      pairingCode = saved;
    } else {
      pairingCode = _newCode();
      await SettingsStore.saveHostCode(pairingCode);
    }
    addresses = await _findAddresses();
    await _startServer();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    _poll();
    notifyListeners();
  }

  Future<void> regenerateCode() async {
    pairingCode = _newCode();
    _failedPairings = 0;
    await SettingsStore.saveHostCode(pairingCode);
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
            final code = (msg['code'] as String?)?.trim().toUpperCase();
            if (msg['type'] == 'auth' && code == pairingCode) {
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
                await regenerateCode();
              }
            }
            return;
          }
          final type = msg['type'];
          if (type == 'profile_request') {
            await _handlePhoneProfileRequest(channel, msg);
            return;
          }
          if (type == 'runes_request') {
            await _handlePhoneRunesRequest(channel);
            return;
          }
          if (type == 'rune_select') {
            await _handlePhoneRuneSelect(channel, msg['pageId']);
            return;
          }
          if (type == 'rune_apply_preset') {
            await _handlePhoneRunePreset(channel, msg['presetId']);
            return;
          }
          await _runCommand(msg);
        } catch (e) {
          _log('[LoLBoard] command error: $e');
          try {
            channel.sink.add(jsonEncode({'type': 'error', 'message': '$e'}));
          } catch (_) {
            // phone already gone
          }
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

  void _broadcast(Map<String, dynamic> payload) {
    final encoded = jsonEncode(payload);
    for (final phone in _phones.toList()) {
      try {
        phone.sink.add(encoded);
      } catch (_) {
        _phones.remove(phone);
      }
    }
  }

  // -------------------- RUNES --------------------

  Future<void> _handlePhoneRunesRequest(WebSocketChannel channel) async {
    try {
      await loadRunePages();
      channel.sink.add(jsonEncode({
        'type': 'runes_data',
        'pages': runePages,
        'currentId': currentRunePageId,
      }));
    } catch (e) {
      channel.sink.add(jsonEncode({'type': 'runes_error', 'message': '$e'}));
    }
  }

  Future<void> _handlePhoneRuneSelect(
    WebSocketChannel channel,
    Object? pageId,
  ) async {
    if (pageId is! int) return;
    try {
      await selectRunePage(pageId);
    } catch (e) {
      channel.sink.add(jsonEncode({'type': 'runes_error', 'message': '$e'}));
    }
  }

  Future<void> _handlePhoneRunePreset(
    WebSocketChannel channel,
    Object? presetId,
  ) async {
    if (presetId is! String) return;
    final preset = findRunePreset(presetId);
    if (preset == null) return;
    try {
      await applyRunePreset(preset);
    } catch (e) {
      channel.sink.add(jsonEncode({'type': 'runes_error', 'message': '$e'}));
    }
  }

  Future<void> loadRunePages() async {
    final lcu = _lcu;
    if (lcu == null) {
      runesError = 'League Client is not connected.';
      notifyListeners();
      return;
    }
    runesLoading = true;
    runesError = null;
    notifyListeners();
    try {
      final rawPages = await lcu.get('/lol-perks/v1/pages');
      int? activeId;
      try {
        final cur = await lcu.get('/lol-perks/v1/currentpage');
        if (cur is Map<String, dynamic>) {
          activeId = cur['id'] as int?;
        }
      } catch (_) {
        // ignore
      }

      final parsed = <Map<String, dynamic>>[];
      if (rawPages is List) {
        for (final p in rawPages.whereType<Map<String, dynamic>>()) {
          final id = p['id'] as int?;
          if (id == null) continue;
          final isCurrent = (p['current'] == true) || (id == activeId);
          if (isCurrent && activeId == null) activeId = id;
          parsed.add({
            'id': id,
            'name': (p['name'] as String?) ?? 'Rune Page',
            'primaryStyleId': (p['primaryStyleId'] as int?) ?? 0,
            'subStyleId': (p['subStyleId'] as int?) ?? 0,
            'isEditable': p['isEditable'] == true,
            'isValid': p['isValid'] != false,
            'isActive': isCurrent,
          });
        }
      }
      // Put editable (custom) pages first, then Riot preset pages.
      parsed.sort((a, b) {
        final ae = a['isEditable'] == true ? 0 : 1;
        final be = b['isEditable'] == true ? 0 : 1;
        return ae.compareTo(be);
      });

      runePages = parsed;
      currentRunePageId = activeId;
      _broadcast({
        'type': 'runes_data',
        'pages': runePages,
        'currentId': currentRunePageId,
      });
    } catch (e) {
      runesError = '$e';
      _log('[LoLBoard] loadRunePages error: $e');
    } finally {
      runesLoading = false;
      notifyListeners();
    }
  }

  Future<void> selectRunePage(int pageId) async {
    final lcu = _lcu;
    if (lcu == null) {
      runesError = 'League Client is not connected.';
      notifyListeners();
      return;
    }
    runesLoading = true;
    runesError = null;
    notifyListeners();
    try {
      await lcu.put('/lol-perks/v1/currentpage', pageId);
      _log('[LoLBoard] selected rune page $pageId');
      await loadRunePages();
    } catch (e) {
      runesError = '$e';
      runesLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> applyRunePreset(RunePreset preset) async {
    final lcu = _lcu;
    if (lcu == null) {
      runesError = 'League Client is not connected.';
      notifyListeners();
      return;
    }
    runesLoading = true;
    runesError = null;
    notifyListeners();
    try {
      final rawPages = await lcu.get('/lol-perks/v1/pages');
      Map<String, dynamic>? targetPage;
      if (rawPages is List) {
        final editables = rawPages
            .whereType<Map<String, dynamic>>()
            .where((p) => p['isEditable'] == true && p['id'] is int)
            .toList();
        for (final p in editables) {
          final name = (p['name'] as String?) ?? '';
          if (name.startsWith('LoLBoard')) {
            targetPage = p;
            break;
          }
        }
        targetPage ??= editables.isNotEmpty ? editables.first : null;
      }

      final payload = <String, dynamic>{
        'name': 'LoLBoard: ${preset.enName}',
        'primaryStyleId': preset.primaryStyleId,
        'subStyleId': preset.subStyleId,
        'selectedPerkIds': preset.selectedPerkIds,
        'current': true,
      };

      int? activeId;
      if (targetPage != null) {
        final targetId = targetPage['id'] as int;
        // Update the existing editable page in-place (avoids "Page is not deletable" 403).
        try {
          await lcu.put('/lol-perks/v1/pages/$targetId', {
            ...payload,
            'id': targetId,
          });
          activeId = targetId;
        } on LcuException {
          // Fallback: if the page is deletable, delete and recreate.
          if (targetPage['isDeletable'] == true) {
            await lcu.delete('/lol-perks/v1/pages/$targetId');
          }
          final created = await lcu.post('/lol-perks/v1/pages', payload);
          if (created is Map<String, dynamic> && created['id'] is int) {
            activeId = created['id'] as int;
          }
        }
      } else {
        final created = await lcu.post('/lol-perks/v1/pages', payload);
        if (created is Map<String, dynamic> && created['id'] is int) {
          activeId = created['id'] as int;
        }
      }

      if (activeId != null) {
        await lcu.put('/lol-perks/v1/currentpage', activeId);
      }
      _log('[LoLBoard] applied rune preset ${preset.id}');
      await loadRunePages();
    } catch (e) {
      runesError = '$e';
      runesLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  // -------------------- PROFILE --------------------

  Future<void> _handlePhoneProfileRequest(
    WebSocketChannel channel,
    Map<String, dynamic> msg,
  ) async {
    try {
      final data = await _fetchProfileMap(
        gameName: msg['gameName'] as String?,
        tagLine: msg['tagLine'] as String?,
        platform: msg['platform'] as String?,
        forceRefresh: msg['forceRefresh'] == true,
      );
      channel.sink.add(jsonEncode({'type': 'profile_data', 'data': data}));
    } catch (e) {
      channel.sink.add(jsonEncode({'type': 'profile_error', 'message': '$e'}));
    }
  }

  Future<void> loadProfile({
    String? gameName,
    String? tagLine,
    String? platform,
    bool forceRefresh = false,
  }) async {
    profileLoading = true;
    profileError = null;
    notifyListeners();
    try {
      profileData = await _fetchProfileMap(
        gameName: gameName,
        tagLine: tagLine,
        platform: platform,
        forceRefresh: forceRefresh,
      );
    } catch (e) {
      profileError = '$e';
    } finally {
      profileLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _fetchProfileMap({
    String? gameName,
    String? tagLine,
    String? platform,
    bool forceRefresh = false,
  }) async {
    final apiKey = RiotApiService.readApiKeyFromEnv();
    if (apiKey == null || apiKey.isEmpty) {
      throw StateError(
          'RIOT_API_KEY not found in .env. Add it on PC and check Settings.');
    }

    final name = (gameName != null && gameName.trim().isNotEmpty)
        ? gameName.trim()
        : myGameName;
    final tag = (tagLine != null && tagLine.trim().isNotEmpty)
        ? tagLine.trim()
        : myTagLine;
    final plat = RiotApiService.normalizePlatform(
      (platform != null && platform.trim().isNotEmpty)
          ? platform.trim()
          : myPlatform,
    );

    if (name == null || name.isEmpty || tag == null || tag.isEmpty) {
      throw StateError(
          'Open League Client to auto-load your profile, or search Name#Tag above.');
    }

    final cacheKey = '$plat:${name.toLowerCase()}#${tag.toLowerCase()}';
    final cached = _profileCache[cacheKey];
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 2)) {
      return cached.data;
    }

    final data = await RiotApiService.fetchProfile(
      apiKey: apiKey,
      gameName: name,
      tagLine: tag,
      platform: plat,
    );
    _profileCache[cacheKey] = (at: DateTime.now(), data: data);
    return data;
  }

  Future<void> _fetchLocalSummoner(LcuClient lcu) async {
    try {
      final s = await lcu.get('/lol-summoner/v1/current-summoner');
      if (s is Map<String, dynamic>) {
        final gn = s['gameName'] as String?;
        final tl = s['tagLine'] as String?;
        if (gn != null && gn.isNotEmpty && tl != null && tl.isNotEmpty) {
          myGameName = gn;
          myTagLine = tl;
        }
      }
    } catch (_) {
      // ignore
    }
    try {
      final r = await lcu.get('/riotclient/region-locale');
      if (r is Map<String, dynamic>) {
        final webRegion = (r['webRegion'] as String?)?.toLowerCase();
        if (webRegion != null && webRegion.isNotEmpty) {
          myPlatform = RiotApiService.normalizePlatform(webRegion);
        }
      }
    } catch (_) {
      // ignore
    }
  }

  // -------------------- LCU COMMANDS & POLLING --------------------

  Future<void> _runCommand(Map<String, dynamic> msg) async {
    final lcu = _lcu;
    if (lcu == null) return;
    final type = msg['type'];
    _log('[LoLBoard] command=$type phase=$phase action=$_myActionId '
        'selectable=${_selectable.length} msg=$msg');

    if (phase == 'ReadyCheck') {
      if (type == 'accept') {
        await lcu.post('/lol-matchmaking/v1/ready-check/accept');
      } else if (type == 'decline') {
        await lcu.post('/lol-matchmaking/v1/ready-check/decline');
      }
    } else if (phase == 'ChampSelect') {
      final actionId = _myActionId;
      if (actionId == null) {
        _log('[LoLBoard] ignored: you have no active pick/ban action');
        return;
      }
      if (type == 'hover') {
        final champ = msg['championId'];
        if (!_canUse(champ)) {
          _log('[LoLBoard] hover ignored: $champ is not selectable');
        }
        if (champ is int && _canUse(champ)) {
          await lcu.patch(
            '/lol-champ-select/v1/session/actions/$actionId',
            {'championId': champ},
          );
        }
      } else if (type == 'lock') {
        final champ = msg['championId'];
        await _lock(lcu, actionId, champ is int ? champ : null);
      }
    }
    if (phase != 'ReadyCheck' && phase != 'ChampSelect') {
      _log('[LoLBoard] ignored: phase is $phase');
    }
    _poll();
  }

  Future<void> _lock(LcuClient lcu, int actionId, int? requested) async {
    final champ = (requested != null && _canUse(requested))
        ? requested
        : _myActionChampion;
    final path = '/lol-champ-select/v1/session/actions/$actionId';
    _log('[LoLBoard] lock: action=$actionId champ=$champ');
    if (champ <= 0) {
      throw StateError('No champion selected');
    }
    try {
      await lcu.patch(path, {'championId': champ, 'completed': true});
      _log('[LoLBoard] lock: PATCH completed ok');
    } on LcuException catch (e) {
      _log('[LoLBoard] lock: PATCH failed: $e');
      await lcu.patch(path, {'championId': champ});
      await lcu.post('$path/complete');
      _log('[LoLBoard] lock: POST complete ok');
    }
  }

  String _snapshotJson() => jsonEncode({
        'type': 'state',
        'lcu': lcuConnected,
        'phase': phase,
        'readyCheck': readyCheck,
        'champSelect': champSelect,
        'myGameName': myGameName,
        'myTagLine': myTagLine,
        'myPlatform': myPlatform,
      });

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      if (_lcu == null) {
        if (_tick++ % 5 != 0) return;
        final creds = await findLcuCredentials();
        if (creds == null) return;
        _lcu = LcuClient(creds);
        await _fetchLocalSummoner(_lcu!);
      }
      final lcu = _lcu!;
      if (myGameName == null) {
        await _fetchLocalSummoner(lcu);
      }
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

      Map<String, dynamic>? cs;
      if (newPhase == 'ChampSelect') {
        cs = await _fetchChampSelect(lcu);
      } else {
        _myActionId = null;
        _selectable = {};
        _allowAny = false;
      }

      _setState(connected: true, newPhase: newPhase, rc: rc, cs: cs);
    } catch (_) {
      _lcu?.close();
      _lcu = null;
      _myActionId = null;
      _selectable = {};
      _allowAny = false;
      myGameName = null;
      myTagLine = null;
      _setState(connected: false, newPhase: 'None', rc: null, cs: null);
    } finally {
      _polling = false;
    }
  }

  Future<Map<String, dynamic>?> _fetchChampSelect(LcuClient lcu) async {
    try {
      final s = await lcu.get('/lol-champ-select/v1/session');
      if (s is! Map<String, dynamic>) return null;

      final local = s['localPlayerCellId'];
      Map<String, dynamic>? mine;
      final actions = s['actions'];
      if (actions is List) {
        for (final group in actions) {
          if (group is! List) continue;
          for (final a in group) {
            if (a is Map &&
                a['actorCellId'] == local &&
                a['isInProgress'] == true &&
                a['completed'] != true &&
                (a['type'] == 'pick' || a['type'] == 'ban')) {
              mine = {
                'id': a['id'],
                'type': a['type'],
                'championId': a['championId'],
              };
            }
          }
        }
      }

      var selectable = <int>[];
      if (mine != null) {
        final path = mine['type'] == 'ban'
            ? '/lol-champ-select/v1/bannable-champion-ids'
            : '/lol-champ-select/v1/pickable-champion-ids';
        final ids = await lcu.get(path);
        if (ids is List) selectable = ids.whereType<int>().toList();
      }
      final newActionId = mine?['id'] as int?;
      if (newActionId != _myActionId) {
        _log('[LoLBoard] my action changed: $mine '
            '(selectable=${selectable.length})');
      }
      _myActionId = newActionId;
      _myActionChampion = (mine?['championId'] as int?) ?? 0;
      _selectable = selectable.toSet();
      final wasAny = _allowAny;
      _allowAny = mine != null && selectable.length < 20;
      if (_allowAny && !wasAny) {
        _log('[LoLBoard] ${mine?['type']} list from the client is too small '
            '($selectable), allowing all champions');
      }

      List<Map<String, dynamic>> team(dynamic raw) {
        if (raw is! List) return [];
        return raw
            .whereType<Map>()
            .map((p) => <String, dynamic>{
                  'cell': p['cellId'],
                  'champ': p['championId'],
                  'intent': p['championPickIntent'],
                  'pos': p['assignedPosition'],
                })
            .toList();
      }

      final bans = s['bans'];
      final timer = s['timer'];
      return {
        'localCell': local,
        'myTeam': team(s['myTeam']),
        'theirTeam': team(s['theirTeam']),
        'myBans': bans is Map ? bans['myTeamBans'] : <int>[],
        'theirBans': bans is Map ? bans['theirTeamBans'] : <int>[],
        'timer': timer is Map
            ? {
                'phase': timer['phase'],
                'msLeft': timer['adjustedTimeLeftInPhase'],
                'infinite': timer['isInfinite'],
              }
            : null,
        'myAction': mine,
        'selectable': selectable,
        'anyChampion': _allowAny,
      };
    } catch (_) {
      _myActionId = null;
      _selectable = {};
      _allowAny = false;
      return null;
    }
  }

  void _setState({
    required bool connected,
    required String newPhase,
    required Map<String, dynamic>? rc,
    required Map<String, dynamic>? cs,
  }) {
    lcuConnected = connected;
    phase = newPhase;
    readyCheck = rc;
    champSelect = cs;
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
