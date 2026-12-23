import 'dart:convert';
import 'dart:io';

class Champion {
  const Champion(this.key, this.id, this.name);

  /// Numeric id used by the League Client (championId).
  final int key;

  /// Image/file id used by Data Dragon (e.g. "MonkeyKing").
  final String id;
  final String name;
}

class ChampionCatalog {
  ChampionCatalog(this.version, this.champions)
      : byKey = {for (final c in champions) c.key: c};

  final String version;
  final List<Champion> champions;
  final Map<int, Champion> byKey;

  String iconUrl(Champion c) =>
      'https://ddragon.leagueoflegends.com/cdn/$version/img/champion/${c.id}.png';
}

/// Loads static champion data from Riot's Data Dragon.
class DdragonService {
  static Future<ChampionCatalog> load(String locale) async {
    final versions = await _getJson(
        'https://ddragon.leagueoflegends.com/api/versions.json') as List;
    final version = versions.first as String;
    final root = await _getJson(
            'https://ddragon.leagueoflegends.com/cdn/$version/data/$locale/champion.json')
        as Map<String, dynamic>;
    final data = root['data'] as Map<String, dynamic>;
    final champs = data.values.map((v) {
      final m = v as Map<String, dynamic>;
      return Champion(
        int.parse(m['key'] as String),
        m['id'] as String,
        m['name'] as String,
      );
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return ChampionCatalog(version, champs);
  }

  static Future<dynamic> _getJson(String url) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(const Duration(seconds: 15));
      final text = await utf8.decodeStream(response);
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      }
      return jsonDecode(text);
    } finally {
      client.close();
    }
  }
}
