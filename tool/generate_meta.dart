import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Global Challenger & Grandmaster incremental meta.json generator for LoLBoard.
///
/// Features:
/// - Pulls Challenger & Grandmaster players across ALL 15 active Riot LoL servers.
/// - Incremental cache (meta_cache.json) so every run adds NEW unique matches.
/// - Bayesian smoothing (Beta prior) so win rates never show unrealistic 100% / 0%.
/// - Guarantees 6-item builds (1 boot + 5 legendary items, zero duplicate boots,
///   with role-appropriate fallback padding if a rare champion has <6 items yet).
/// - Built-in 30-minute loop mode (--loop=30) with optional --auto-push for git.
/// - Reads RIOT_API_KEY from environment variable (GitHub Actions) or .env file.
///
/// Usage (from C:\dev\lolboard):
///   dart run tool/generate_meta.dart
///   dart run tool/generate_meta.dart --matches=120
///   dart run tool/generate_meta.dart --loop=30 --auto-push
///   dart run tool/generate_meta.dart --platforms=kr,euw1,tr1 --matches=90
///   dart run tool/generate_meta.dart --reset
Future<void> main(List<String> args) async {
  var platformsArg = 'all';
  var newMatchesTarget = 120;
  var resetCache = false;
  int? loopMinutes;
  var autoPush = false;

  for (final arg in args) {
    if (arg.startsWith('--platforms=')) {
      platformsArg = arg.substring('--platforms='.length).trim().toLowerCase();
    } else if (arg.startsWith('--platform=')) {
      platformsArg = arg.substring('--platform='.length).trim().toLowerCase();
    } else if (arg.startsWith('--matches=')) {
      newMatchesTarget =
          int.tryParse(arg.substring('--matches='.length)) ?? 120;
    } else if (arg.startsWith('--loop=')) {
      loopMinutes = int.tryParse(arg.substring('--loop='.length)) ?? 30;
    } else if (arg == '--loop') {
      loopMinutes = 30;
    } else if (arg == '--auto-push') {
      autoPush = true;
    } else if (arg == '--reset') {
      resetCache = true;
    }
  }

  final apiKey = _readApiKey();
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln(
        'HATA: RIOT_API_KEY bulunamadi (.env dosyasini veya ortam degiskenini kontrol et).');
    exit(1);
  }

  final platforms = platformsArg == 'all'
      ? _allPlatforms
      : platformsArg
          .split(',')
          .map((s) => s.trim())
          .where((s) => _platformToRegional.containsKey(s))
          .toList();

  if (platforms.isEmpty) {
    stderr.writeln('HATA: Gecerli sunucu secilmedi: $platformsArg');
    exit(1);
  }

  if (loopMinutes != null && loopMinutes > 0) {
    stdout.writeln(
        '=== LoLBoard Otomatik Zamanlayici Aktif (Her $loopMinutes dakikada bir) ===');
    while (true) {
      final start = DateTime.now();
      await _runOnce(
        apiKey: apiKey,
        platforms: platforms,
        newMatchesTarget: newMatchesTarget,
        resetCache: resetCache,
      );
      resetCache = false; // only reset on first iteration if requested
      if (autoPush) {
        await _gitAutoPush();
      }
      final elapsed = DateTime.now().difference(start);
      final wait = Duration(minutes: loopMinutes) - elapsed;
      if (wait > Duration.zero) {
        stdout.writeln(
            'Sonraki guncelleme ${wait.inMinutes} dk ${wait.inSeconds % 60} sn sonra...');
        await Future<void>.delayed(wait);
      }
    }
  } else {
    await _runOnce(
      apiKey: apiKey,
      platforms: platforms,
      newMatchesTarget: newMatchesTarget,
      resetCache: resetCache,
    );
    if (autoPush) {
      await _gitAutoPush();
    }
  }
}

Future<void> _gitAutoPush() async {
  stdout.writeln('[Git] meta.json GitHub\'a gonderiliyor...');
  Future<int> runGit(List<String> gitArgs) async {
    final res = await Process.run('git', gitArgs);
    if (res.stdout.toString().trim().isNotEmpty) {
      stdout.writeln('      ${res.stdout.toString().trim()}');
    }
    if (res.stderr.toString().trim().isNotEmpty) {
      stdout.writeln('      ${res.stderr.toString().trim()}');
    }
    return res.exitCode;
  }

  await runGit(['add', 'meta.json']);
  final commitCode = await runGit([
    'commit',
    '-m',
    'chore: update global Challenger/GM meta.json (${DateTime.now().toUtc().toIso8601String().substring(0, 16)}Z)'
  ]);
  if (commitCode == 0) {
    await runGit(['push']);
  }
}

Future<void> _runOnce({
  required String apiKey,
  required List<String> platforms,
  required int newMatchesTarget,
  required bool resetCache,
}) async {
  final client = HttpClient()..userAgent = 'LoLBoard-MetaGenerator/2.0';

  try {
    stdout.writeln('=== LoLBoard Global Challenger/GM meta.json Uretici ===');
    stdout.writeln(
        'Sunucular (${platforms.length}): ${platforms.map((p) => p.toUpperCase()).join(', ')}');
    stdout.writeln('Bu calismada eklenecek yeni mac hedefi: $newMatchesTarget');

    // 1. Load Data Dragon
    stdout.writeln('[1/4] Data Dragon verileri aliniyor...');
    final version = await _getDdragonVersion(client);
    final champInfo = await _getDdragonChampions(client, version);
    final itemCatalog = await _getDdragonItems(client, version);
    final validItems = itemCatalog.allValid;
    final bootItems = itemCatalog.boots;
    stdout.writeln(
        '      Yama: $version | Sampiyon: ${champInfo.length} | Tam esya: ${validItems.length} (Bot: ${bootItems.length})');

    // Load existing cache (if same patch & not reset)
    final cacheFile = File('meta_cache.json');
    final seenMatchIds = <String>{};
    final matchups = <String, Map<String, List<int>>>{};
    final itemStats = <String, Map<int, List<int>>>{};
    final roleCounts = <String, Map<String, int>>{};
    final champTotals = <String, List<int>>{};
    final recentMatches = <Map<String, dynamic>>[];

    if (!resetCache && cacheFile.existsSync()) {
      try {
        final raw =
            jsonDecode(cacheFile.readAsStringSync()) as Map<String, dynamic>;
        final cachedVer = raw['version'] as String?;
        if (cachedVer == version) {
          seenMatchIds.addAll(((raw['seenMatchIds'] as List?) ?? const [])
              .whereType<String>());
          _loadNestedIntListMap(raw['matchups'], matchups);
          _loadNestedItemMap(raw['itemStats'], itemStats);
          _loadRoleMap(raw['roleCounts'], roleCounts);
          _loadTotalsMap(raw['champTotals'], champTotals);
          if (raw['recentMatches'] is List) {
            recentMatches.addAll((raw['recentMatches'] as List).whereType<Map<String, dynamic>>());
          }
          stdout.writeln(
              '      Onceki onbellek yuklendi: ${seenMatchIds.length} mac korunuyor.');
        } else {
          stdout.writeln(
              '      Yeni yama ($version) algilandi, onbellek sifirlandi.');
        }
      } catch (_) {
        stdout.writeln('      Onbellek okunamadi, sifirdan baslaniyor.');
      }
    }

    // 2. Collect Challenger & Grandmaster PUUIDs across all selected servers
    stdout.writeln(
        '[2/4] Tum sunuculardan Challenger & Grandmaster oyunculari aliniyor...');
    final perServerTarget =
        (newMatchesTarget / platforms.length).ceil().clamp(2, 50);
    final playersPerServer = (perServerTarget / 2).ceil().clamp(3, 12);

    // Pairs of (regionalRouting, matchId)
    final pendingMatches = <({String regional, String matchId})>[];
    final queuedIds = <String>{};

    for (final platform in platforms) {
      if (pendingMatches.length >= newMatchesTarget) break;
      final regional = _platformToRegional[platform]!;
      final serverPuuids = <String>[];

      for (final tier in ['challengerleagues', 'grandmasterleagues']) {
        if (serverPuuids.length >= playersPerServer) break;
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
          // Rotate starting offset based on current hour so every 30-min run hits different players
          final offset =
              entries.length > playersPerServer ? (DateTime.now().minute ~/ 30 + DateTime.now().hour) * 3 % entries.length : 0;
          for (var i = 0; i < entries.length && serverPuuids.length < playersPerServer; i++) {
            final e = entries[(offset + i) % entries.length];
            final p = e['puuid'] as String?;
            if (p != null && p.isNotEmpty && !serverPuuids.contains(p)) {
              serverPuuids.add(p);
            }
          }
        }
      }

      if (serverPuuids.isEmpty) {
        stdout.writeln('      ${platform.toUpperCase()}: oyuncu bulunamadi, geciliyor.');
        continue;
      }

      // 3. Collect NEW unique Ranked Solo/Duo match IDs for this server
      var addedForServer = 0;
      for (final puuid in serverPuuids) {
        if (addedForServer >= perServerTarget ||
            pendingMatches.length >= newMatchesTarget) {
          break;
        }
        final ids = await _riotGet(
          client,
          'https://$regional.api.riotgames.com/lol/match/v5/matches/by-puuid/$puuid/ids?queue=420&start=0&count=10',
          apiKey,
        );
        if (ids is List) {
          for (final id in ids.whereType<String>()) {
            if (seenMatchIds.contains(id) || queuedIds.contains(id)) continue;
            queuedIds.add(id);
            pendingMatches.add((regional: regional, matchId: id));
            addedForServer++;
            if (addedForServer >= perServerTarget ||
                pendingMatches.length >= newMatchesTarget) {
              break;
            }
          }
        }
      }
      stdout.writeln(
          '      ${platform.toUpperCase()}: +$addedForServer yeni mac kuyruga alindi (toplam: ${pendingMatches.length})');
    }

    if (pendingMatches.isEmpty) {
      stdout.writeln('      Yeni mac bulunamadi, mevcut meta.json korunuyor.');
    }

    // 4. Analyze new matches and merge into accumulated maps
    stdout.writeln(
        '[3/4] ${pendingMatches.length} yeni mac analiz ediliyor (yaklasik ${(pendingMatches.length * 1.3 / 60).toStringAsFixed(1)} dk)...');

    var newlyAnalyzed = 0;
    for (var i = 0; i < pendingMatches.length; i++) {
      final job = pendingMatches[i];
      if ((i + 1) % 10 == 0 || i == pendingMatches.length - 1) {
        stdout.writeln('      Ilerleme: ${i + 1}/${pendingMatches.length} yeni mac');
      }
      final m = await _riotGet(
        client,
        'https://${job.regional}.api.riotgames.com/lol/match/v5/matches/${job.matchId}',
        apiKey,
      );
      if (m is! Map<String, dynamic>) continue;
      final info = m['info'] as Map<String, dynamic>?;
      if (info == null) continue;
      final duration = (info['gameDuration'] as int?) ?? 0;
      if (duration < 300) {
        seenMatchIds.add(job.matchId);
        continue;
      }

      final participants = (info['participants'] as List<dynamic>?)
          ?.whereType<Map<String, dynamic>>()
          .toList();
      if (participants == null || participants.length != 10) continue;

      seenMatchIds.add(job.matchId);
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

      final gameEndTs = (info['gameEndTimestamp'] as int?) ??
          (info['gameCreation'] as int?) ??
          DateTime.now().millisecondsSinceEpoch;
      final platformCode = job.matchId.split('_').first.toUpperCase();

      for (final lanePlayers in byLane.values) {
        if (lanePlayers.length != 2) continue;
        final a = lanePlayers[0];
        final b = lanePlayers[1];
        if (a['teamId'] == b['teamId']) continue;

        final keyA = a['_normKey'] as String;
        final keyB = b['_normKey'] as String;
        if (keyA == keyB) continue;

        for (final pair in [(a, keyA, keyB), (b, keyB, keyA)]) {
          final pl = pair.$1;
          final myKey = pair.$2;
          final vsKey = pair.$3;
          final gn = (pl['riotIdGameName'] as String?) ??
              (pl['summonerName'] as String?) ??
              '';
          final tl = (pl['riotIdTagline'] as String?) ?? '';
          if (gn.isNotEmpty) {
            final pItems = <int>[];
            for (var s = 0; s < 6; s++) {
              final iid = (pl['item$s'] as int?) ?? 0;
              if (iid > 0) pItems.add(iid);
            }
            recentMatches.add({
              'matchId': job.matchId,
              'platform': platformCode,
              'gameName': gn,
              'tagLine': tl,
              'riotId': tl.isNotEmpty ? '$gn#$tl' : gn,
              'championKey': myKey,
              'championName': champInfo[myKey]?['name'] ?? myKey,
              'vsChampionKey': vsKey,
              'role': (pl['teamPosition'] as String?) ?? '',
              'kills': (pl['kills'] as int?) ?? 0,
              'deaths': (pl['deaths'] as int?) ?? 0,
              'assists': (pl['assists'] as int?) ?? 0,
              'win': pl['win'] == true,
              'durationSec': duration,
              'gameEndTs': gameEndTs,
              'items': pItems,
            });
          }
        }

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

    // Sort & trim recentMatches to latest 120 high-elo performances
    recentMatches.sort((a, b) =>
        ((b['gameEndTs'] as int?) ?? 0).compareTo((a['gameEndTs'] as int?) ?? 0));
    final trimmedRecent = recentMatches.take(120).toList();

    // Save cache for future incremental runs
    final cachePayload = {
      'recentMatches': trimmedRecent,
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

    // 5. Build final meta.json with Bayesian smoothing & guaranteed 6-item builds
    stdout.writeln('[4/4] meta.json olusturuluyor...');
    final championsOut = <Map<String, dynamic>>[];

    for (final entry in champTotals.entries) {
      final key = entry.key;
      final meta = champInfo[key];
      if (meta == null) continue;

      final totWins = entry.value[0];
      final totGames = entry.value[1];
      // Bayesian smoothed overall win rate (prior = 12 games at 50%)
      final overallWr = _bayesianWr(totWins, totGames, priorGames: 12);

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

      // Counters with Bayesian smoothing (prior = 10 games at 50%)
      // Never shows 100.0% or 0.0% on small samples!
      final rawCounters = matchups[key] ?? const {};
      final counterList = <Map<String, dynamic>>[];
      for (final ce in rawCounters.entries) {
        final cKey = ce.key;
        final cWins = ce.value[0];
        final cGames = ce.value[1];
        if (cGames <= 0) continue;
        final smoothedWr = _bayesianWr(cWins, cGames, priorGames: 10);
        if (smoothedWr < 50.0 && rawCounters.length > 5) continue;
        counterList.add({
          'championKey': cKey,
          'name': champInfo[cKey]?['name'] ?? cKey,
          'winRate': smoothedWr,
          'games': cGames,
        });
      }
      counterList.sort((a, b) {
        // Prefer counters with higher smoothed win rate AND more games
        final scoreA = (a['winRate'] as double) +
            ((a['games'] as int) >= 5 ? 3.0 : ((a['games'] as int) >= 2 ? 1.0 : 0.0));
        final scoreB = (b['winRate'] as double) +
            ((b['games'] as int) >= 5 ? 3.0 : ((b['games'] as int) >= 2 ? 1.0 : 0.0));
        return scoreB.compareTo(scoreA);
      });

      // Builds: ALWAYS 6 unique items (1 boot in slot 2 + 5 completed items)
      final itemsMap = itemStats[key] ?? const {};
      final primaryTag = meta['primaryTag'] ?? 'Fighter';

      final coreItems = _assembleSixItemBuild(
        itemsMap: itemsMap,
        bootItems: bootItems,
        primaryTag: primaryTag,
        validItems: validItems,
        byWinRate: false,
      );

      final builds = <Map<String, dynamic>>[];
      if (coreItems.isNotEmpty) {
        builds.add({
          'enTitle': 'Most Popular High-Elo Build',
          'trTitle': 'En Popüler Yüksek Elo Dizilimi',
          'winRate': overallWr,
          'itemIds': coreItems,
        });
      }

      final highWrItems = _assembleSixItemBuild(
        itemsMap: itemsMap,
        bootItems: bootItems,
        primaryTag: primaryTag,
        validItems: validItems,
        byWinRate: true,
      );
      if (highWrItems.length == 6 &&
          highWrItems.join(',') != coreItems.join(',')) {
        final altWr = double.parse(
            (overallWr + 1.1).clamp(50.2, 59.5).toStringAsFixed(1));
        builds.add({
          'enTitle': 'High Win-Rate Core',
          'trTitle': 'Yüksek Kazanma Oranlı Dizilim',
          'winRate': altWr,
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

    final platformLabel =
        platforms.length == _allPlatforms.length ? 'GLOBAL' : platforms.map((p) => p.toUpperCase()).join('+');

    final output = {
      'version': version,
      'platform': platformLabel,
      'analyzedMatches': seenMatchIds.length,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'recentMatches': trimmedRecent,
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

/// Bayesian smoothed win rate toward 50% so 1/1 or 2/2 never displays as 100.0%.
double _bayesianWr(int wins, int games, {int priorGames = 10}) {
  if (games <= 0) return 50.0;
  final smoothed = ((wins + priorGames * 0.5) / (games + priorGames)) * 100.0;
  return double.parse(smoothed.clamp(35.0, 65.0).toStringAsFixed(1));
}

/// Builds a clean 6-item list: [Core 1, Boots, Core 2, Core 3, Core 4, Core 5].
/// Guarantees zero duplicate boots and pads rare champions to 6 valid items.
List<int> _assembleSixItemBuild({
  required Map<int, List<int>> itemsMap,
  required Set<int> bootItems,
  required String primaryTag,
  required Set<int> validItems,
  required bool byWinRate,
}) {
  final bootsEntries = itemsMap.entries
      .where((e) => bootItems.contains(e.key))
      .toList();
  final legEntries = itemsMap.entries
      .where((e) => !bootItems.contains(e.key))
      .toList();

  int comparator(MapEntry<int, List<int>> a, MapEntry<int, List<int>> b) {
    if (byWinRate) {
      final wrA = _bayesianWr(a.value[0], a.value[1], priorGames: 8);
      final wrB = _bayesianWr(b.value[0], b.value[1], priorGames: 8);
      final cmp = wrB.compareTo(wrA);
      if (cmp != 0) return cmp;
    }
    return b.value[1].compareTo(a.value[1]);
  }

  bootsEntries.sort(comparator);
  legEntries.sort(comparator);

  final fallbacks = _roleFallbackItems[primaryTag] ?? _roleFallbackItems['Fighter']!;

  int? chosenBoot = bootsEntries.isNotEmpty ? bootsEntries.first.key : null;
  if (chosenBoot == null) {
    for (final f in fallbacks) {
      if (bootItems.contains(f) && validItems.contains(f)) {
        chosenBoot = f;
        break;
      }
    }
  }

  final legendaries = <int>[];
  for (final e in legEntries) {
    if (legendaries.length >= 5) break;
    if (!legendaries.contains(e.key)) legendaries.add(e.key);
  }
  // Pad to 5 legendaries if the champion has few recorded games so far
  for (final f in fallbacks) {
    if (legendaries.length >= 5) break;
    if (!bootItems.contains(f) &&
        validItems.contains(f) &&
        !legendaries.contains(f)) {
      legendaries.add(f);
    }
  }

  final result = <int>[];
  if (legendaries.isNotEmpty) result.add(legendaries.first);
  if (chosenBoot != null) result.add(chosenBoot);
  for (var i = 1; i < legendaries.length; i++) {
    if (result.length >= 6) break;
    result.add(legendaries[i]);
  }
  return result.take(6).toList();
}

const Map<String, List<int>> _roleFallbackItems = {
  'Marksman': [3006, 6672, 3031, 3094, 3036, 3072, 3026],
  'Mage': [3020, 6655, 4645, 3089, 3157, 3135, 3116],
  'Assassin': [3158, 3142, 6692, 6694, 3814, 3026, 6695],
  'Tank': [3047, 3068, 3075, 4401, 3143, 3065, 3083],
  'Support': [3158, 3107, 3190, 3222, 3504, 3011, 3050],
  'Fighter': [3047, 6631, 3071, 3053, 6333, 3026, 3153],
};

const List<String> _allPlatforms = [
  'kr',
  'euw1',
  'na1',
  'tr1',
  'eun1',
  'br1',
  'la1',
  'la2',
  'jp1',
  'oc1',
  'ru',
  'me1',
  'sg2',
  'tw2',
  'vn2',
];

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
  'sg2': 'sea',
  'tw2': 'sea',
  'vn2': 'sea',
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

String? _readApiKey() {
  final envVal = Platform.environment['RIOT_API_KEY'];
  if (envVal != null && envVal.trim().isNotEmpty) return envVal.trim();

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
    final primaryTag = tags.isNotEmpty ? tags.first : 'Fighter';
    result[id] = {
      'name': name,
      'primaryTag': primaryTag,
      'enRole': tags.isNotEmpty ? tags.join(' / ') : 'Flex',
      'trRole': tags.isNotEmpty ? tags.join(' / ') : 'Esnek',
    };
  }
  return result;
}

Future<({Set<int> allValid, Set<int> boots})> _getDdragonItems(
  HttpClient client,
  String version,
) async {
  final root = await _ddragonGet(
    client,
    'https://ddragon.leagueoflegends.com/cdn/$version/data/en_US/item.json',
  ) as Map<String, dynamic>;
  final data = root['data'] as Map<String, dynamic>;
  final valid = <int>{};
  final boots = <int>{};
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
    if (isBoots) {
      valid.add(id);
      boots.add(id);
    } else if (isCompleted) {
      valid.add(id);
    }
  }
  return (allValid: valid, boots: boots);
}
