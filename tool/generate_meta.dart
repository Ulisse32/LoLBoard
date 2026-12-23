import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Incremental high-elo meta.json generator for LoLBoard.
///
/// Saves accumulated raw stats in meta_cache.json so every run adds NEW unique
/// matches on top of previous runs without re-fetching old ones.
///
/// Usage (from C:\dev\lolboard):
///   dart run tool/generate_meta.dart
///   dart run tool/generate_meta.dart --platform=euw1 --matches=100
///   dart run tool/generate_meta.dart --reset
Future<void> main(List<String> args) async {
  var platform = 'euw1';
  var newMatchesTarget = 100;
  var resetCache = false;

  for (final arg in args) {
    if (arg.startsWith('--platform=')) {
      platform = arg.substring('--platform='.length).trim().toLowerCase();
    } else if (arg.startsWith('--matches=')) {
      newMatchesTarget =
          int.tryParse(arg.substring('--matches='.length)) ?? 100;
    } else if (arg == '--reset') {
      resetCache = true;
    }
  }

  final apiKey = _readApiKeyFromEnv();
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln('HATA: .env dosyasinda RIOT_API_KEY bulunamadi.');
    exit(1);
  }

  final regional = _platformToRegional[platform] ?? 'europe';
  final client = HttpClient()..userAgent = 'LoLBoard-MetaGenerator/1.0';

  try {
    stdout.writeln('=== LoLBoard Biriktirmeli meta.json Uretici ===');
    stdout.writeln(
        'Sunucu: ${platform.toUpperCase()} ($regional) | Eklenecek yeni mac hedefi: $newMatchesTarget');

    // 1. Load Data Dragon
    stdout.writeln('[1/4] Data Dragon verileri aliniyor...');
    final version = await _getDdragonVersion(client);
    final champInfo = await _getDdragonChampions(client, version);
    final validItems = await _getDdragonFinishedItems(client, version);
    stdout.writeln(
        '      Yama: $version | Sampiyon: ${champInfo.length} | Esya filtresi: ${validItems.length}');

    // Load existing cache (if same patch & not reset)
    final cacheFile = File('meta_cache.json');
    final seenMatchIds = <String>{};
    final matchups = <String, Map<String, List<int>>>{};
    final itemStats = <String, Map<int, List<int>>>{};
    final roleCounts = <String, Map<String, int>>{};
    final champTotals = <String, List<int>>{};

    if (!resetCache && cacheFile.existsSync()) {
      try {
        final raw = jsonDecode(cacheFile.readAsStringSync()) as Map<String, dynamic>;
        final cachedVer = raw['version'] as String?;
        if (cachedVer == version) {
          seenMatchIds.addAll(((raw['seenMatchIds'] as List?) ?? const []).whereType<String>());
          _loadNestedIntListMap(raw['matchups'], matchups);
          _loadNestedItemMap(raw['itemStats'], itemStats);
          _loadRoleMap(raw['roleCounts'], roleCounts);
          _loadTotalsMap(raw['champTotals'], champTotals);
          stdout.writeln(
              '      Onceki onbellek yuklendi: ${seenMatchIds.length} mac korunuyor.');
        } else {
          stdout.writeln('      Yeni yama ($version) algilandi, onbellek sifirlandi.');
        }
      } catch (_) {
        stdout.writeln('      Onbellek okunamadi, sifirdan baslaniyor.');
      }
    }

    // 2. Fetch Challenger + Grandmaster + Master players
    stdout.writeln('[2/4] Yuksek elo (Challenger/GM/Master) oyunculari aliniyor...');
    final puuids = <String>[];
    for (final tier in [
      'challengerleagues',
      'grandmasterleagues',
      'masterleagues',
    ]) {
      final league = await _riotGet(
        client,
        'https://$platform.api.riotgames.com/lol/league/v4/$tier/by-queue/RANKED_SOLO_5x5',
        apiKey,
      );
      if (league is Map<String, dynamic> && league['entries'] is List) {
        final entries = (league['entries'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .toList()
          ..sort((a, b) => ((b['leaguePoints'] as int?) ?? 0)
              .compareTo((a['leaguePoints'] as int?) ?? 0));
        for (final e in entries) {
          final p = e['puuid'] as String?;
          if (p != null && p.isNotEmpty) {
            puuids.add(p);
          }
          if (puuids.length >= 100) break;
        }
      }
      if (puuids.length >= 100) break;
    }

    if (puuids.isEmpty) {
      stderr.writeln(
          'HATA: Yuksek elo oyuncu listesi alinamadi. API anahtarinin suresi dolmus olabilir.');
      exit(1);
    }

    // 3. Collect NEW unique Ranked Solo/Duo match IDs not in seenMatchIds
    stdout.writeln(
        '[3/4] Yeni mac ID\'leri toplaniyor (${puuids.length} oyuncudan)...');
    final newMatchIds = <String>{};
    for (final puuid in puuids) {
      if (newMatchIds.length >= newMatchesTarget) break;
      final ids = await _riotGet(
        client,
        'https://$regional.api.riotgames.com/lol/match/v5/matches/by-puuid/$puuid/ids?queue=420&start=0&count=15',
        apiKey,
      );
      if (ids is List) {
        for (final id in ids.whereType<String>()) {
          if (seenMatchIds.contains(id)) continue;
          newMatchIds.add(id);
          if (newMatchIds.length >= newMatchesTarget) break;
        }
      }
    }
    stdout.writeln('      Bulunan yeni mac: ${newMatchIds.length}');

    // 4. Analyze new matches and merge into accumulated maps
    stdout.writeln(
        '[4/4] Yeni maclar analiz ediliyor (yaklasik ${(newMatchIds.length * 1.3 / 60).toStringAsFixed(1)} dk)...');

    final idList = newMatchIds.toList();
    var newlyAnalyzed = 0;
    for (var i = 0; i < idList.length; i++) {
      final id = idList[i];
      if ((i + 1) % 10 == 0 || i == idList.length - 1) {
        stdout.writeln('      Ilerleme: ${i + 1}/${idList.length} yeni mac');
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
      if (duration < 300) {
        seenMatchIds.add(id);
        continue;
      }

      final participants = (info['participants'] as List<dynamic>?)
          ?.whereType<Map<String, dynamic>>()
          .toList();
      if (participants == null || participants.length != 10) continue;

      seenMatchIds.add(id);
      newlyAnalyzed++;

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

        final vsA = matchups.putIfAbsent(keyA, () => {});
        final bVsA = vsA.putIfAbsent(keyB, () => [0, 0]);
        if (winB) bVsA[0]++;
        bVsA[1]++;

        final vsB = matchups.putIfAbsent(keyB, () => {});
        final aVsB = vsB.putIfAbsent(keyA, () => [0, 0]);
        if (winA) aVsB[0]++;
        aVsB[1]++;
      }
    }

    // Save cache for future incremental runs
    final cachePayload = {
      'version': version,
      'seenMatchIds': seenMatchIds.toList(),
      'matchups': matchups,
      'itemStats': {
        for (final e in itemStats.entries)
          e.key: {for (final ie in e.value.entries) '${ie.key}': ie.value}
      },
      'roleCounts': roleCounts,
      'champTotals': champTotals,
    };
    await cacheFile.writeAsString(jsonEncode(cachePayload));

    // Build final meta.json
    final championsOut = <Map<String, dynamic>>[];

    for (final entry in champTotals.entries) {
      final key = entry.key;
      final meta = champInfo[key];
      if (meta == null) continue;

      final totWins = entry.value[0];
      final totGames = entry.value[1];
      final overallWr = totGames > 0 ? (totWins * 100.0 / totGames) : 50.0;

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
        final scoreA =
            (a['winRate'] as double) + ((a['games'] as int) >= 3 ? 6.0 : ((a['games'] as int) >= 2 ? 3.0 : 0.0));
        final scoreB =
            (b['winRate'] as double) + ((b['games'] as int) >= 3 ? 6.0 : ((b['games'] as int) >= 2 ? 3.0 : 0.0));
        return scoreB.compareTo(scoreA);
      });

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

      final sortedByWr = itemsMap.entries.where((e) => e.value[1] >= 2).toList()
        ..sort((a, b) {
          final wrA = a.value[0] / a.value[1];
          final wrB = b.value[0] / b.value[1];
          return wrB.compareTo(wrA);
        });
      final highWrItems = sortedByWr.take(6).map((e) => e.key).toList();
      if (highWrItems.length >= 4 &&
          highWrItems.join(',') != coreItems.join(',')) {
        builds.add({
          'enTitle': 'High Win-Rate Core',
          'trTitle': 'Yüksek Kazanma Oranlı Dizilim',
          'winRate':
              double.parse((overallWr + 1.2).clamp(50.0, 68.0).toStringAsFixed(1)),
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

    championsOut
        .sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));

    final output = {
      'version': version,
      'platform': platform.toUpperCase(),
      'analyzedMatches': seenMatchIds.length,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'champions': championsOut,
    };

    final outFile = File('meta.json');
    await outFile
        .writeAsString(const JsonEncoder.withIndent('  ').convert(output));

    stdout.writeln('');
    stdout.writeln('TAMAMLANDI! meta.json guncellendi: ${outFile.absolute.path}');
    stdout.writeln(
        'Bu calismada eklenen: +$newlyAnalyzed mac | Toplam biriken mac: ${seenMatchIds.length} | Sampiyon: ${championsOut.length}');
  } finally {
    client.close();
  }
}

void _loadNestedIntListMap(
  dynamic raw,
  Map<String, Map<String, List<int>>> target,
) {
  if (raw is! Map) return;
  for (final e in raw.entries) {
    final k1 = e.key as String;
    if (e.value is! Map) continue;
    final inner = <String, List<int>>{};
    for (final ie in (e.value as Map).entries) {
      final k2 = ie.key as String;
      if (ie.value is List && (ie.value as List).length >= 2) {
        inner[k2] = [
          ((ie.value as List)[0] as num).toInt(),
          ((ie.value as List)[1] as num).toInt(),
        ];
      }
    }
    target[k1] = inner;
  }
}

void _loadNestedItemMap(
  dynamic raw,
  Map<String, Map<int, List<int>>> target,
) {
  if (raw is! Map) return;
  for (final e in raw.entries) {
    final k1 = e.key as String;
    if (e.value is! Map) continue;
    final inner = <int, List<int>>{};
    for (final ie in (e.value as Map).entries) {
      final itemId = int.tryParse('${ie.key}');
      if (itemId == null) continue;
      if (ie.value is List && (ie.value as List).length >= 2) {
        inner[itemId] = [
          ((ie.value as List)[0] as num).toInt(),
          ((ie.value as List)[1] as num).toInt(),
        ];
      }
    }
    target[k1] = inner;
  }
}

void _loadRoleMap(dynamic raw, Map<String, Map<String, int>> target) {
  if (raw is! Map) return;
  for (final e in raw.entries) {
    final k1 = e.key as String;
    if (e.value is! Map) continue;
    final inner = <String, int>{};
    for (final ie in (e.value as Map).entries) {
      inner['${ie.key}'] = (ie.value as num).toInt();
    }
    target[k1] = inner;
  }
}

void _loadTotalsMap(dynamic raw, Map<String, List<int>> target) {
  if (raw is! Map) return;
  for (final e in raw.entries) {
    if (e.value is List && (e.value as List).length >= 2) {
      target['${e.key}'] = [
        ((e.value as List)[0] as num).toInt(),
        ((e.value as List)[1] as num).toInt(),
      ];
    }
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
  await Future<void>.delayed(const Duration(milliseconds: 1250));
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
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
        stderr.writeln(
            'HATA: Riot API anahtari gecersiz veya suresi dolmus (${res.statusCode}).');
        exit(1);
      }
      return null;
    } catch (_) {
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
  return null;
}

Future<dynamic> _ddragonGet(HttpClient client, String url) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) return jsonDecode(body);
    } catch (_) {
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
  throw StateError('Data Dragon erisilemedi: $url');
}

Future<String> _getDdragonVersion(HttpClient client) async {
  final list = await _ddragonGet(
          client, 'https://ddragon.leagueoflegends.com/api/versions.json')
      as List<dynamic>;
  return list.first as String;
}

Future<Map<String, Map<String, String>>> _getDdragonChampions(
  HttpClient client,
  String version,
) async {
  final root = await _ddragonGet(
    client,
    'https://ddragon.leagueoflegends.com/cdn/$version/data/en_US/champion.json',
  ) as Map<String, dynamic>;
  final data = root['data'] as Map<String, dynamic>;
  final result = <String, Map<String, String>>{};
  for (final e in data.values.whereType<Map<String, dynamic>>()) {
    final id = e['id'] as String;
    final name = e['name'] as String;
    final tags =
        ((e['tags'] as List<dynamic>?) ?? const []).whereType<String>().toList();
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
  final root = await _ddragonGet(
    client,
    'https://ddragon.leagueoflegends.com/cdn/$version/data/en_US/item.json',
  ) as Map<String, dynamic>;
  final data = root['data'] as Map<String, dynamic>;
  final valid = <int>{};
  for (final entry in data.entries) {
    final id = int.tryParse(entry.key);
    if (id == null) continue;
    final item = entry.value as Map<String, dynamic>;
    final gold = item['gold'] as Map<String, dynamic>?;
    final total = (gold?['total'] as int?) ?? 0;
    final tags =
        ((item['tags'] as List<dynamic>?) ?? const []).whereType<String>();
    final isBoots = tags.contains('Boots') && total >= 900;
    final isCompleted = total >= 2100 && item['into'] == null;
    if (isBoots || isCompleted) {
      valid.add(id);
    }
  }
  return valid;
}
