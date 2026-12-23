import 'package:flutter/material.dart';

import '../../../core/i18n.dart';
import '../../host/view_models/host_view_model.dart';
import '../../remote/view_models/remote_view_model.dart';

/// Profile screen for both PC and phone.
/// Defaults to the logged-in League Client account and includes a search bar
/// to look up any player by Riot ID (Name#Tag) and server.
class ProfileView extends StatefulWidget {
  const ProfileView({super.key, this.host, this.remote});

  final HostViewModel? host;
  final RemoteViewModel? remote;

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  static const List<String> _platforms = ['TR1', 'EUW1', 'EUN1', 'NA1', 'KR'];

  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedPlatform = 'TR1';
  bool _initialLoaded = false;

  Listenable get _listenable => (widget.host ?? widget.remote)!;

  Map<String, dynamic>? get _data =>
      widget.host != null ? widget.host!.profileData : widget.remote!.profileData;

  bool get _loading => widget.host != null
      ? widget.host!.profileLoading
      : widget.remote!.profileLoading;

  String? get _error => widget.host != null
      ? widget.host!.profileError
      : widget.remote!.profileError;

  bool get _hasClientAccount {
    if (widget.host != null) {
      return widget.host!.myGameName != null && widget.host!.myTagLine != null;
    }
    final st = widget.remote!.state;
    return st['myGameName'] != null && st['myTagLine'] != null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryAutoLoad());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _tryAutoLoad() {
    if (_initialLoaded || _data != null || _loading) return;
    if (_hasClientAccount) {
      _initialLoaded = true;
      _loadMine(forceRefresh: false);
    }
  }

  void _loadMine({bool forceRefresh = false}) {
    _searchCtrl.clear();
    if (widget.host != null) {
      widget.host!.loadProfile(forceRefresh: forceRefresh);
    } else {
      widget.remote!.requestProfile(forceRefresh: forceRefresh);
    }
  }

  void _searchPlayer({bool forceRefresh = false}) {
    final raw = _searchCtrl.text.trim();
    if (raw.isEmpty) {
      _loadMine(forceRefresh: forceRefresh);
      return;
    }
    final parts = raw.split('#');
    if (parts.length != 2 || parts[0].trim().isEmpty || parts[1].trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t(
            'Enter Riot ID as Name#Tag (e.g. Faker#KR1)',
            'Riot ID\'yi Ad#Etiket olarak yaz (örn. Oyuncu#TR1)',
          )),
        ),
      );
      return;
    }
    final name = parts[0].trim();
    final tag = parts[1].trim();
    final plat = _selectedPlatform.toLowerCase();
    if (widget.host != null) {
      widget.host!.loadProfile(
        gameName: name,
        tagLine: tag,
        platform: plat,
        forceRefresh: forceRefresh,
      );
    } else {
      widget.remote!.requestProfile(
        gameName: name,
        tagLine: tag,
        platform: plat,
        forceRefresh: forceRefresh,
      );
    }
  }

  String _queueName(int queueId) {
    switch (queueId) {
      case 420:
        return t('Ranked Solo', 'Tek/Çift');
      case 440:
        return t('Ranked Flex', 'Esnek');
      case 450:
        return 'ARAM';
      case 400:
        return t('Normal Draft', 'Normal Sıralı');
      case 490:
        return t('Quickplay', 'Hızlı Oyun');
      case 1700:
        return 'Arena';
      default:
        return t('Match', 'Maç');
    }
  }

  String _formatDuration(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '${m}m ${s.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        if (!_initialLoaded && _hasClientAccount && _data == null && !_loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _tryAutoLoad());
        }

        final data = _data;
        final cs = Theme.of(context).colorScheme;

        return RefreshIndicator(
          onRefresh: () async => _searchPlayer(forceRefresh: true),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Search bar + Server picker + My Profile button
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _searchPlayer(),
                              decoration: InputDecoration(
                                hintText: t('Search Name#Tag...', 'Ad#Etiket ara...'),
                                prefixIcon: const Icon(Icons.search),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          DropdownButton<String>(
                            value: _selectedPlatform,
                            items: _platforms
                                .map((p) => DropdownMenuItem(
                                      value: p,
                                      child: Text(p),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedPlatform = v);
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: _loading ? null : () => _searchPlayer(),
                            icon: const Icon(Icons.search, size: 18),
                            label: Text(t('Search', 'Ara')),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _loading
                                ? null
                                : () => _loadMine(forceRefresh: true),
                            icon: const Icon(Icons.person, size: 18),
                            label: Text(t('My Profile', 'Benim Profilim')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Card(
                  color: cs.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _error!,
                      style: TextStyle(color: cs.onErrorContainer),
                    ),
                  ),
                )
              else if (data == null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(Icons.person_search, size: 48, color: cs.primary),
                        const SizedBox(height: 12),
                        Text(
                          t(
                            'Open League Client to auto-load your profile, or search any player above.',
                            'Kendi profilinin otomatik açılması için League istemcisini aç ya da yukarıdan oyuncu ara.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                _buildHeader(context, data),
                const SizedBox(height: 12),
                _buildRanks(context, data),
                const SizedBox(height: 16),
                _buildChampStats(context, data),
                const SizedBox(height: 16),
                _buildMatchHistory(context, data),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, Map<String, dynamic> data) {
    final ver = (data['ddragonVersion'] as String?) ?? '15.1.1';
    final iconId = (data['profileIconId'] as int?) ?? 29;
    final name = (data['gameName'] as String?) ?? '';
    final tag = (data['tagLine'] as String?) ?? '';
    final level = (data['summonerLevel'] as int?) ?? 1;
    final platform = (data['platform'] as String?) ?? 'TR1';
    final iconUrl =
        'https://ddragon.leagueoflegends.com/cdn/$ver/img/profileicon/$iconId.png';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                iconUrl,
                width: 64,
                height: 64,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.person, size: 64),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$name #$tag',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      Chip(
                        label: Text('Lv. $level'),
                        visualDensity: VisualDensity.compact,
                      ),
                      Chip(
                        label: Text(platform),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRanks(BuildContext context, Map<String, dynamic> data) {
    final solo = data['soloRank'] as Map<String, dynamic>?;
    final flex = data['flexRank'] as Map<String, dynamic>?;
    return Row(
      children: [
        Expanded(
          child: _rankCard(context, t('Ranked Solo/Duo', 'Tek/Çift'), solo),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _rankCard(context, t('Ranked Flex', 'Esnek'), flex),
        ),
      ],
    );
  }

  Widget _rankCard(
    BuildContext context,
    String title,
    Map<String, dynamic>? rank,
  ) {
    final cs = Theme.of(context).colorScheme;
    if (rank == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Text(
                t('Unranked', 'Derecesiz'),
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    final tier = (rank['tier'] as String?) ?? 'UNRANKED';
    final div = (rank['rank'] as String?) ?? '';
    final lp = (rank['lp'] as int?) ?? 0;
    final wins = (rank['wins'] as int?) ?? 0;
    final losses = (rank['losses'] as int?) ?? 0;
    final total = wins + losses;
    final wr = total > 0 ? ((wins / total) * 100).round() : 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Text(
              '$tier $div',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold, color: cs.primary),
            ),
            const SizedBox(height: 2),
            Text('$lp LP  •  $wr% WR'),
            Text(
              '${wins}W / ${losses}L',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChampStats(BuildContext context, Map<String, dynamic> data) {
    final ver = (data['ddragonVersion'] as String?) ?? '15.1.1';
    final stats = (data['championStats'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        [];
    if (stats.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t('Recent Champion Stats', 'Son Maç Şampiyon İstatistikleri'),
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final c in stats)
                ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      'https://ddragon.leagueoflegends.com/cdn/$ver/img/champion/${c['championName']}.png',
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.shield, size: 40),
                    ),
                  ),
                  title: Text((c['championName'] as String?) ?? ''),
                  subtitle: Text(
                    '${c['games']} ${t('games', 'maç')}  •  '
                    '${((c['wins'] as int) * 100 / (c['games'] as int)).round()}% WR',
                  ),
                  trailing: Text(
                    '${((c['kills'] as int) / (c['games'] as int)).toStringAsFixed(1)} / '
                    '${((c['deaths'] as int) / (c['games'] as int)).toStringAsFixed(1)} / '
                    '${((c['assists'] as int) / (c['games'] as int)).toStringAsFixed(1)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMatchHistory(BuildContext context, Map<String, dynamic> data) {
    final ver = (data['ddragonVersion'] as String?) ?? '15.1.1';
    final matches = (data['matches'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        [];
    if (matches.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t('Match History (Last 10)', 'Maç Geçmişi (Son 10)'),
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final m in matches) _matchTile(context, ver, m),
      ],
    );
  }

  Widget _matchTile(
    BuildContext context,
    String ver,
    Map<String, dynamic> m,
  ) {
    final win = m['win'] == true;
    final champ = (m['championName'] as String?) ?? '';
    final k = (m['kills'] as int?) ?? 0;
    final d = (m['deaths'] as int?) ?? 0;
    final a = (m['assists'] as int?) ?? 0;
    final cs = (m['cs'] as int?) ?? 0;
    final dur = (m['durationSec'] as int?) ?? 0;
    final q = _queueName((m['queueId'] as int?) ?? 0);
    final accent = win ? Colors.green : Colors.redAccent;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accent, width: 5)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              'https://ddragon.leagueoflegends.com/cdn/$ver/img/champion/$champ.png',
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(Icons.shield, size: 44),
            ),
          ),
          title: Row(
            children: [
              Text(
                champ,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 8),
              Text(
                win ? t('Victory', 'Zafer') : t('Defeat', 'Bozgun'),
                style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          subtitle: Text('$q  •  ${_formatDuration(dur)}  •  $cs CS'),
          trailing: Text(
            '$k / $d / $a',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
      ),
    );
  }
}
