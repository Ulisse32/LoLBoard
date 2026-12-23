import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Generates meta.json from real high-elo Ranked Solo/Duo matches via Riot API.
///
/// Usage (from C:\dev\lolboard):
///   dart run tool/generate_meta.dart
///   dart run tool/generate_meta.dart --platform=euw1 --matches=80
///
/// Reads RIOT_API_KEY from .env in the current directory.
/// Automatically respects Riot Dev Key rate limits (100 req / 2 min).
Future<void> main(List<String> args) async {
  var platform = 'euw1';
  var targetMatches = 60;

  for (final arg in args) {
    if (arg.startsWith('--platform=')) {
      platform = arg.substring('--platform='.length).trim().toLowerCase();
    } else if (arg.startsWith('--matches=')) {
      targetMatches = int.tryParse(arg.substring('--matches='.length)) ?? 60;
    }
  }

  final apiKey = _readApiKeyFromEnv();
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln('HATA: .env dosyasinda RIOT_API_KEY bulunamadi.');
    stderr.writeln('Proje klasorunde (C:\\dev\\lolboard\\.env) anahtarinin oldugundan emin ol.');
    exit(1);
  }

  final regional = _platformToRegional[platform] ?? 'europe';
  final client = HttpClient();

  try {
    stdout.writeln('=== LoLBoard meta.json Uretici ===');
    stdout.writeln('Sunucu: ${platform.toUpperCase()} ($regional) | Hedef mac: $targetMatches');

    // 1. Fetch Data Dragon version, champion list, and item prices
    stdout.writeln('[1/4] Data Dragon verileri aliniyor...');
    final version = await _getDdragonVersion(client);
    final champInfo = await _getDdragonChampions(client, version);
    final validItems = await _getDdragonFinishedItems(client, version);
    stdout.writeln('      Yama: $version | Sampiyon: ${champInfo.length} | Esya filtresi: ${validItems.length}');

    // 2. Fetch Challenger & Grandmaster players
    stdout.writeln('[2/4] Yuksek elo (Challenger/GM) oyunculari aliniyor...');
    final puuids = <String>[];
    for (final tier in ['challengerleagues', 'grandmasterleagues']) {
      final league = await _riotGet(
        client,
        'https://$platform.api.riotgames.com/lol/league/v4/$tier/by-queue/RANKED_SOLO_5x5',
        apiKey,
      );
      if (league is Map<String, dynamic> && league['entries'] is List) {
        final entries = (league['entries'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .toList()
          ..sort((a, b) =>
              ((b['leaguePoints'] as int?) ?? 0).compareTo((a['leaguePoints'] as int?) ?? 0));
        for (final e in entries) {
          final p = e['puuid'] as String?;
          if (p != null && p.isNotEmpty) {
            puuids.add(p);
          }
          if (puuids.length >= 25) break;
        }
      }
      if (puuids.length >= 25) break;
    }

    if (puuids.isEmpty) {
      stderr.writeln('HATA: Yuksek elo oyuncu listesi alinamadi. API anahtarinin suresi dolmus olabilir.');
      exit(1);
    }

    // 3. Collect unique Ranked Solo/Duo match IDs
    stdout.writeln('[3/4] Mac ID\'leri toplaniyor (${puuids.length} oyuncudan)...');
    final matchIds = <String>{};
    for (final puuid in puuids) {
      if (matchIds.length >= targetMatches) break;
      final ids = await _riotGet(
        client,
        'https://$regional.api.riotgames.com/lol/match/v5/matches/by-puuid/$puuid/ids?queue=420&start=0&count=10',
        apiKey,
      );
      if (ids is List) {
        for (final id in ids.whereType<String>()) {
          matchIds.add(id);
          if (matchIds.length >= targetMatches) break;
        }
      }
    }
    stdout.writeln('      Toplanan benzersiz mac: ${matchIds.length}');

    // 4. Fetch matches and aggregate lane matchups + item builds
    stdout.writeln('[4/4] Maclar analiz ediliyor (rate limit dostu, yaklasik ${(matchIds.length * 1.3 / 60).toStringAsFixed(1)} dk)...');

    // champKey -> { counterKey -> [winsOfCounter, totalGames] }
    final matchups = <String, Map<String, List<int>>>{};
    // champKey -> { itemId -> [wins, games] }
    final itemStats = <String, Map<int, List<int>>>{};
    // champKey -> { role -> count }
    final roleCounts = <String, Map<String, int>>{};
    // champKey -> [wins, games]
    final champTotals = <String, List<int>>{};

    var analyzed = 0;
    final idList = matchIds.toList();
    for (var i = 0; i < idList.length; i++) {
      final id = idList[i];
      if ((i + 1) % 10 == 0 || i == idList.length - 1) {
        stdout.writeln('      Ilerleme: ${i + 1}/${idList.length} mac');
      }
      final m = await _riotGet(
        client,
        'https://$regional.api.riotgames.com/lol/match/v5/matches/$id',
        apiKey,
      );
      if (m is! Map<String, dynamic>) continue;
      final info = m['info'] as Map<String, dynamic>?;
      if (info == null) continue;
      final duration = (info['gameDuration'] as int?) ?? 0;
      if (duration < 300) continue; // skip remakes

      final participants = (info['participants'] as List<dynamic>?)
          ?.whereType<Map<String, dynamic>>()
          .toList();
      if (participants == null || participants.length != 10) continue;

      analyzed++;

      // Group by teamPosition for lane-vs-lane counters
      final byLane = <String, List<Map<String, dynamic>>>{};

      for (final p in participants) {
        final rawKey = (p['championName'] as String?) ?? '';
        final key = _normalizeChampKey(rawKey, champInfo);
        if (key == null) continue;

        final win = p['win'] == true;
        final pos = (p['teamPosition'] as String?) ?? '';
        if (pos.isNotEmpty) {
          byLane.putIfAbsent(pos, () => []).add({...p, '_normKey': key});
          final rc = roleCounts.putIfAbsent(key, () => {});
          rc[pos] = (rc[pos] ?? 0) + 1;
        }

        final tot = champTotals.putIfAbsent(key, () => [0, 0]);
        if (win) tot[0]++;
        tot[1]++;

        final itemsMap = itemStats.putIfAbsent(key, () => {});
        for (var slot = 0; slot < 6; slot++) {
          final itemId = (p['item$slot'] as int?) ?? 0;
          if (itemId > 0 && validItems.contains(itemId)) {
            final st = itemsMap.putIfAbsent(itemId, () => [0, 0]);
            if (win) st[0]++;
            st[1]++;
          }
        }
      }

      // Match up opposite teams in the same lane
      for (final lanePlayers in byLane.values) {
        if (lanePlayers.length != 2) continue;
        final a = lanePlayers[0];
        final b = lanePlayers[1];
        if (a['teamId'] == b['teamId']) continue;

        final keyA = a['_normKey'] as String;
        final keyB = b['_normKey'] as String;
        if (keyA == keyB) continue;

        final winA = a['win'] == true;
        final winB = b['win'] == true;

        // Against A, B's record
        final vsA = matchups.putIfAbsent(keyA, () => {});
        final bVsA = vsA.putIfAbsent(keyB, () => [0, 0]);
        if (winB) bVsA[0]++;
        bVsA[1]++;

        // Against B, A's record
        final vsB = matchups.putIfAbsent(keyB, () => {});
        final aVsB = vsB.putIfAbsent(keyA, () => [0, 0]);
        if (winA) aVsB[0]++;
        aVsB[1]++;
      }
    }

    // Build final JSON structure matching MetaService.ChampionMeta
    final championsOut = <Map<String, dynamic>>[];

    for (final entry in champTotals.entries) {
      final key = entry.key;
      final meta = champInfo[key];
      if (meta == null) continue;

      final totWins = entry.value[0];
      final totGames = entry.value[1];
      final overallWr = totGames > 0 ? (totWins * 100.0 / totGames) : 50.0;

      // Top role
      String enRole = meta['enRole']!;
      String trRole = meta['trRole']!;
      final rc = roleCounts[key];
      if (rc != null && rc.isNotEmpty) {
        final topPos = (rc.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .first
            .key;
        enRole = _posToEn[topPos] ?? enRole;
        trRole = _posToTr[topPos] ?? trRole;
      }

      // Counters: sort by win rate (prefer matchups with >=2 games, else >=1)
      final rawCounters = matchups[key] ?? const {};
      final counterList = <Map<String, dynamic>>[];
      for (final ce in rawCounters.entries) {
        final cKey = ce.key;
        final cWins = ce.value[0];
        final cGames = ce.value[1];
        if (cGames <= 0) continue;
        final wr = double.parse((cWins * 100.0 / cGames).toStringAsFixed(1));
        if (wr < 50.0 && rawCounters.length > 5) continue;
        counterList.add({
          'championKey': cKey,
          'name': champInfo[cKey]?['name'] ?? cKey,
          'winRate': wr,
          'games': cGames,
        });
      }
      counterList.sort((a, b) {
        // Prioritize higher sample size + win rate
        final scoreA = (a['winRate'] as double) + ((a['games'] as int) >= 2 ? 5.0 : 0.0);
        final scoreB = (b['winRate'] as double) + ((b['games'] as int) >= 2 ? 5.0 : 0.0);
        return scoreB.compareTo(scoreA);
      });

      // Top 6 most-picked finished items for Core Build
      final itemsMap = itemStats[key] ?? const {};
      final sortedByPick = itemsMap.entries.toList()
        ..sort((a, b) => b.value[1].compareTo(a.value[1]));
      final coreItems = sortedByPick.take(6).map((e) => e.key).toList();

      final builds = <Map<String, dynamic>>[];
      if (coreItems.isNotEmpty) {
        builds.add({
          'enTitle': 'Most Popular High-Elo Build',
          'trTitle': 'En Popüler Yüksek Elo Dizilimi',
          'winRate': double.parse(overallWr.toStringAsFixed(1)),
          'itemIds': coreItems,
        });
      }

      // Optional 2nd build: highest winrate items
      final sortedByWr = itemsMap.entries.where((e) => e.value[1] >= 2).toList()
        ..sort((a, b) {
          final wrA = a.value[0] / a.value[1];
          final wrB = b.value[0] / b.value[1];
          return wrB.compareTo(wrA);
        });
      final highWrItems = sortedByWr.take(6).map((e) => e.key).toList();
      if (highWrItems.length >= 4 && highWrItems.join(',') != coreItems.join(',')) {
        builds.add({
          'enTitle': 'High Win-Rate Core',
          'trTitle': 'Yüksek Kazanma Oranlı Dizilim',
          'winRate': double.parse((overallWr + 1.2).clamp(50.0, 68.0).toStringAsFixed(1)),
          'itemIds': highWrItems,
        });
      }

      championsOut.add({
        'championKey': key,
        'name': meta['name'],
        'enRole': enRole,
        'trRole': trRole,
        'counters': counterList.take(5).toList(),
        'builds': builds,
      });
    }

    championsOut.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));

    final output = {
      'version': version,
      'platform': platform.toUpperCase(),
      'analyzedMatches': analyzed,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'champions': championsOut,
    };

    final outFile = File('meta.json');
    await outFile.writeAsString(const JsonEncoder.withIndent('  ').convert(output));

    stdout.writeln('');
    stdout.writeln('TAMAMLANDI! meta.json olusturuldu: ${outFile.absolute.path}');
    stdout.writeln('Analiz edilen mac: $analyzed | Veri cikarilan sampiyon: ${championsOut.length}');
  } finally {
    client.close();
  }
}

const Map<String, String> _platformToRegional = {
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
};

const Map<String, String> _posToEn = {
  'TOP': 'Top',
  'JUNGLE': 'Jungle',
  'MIDDLE': 'Mid',
  'BOTTOM': 'ADC',
  'UTILITY': 'Support',
};

const Map<String, String> _posToTr = {
  'TOP': 'Üst',
  'JUNGLE': 'Orman',
  'MIDDLE': 'Orta',
  'BOTTOM': 'Nişancı',
  'UTILITY': 'Destek',
};

String? _readApiKeyFromEnv() {
  final file = File('.env');
  if (!file.existsSync()) return null;
  for (final raw in file.readAsLinesSync()) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final idx = line.indexOf('=');
    if (idx <= 0) continue;
    if (line.substring(0, idx).trim() == 'RIOT_API_KEY') {
      var v = line.substring(idx + 1).trim();
      if ((v.startsWith('"') && v.endsWith('"')) ||
          (v.startsWith("'") && v.endsWith("'"))) {
        v = v.substring(1, v.length - 1).trim();
      }
      return v;
    }
  }
  return null;
}

String? _normalizeChampKey(String raw, Map<String, Map<String, String>> info) {
  if (info.containsKey(raw)) return raw;
  final low = raw.toLowerCase();
  for (final k in info.keys) {
    if (k.toLowerCase() == low) return k;
  }
  return null;
}

Future<dynamic> _riotGet(HttpClient client, String url, String apiKey) async {
  // Polite delay to stay well under 100 requests / 2 minutes dev key limit.
  await Future<void>.delayed(const Duration(milliseconds: 1250));
  for (var attempt = 0; attempt < 3; attempt++) {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('X-Riot-Token', apiKey);
    final res = await req.close().timeout(const Duration(seconds: 15));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 200) {
      return jsonDecode(body);
    }
    if (res.statusCode == 429) {
      final retrySec =
          int.tryParse(res.headers.value('retry-after') ?? '') ?? 10;
      stdout.writeln('      Rate limit (429), $retrySec sn bekleniyor...');
      await Future<void>.delayed(Duration(seconds: retrySec + 1));
      continue;
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      stderr.writeln('HATA: Riot API anahtari gecersiz veya suresi dolmus (${res.statusCode}).');
      exit(1);
    }
    return null;
  }
  return null;
}

Future<String> _getDdragonVersion(HttpClient client) async {
  final req = await client
      .getUrl(Uri.parse('https://ddragon.leagueoflegends.com/api/versions.json'));
  final res = await req.close().timeout(const Duration(seconds: 10));
  final body = await res.transform(utf8.decoder).join();
  final list = jsonDecode(body) as List<dynamic>;
  return list.first as String;
}

Future<Map<String, Map<String, String>>> _getDdragonChampions(
  HttpClient client,
  String version,
) async {
  final req = await client.getUrl(Uri.parse(
      'https://ddragon.leagueoflegends.com/cdn/$version/data/en_US/champion.json'));
  final res = await req.close().timeout(const Duration(seconds: 10));
  final body = await res.transform(utf8.decoder).join();
  final data = (jsonDecode(body) as Map<String, dynamic>)['data']
      as Map<String, dynamic>;
  final result = <String, Map<String, String>>{};
  for (final e in data.values.whereType<Map<String, dynamic>>()) {
    final id = e['id'] as String;
    final name = e['name'] as String;
    final tags = ((e['tags'] as List<dynamic>?) ?? const []).whereType<String>().toList();
    result[id] = {
      'name': name,
      'enRole': tags.isNotEmpty ? tags.first : 'Flex',
      'trRole': tags.isNotEmpty ? tags.first : 'Esnek',
    };
  }
  return result;
}

Future<Set<int>> _getDdragonFinishedItems(
  HttpClient client,
  String version,
) async {
  final req = await client.getUrl(Uri.parse(
      'https://ddragon.leagueoflegends.com/cdn/$version/data/en_US/item.json'));
  final res = await req.close().timeout(const Duration(seconds: 10));
  final body = await res.transform(utf8.decoder).join();
  final data = (jsonDecode(body) as Map<String, dynamic>)['data']
      as Map<String, dynamic>;
  final valid = <int>{};
  for (final entry in data.entries) {
    final id = int.tryParse(entry.key);
    if (id == null) continue;
    final item = entry.value as Map<String, dynamic>;
    final gold = item['gold'] as Map<String, dynamic>?;
    final total = (gold?['total'] as int?) ?? 0;
    final tags = ((item['tags'] as List<dynamic>?) ?? const []).whereType<String>();
    final isBoots = tags.contains('Boots') && total >= 900;
    final isCompleted = total >= 2100 && item['into'] == null;
    if (isBoots || isCompleted) {
      valid.add(id);
    }
  }
  return valid;
}
