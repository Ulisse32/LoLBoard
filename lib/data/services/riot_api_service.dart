import 'dart:convert';
import 'dart:io';

/// Riot API calls (used only on the PC so the API key never leaves the PC).
class RiotApiService {
  static String? _cachedDdragonVersion;

  static const Map<String, String> _regionAliasToPlatform = {
    'tr': 'tr1',
    'euw': 'euw1',
    'eune': 'eun1',
    'na': 'na1',
    'br': 'br1',
    'jp': 'jp1',
    'lan': 'la1',
    'las': 'la2',
    'oce': 'oc1',
    'me': 'me1',
    'ph': 'ph2',
    'sg': 'sg2',
    'th': 'th2',
    'tw': 'tw2',
    'vn': 'vn2',
    'kr': 'kr',
    'ru': 'ru',
  };

  static const Map<String, String> _platformToRegional = {
    'tr1': 'europe',
    'euw1': 'europe',
    'eun1': 'europe',
    'ru': 'europe',
    'me1': 'europe',
    'na1': 'americas',
    'br1': 'americas',
    'la1': 'americas',
    'la2': 'americas',
    'kr': 'asia',
    'jp1': 'asia',
    'oc1': 'sea',
    'ph2': 'sea',
    'sg2': 'sea',
    'th2': 'sea',
    'tw2': 'sea',
    'vn2': 'sea',
  };

  /// Normalizes LCU region codes (e.g. 'tr', 'euw', 'eune') to Riot API
  /// platform routing values (e.g. 'tr1', 'euw1', 'eun1').
  static String normalizePlatform(String raw) {
    final cleaned = raw.trim().toLowerCase();
    return _regionAliasToPlatform[cleaned] ?? cleaned;
  }

  /// Reads RIOT_API_KEY from .env in the working directory or executable directory.
  static String? readApiKeyFromEnv() {
    final candidates = <File>[
      File('${Directory.current.path}${Platform.pathSeparator}.env'),
      File(
          '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}.env'),
    ];
    for (final file in candidates) {
      if (!file.existsSync()) continue;
      try {
        for (final rawLine in file.readAsLinesSync()) {
          final line = rawLine.trim();
          if (line.isEmpty || line.startsWith('#')) continue;
          final idx = line.indexOf('=');
          if (idx <= 0) continue;
          final k = line.substring(0, idx).trim();
          if (k == 'RIOT_API_KEY') {
            var v = line.substring(idx + 1).trim();
            if ((v.startsWith('"') && v.endsWith('"')) ||
                (v.startsWith("'") && v.endsWith("'"))) {
              v = v.substring(1, v.length - 1).trim();
            }
            if (v.isNotEmpty) return v;
          }
        }
      } catch (_) {
        // ignore read error
      }
    }
    return null;
  }

  /// Returns the HTTP status: 200 = key works, 401/403 = invalid or expired.
  static Future<int> checkKey(String key, {String platform = 'tr1'}) async {
    final plat = normalizePlatform(platform);
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(
          'https://$plat.api.riotgames.com/lol/status/v4/platform-data'));
      request.headers.set('X-Riot-Token', key);
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      await response.drain<void>();
      return response.statusCode;
    } finally {
      client.close();
    }
  }

  static Future<String> _getDdragonVersion(HttpClient client) async {
    if (_cachedDdragonVersion != null) return _cachedDdragonVersion!;
    try {
      final req = await client.getUrl(
          Uri.parse('https://ddragon.leagueoflegends.com/api/versions.json'));
      final res = await req.close().timeout(const Duration(seconds: 10));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) {
        final list = jsonDecode(body) as List<dynamic>;
        if (list.isNotEmpty && list.first is String) {
          _cachedDdragonVersion = list.first as String;
          return _cachedDdragonVersion!;
        }
      }
    } catch (_) {
      // fallback below
    }
    return '15.1.1';
  }

  static Future<dynamic> _getJson(
    HttpClient client,
    String url,
    String apiKey,
  ) async {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('X-Riot-Token', apiKey);
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 200) {
      return jsonDecode(body);
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw RiotApiException(
        res.statusCode,
        'API key invalid or expired (401/403). Renew it on Riot Developer Portal.',
      );
    }
    if (res.statusCode == 404) {
      throw RiotApiException(404, 'Player not found (404).');
    }
    if (res.statusCode == 429) {
      throw RiotApiException(
          429, 'Rate limit exceeded (429). Try again in a moment.');
    }
    throw RiotApiException(
        res.statusCode, 'Riot API error (${res.statusCode}).');
  }

  /// Fetches full profile: account, summoner, ranked entries, last 10 matches,
  /// and aggregated champion stats.
  static Future<Map<String, dynamic>> fetchProfile({
    required String apiKey,
    required String gameName,
    required String tagLine,
    required String platform,
  }) async {
    final plat = normalizePlatform(platform);
    final regional = _platformToRegional[plat] ?? 'europe';
    final client = HttpClient();

    try {
      final ddragonVersion = await _getDdragonVersion(client);

      // 1. Account-V1 (by Riot ID)
      final encodedName = Uri.encodeComponent(gameName.trim());
      final encodedTag = Uri.encodeComponent(tagLine.trim());
      final account = await _getJson(
        client,
        'https://$regional.api.riotgames.com/riot/account/v1/accounts/by-riot-id/$encodedName/$encodedTag',
        apiKey,
      ) as Map<String, dynamic>;

      final puuid = account['puuid'] as String;
      final resolvedName = (account['gameName'] as String?) ?? gameName;
      final resolvedTag = (account['tagLine'] as String?) ?? tagLine;

      // 2. Summoner-V4 (by PUUID)
      final summoner = await _getJson(
        client,
        'https://$plat.api.riotgames.com/lol/summoner/v4/summoners/by-puuid/$puuid',
        apiKey,
      ) as Map<String, dynamic>;

      final profileIconId = (summoner['profileIconId'] as int?) ?? 29;
      final summonerLevel = (summoner['summonerLevel'] as int?) ?? 1;
      final summonerId = summoner['id'] as String?;

      // 3. League-V4 (by PUUID, fallback to by-summoner)
      List<dynamic> leagueEntries = [];
      try {
        final raw = await _getJson(
          client,
          'https://$plat.api.riotgames.com/lol/league/v4/entries/by-puuid/$puuid',
          apiKey,
        );
        if (raw is List) leagueEntries = raw;
      } catch (_) {
        if (summonerId != null && summonerId.isNotEmpty) {
          try {
            final raw = await _getJson(
              client,
              'https://$plat.api.riotgames.com/lol/league/v4/entries/by-summoner/$summonerId',
              apiKey,
            );
            if (raw is List) leagueEntries = raw;
          } catch (_) {
            // unranked or unavailable
          }
        }
      }

      Map<String, dynamic>? soloRank;
      Map<String, dynamic>? flexRank;
      for (final entry in leagueEntries.whereType<Map<String, dynamic>>()) {
        final queue = entry['queueType'] as String?;
        final parsed = {
          'tier': entry['tier'] ?? 'UNRANKED',
          'rank': entry['rank'] ?? '',
          'lp': entry['leaguePoints'] ?? 0,
          'wins': entry['wins'] ?? 0,
          'losses': entry['losses'] ?? 0,
        };
        if (queue == 'RANKED_SOLO_5x5') {
          soloRank = parsed;
        } else if (queue == 'RANKED_FLEX_SR') {
          flexRank = parsed;
        }
      }

      // 4. Match-V5 (last 10 match IDs)
      List<String> matchIds = [];
      try {
        final idsRaw = await _getJson(
          client,
          'https://$regional.api.riotgames.com/lol/match/v5/matches/by-puuid/$puuid/ids?start=0&count=10',
          apiKey,
        );
        if (idsRaw is List) {
          matchIds = idsRaw.whereType<String>().toList();
        }
      } catch (_) {
        // ignore if match history fails
      }

      final matches = <Map<String, dynamic>>[];
      final champAgg = <String, Map<String, dynamic>>{};

      for (final id in matchIds) {
        try {
          final m = await _getJson(
            client,
            'https://$regional.api.riotgames.com/lol/match/v5/matches/$id',
            apiKey,
          ) as Map<String, dynamic>;
          final info = m['info'] as Map<String, dynamic>?;
          if (info == null) continue;
          final participants = info['participants'] as List<dynamic>?;
          if (participants == null) continue;

          Map<String, dynamic>? me;
          for (final p in participants.whereType<Map<String, dynamic>>()) {
            if (p['puuid'] == puuid) {
              me = p;
              break;
            }
          }
          if (me == null) continue;

          final champName = (me['championName'] as String?) ?? 'Unknown';
          final kills = (me['kills'] as int?) ?? 0;
          final deaths = (me['deaths'] as int?) ?? 0;
          final assists = (me['assists'] as int?) ?? 0;
          final win = (me['win'] as bool?) ?? false;
          final cs = ((me['totalMinionsKilled'] as int?) ?? 0) +
              ((me['neutralMinionsKilled'] as int?) ?? 0);
          final durationSec = (info['gameDuration'] as int?) ?? 0;
          final queueId = (info['queueId'] as int?) ?? 0;
          final gameCreation = (info['gameCreation'] as int?) ?? 0;

          matches.add({
            'matchId': id,
            'championName': champName,
            'kills': kills,
            'deaths': deaths,
            'assists': assists,
            'win': win,
            'cs': cs,
            'durationSec': durationSec,
            'queueId': queueId,
            'gameCreation': gameCreation,
          });

          final agg = champAgg.putIfAbsent(
            champName,
            () => {
              'championName': champName,
              'games': 0,
              'wins': 0,
              'kills': 0,
              'deaths': 0,
              'assists': 0,
            },
          );
          agg['games'] = (agg['games'] as int) + 1;
          if (win) agg['wins'] = (agg['wins'] as int) + 1;
          agg['kills'] = (agg['kills'] as int) + kills;
          agg['deaths'] = (agg['deaths'] as int) + deaths;
          agg['assists'] = (agg['assists'] as int) + assists;
        } catch (_) {
          // skip failed single match
        }
      }

      final champStats = champAgg.values.toList()
        ..sort((a, b) => (b['games'] as int).compareTo(a['games'] as int));

      return {
        'ddragonVersion': ddragonVersion,
        'gameName': resolvedName,
        'tagLine': resolvedTag,
        'platform': plat.toUpperCase(),
        'profileIconId': profileIconId,
        'summonerLevel': summonerLevel,
        'soloRank': soloRank,
        'flexRank': flexRank,
        'matches': matches,
        'championStats': champStats.take(6).toList(),
        'fetchedAt': DateTime.now().millisecondsSinceEpoch,
      };
    } finally {
      client.close();
    }
  }
}

class RiotApiException implements Exception {
  RiotApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => message;
}
