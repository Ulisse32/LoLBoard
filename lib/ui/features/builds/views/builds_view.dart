import 'package:flutter/material.dart';

import '../../../../data/services/meta_service.dart';
import '../../../core/i18n.dart';

/// Builds & Counters screen for both PC and phone.
/// Searches across ALL League champions via Data Dragon and displays
/// counter win rates from local/remote meta.json.
class BuildsView extends StatefulWidget {
  const BuildsView({super.key});

  @override
  State<BuildsView> createState() => _BuildsViewState();
}

class _BuildsViewState extends State<BuildsView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _ddragonVersion = '15.1.1';
  List<ChampionMeta> _all = const [];
  ChampionMeta? _selected;
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() => _loading = true);
    final results = await Future.wait([
      MetaService.getDdragonVersion(),
      MetaService.loadMeta(forceRefresh: forceRefresh),
    ]);
    if (!mounted) return;
    final ver = results[0] as String;
    final list = results[1] as List<ChampionMeta>;
    ChampionMeta? nextSelected;
    if (_selected != null) {
      for (final c in list) {
        if (c.championKey == _selected!.championKey) {
          nextSelected = c;
          break;
        }
      }
    }
    setState(() {
      _ddragonVersion = ver;
      _all = list;
      _selected = nextSelected ?? (list.isNotEmpty ? list.first : null);
      _loading = false;
    });
  }

  List<ChampionMeta> get _filtered {
    if (_query.isEmpty) return _all;
    final q = _query.toLowerCase();
    return _all
        .where((c) =>
            c.name.toLowerCase().contains(q) ||
            c.championKey.toLowerCase().contains(q) ||
            c.trRole.toLowerCase().contains(q) ||
            c.enRole.toLowerCase().contains(q))
        .toList();
  }

  void _selectByKey(String key) {
    for (final c in _all) {
      if (c.championKey.toLowerCase() == key.toLowerCase()) {
        setState(() => _selected = c);
        return;
      }
    }
  }

  String _champIcon(String key) =>
      'https://ddragon.leagueoflegends.com/cdn/$_ddragonVersion/img/champion/$key.png';

  String _itemIcon(int itemId) =>
      'https://ddragon.leagueoflegends.com/cdn/$_ddragonVersion/img/item/$itemId.png';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final filtered = _filtered;
    final selected = _selected;
    final sourceLabel =
        isTurkish ? MetaService.sourceLabelTr : MetaService.sourceLabelEn;

    return RefreshIndicator(
      onRefresh: () => _load(forceRefresh: true),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Search bar + Data source badge + Refresh
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: t('Search any champion (e.g. Varus, Yasuo)...',
                        'Tüm şampiyonlarda ara (örn. Varus, Yasuo)...'),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: t('Reload meta.json', 'meta.json yenile'),
                onPressed: () => _load(forceRefresh: true),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${t('Data source', 'Veri kaynağı')}: $sourceLabel',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 10),

          // Quick champion selector chips
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                t('No champion found matching "$_query".',
                    '"$_query" ile eşleşen şampiyon bulunamadı.'),
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            )
          else
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final c = filtered[index];
                  final isSel = selected?.championKey == c.championKey;
                  return ChoiceChip(
                    selected: isSel,
                    avatar: CircleAvatar(
                      backgroundImage: NetworkImage(_champIcon(c.championKey)),
                    ),
                    label: Text(c.name),
                    onSelected: (_) => setState(() => _selected = c),
                  );
                },
              ),
            ),
          const SizedBox(height: 16),

          if (selected == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  t('Select a champion above.', 'Yukarıdan bir şampiyon seç.'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else ...[
            // Selected champion header
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        _champIcon(selected.championKey),
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.shield, size: 56),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${isTurkish ? selected.trRole : selected.enRole}  •  Patch $_ddragonVersion',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Counter picks section
            Text(
              t('Strong Counters vs ${selected.name}',
                  '${selected.name} Karşısında Güçlü Counter\'lar'),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            if (selected.counters.isEmpty)
              Card(
                margin: const EdgeInsets.only(top: 6),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    t(
                      'No matchup data for ${selected.name} yet. Run "dart run tool/generate_meta.dart" on PC to collect more matches.',
                      '${selected.name} için henüz eşleşme verisi yok. PC\'de "dart run tool/generate_meta.dart" çalıştırarak daha fazla maç çekebilirsin.',
                    ),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else ...[
              Text(
                t(
                  'Win rate of each counter against ${selected.name} (tap to inspect).',
                  'Her counter şampiyonun ${selected.name} karşısındaki kazanma oranı.',
                ),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 138,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: selected.counters.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final ctr = selected.counters[index];
                    return _counterCard(context, ctr);
                  },
                ),
              ),
            ],
            const SizedBox(height: 20),

            // Recommended builds section
            Text(
              t('Suggested Item Builds', 'Önerilen Eşya Dizilimleri'),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            for (final b in selected.builds) _buildCard(context, b),
          ],
        ],
      ),
    );
  }

  Widget _counterCard(BuildContext context, CounterEntry ctr) {
    final cs = Theme.of(context).colorScheme;
    final wrText = '%${ctr.winRate.toStringAsFixed(1)}';
    final wrColor = ctr.winRate >= 53.0 ? Colors.greenAccent : cs.primary;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _selectByKey(ctr.championKey),
      child: Card(
        margin: EdgeInsets.zero,
        child: SizedBox(
          width: 108,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    _champIcon(ctr.championKey),
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.shield, size: 48),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  ctr.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  wrText,
                  style: TextStyle(
                    color: wrColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                Text(
                  '${ctr.games} ${t('games', 'maç')}',
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, BuildOption b) {
    final cs = Theme.of(context).colorScheme;
    final title = isTurkish ? b.trTitle : b.enTitle;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                Chip(
                  label: Text('%${b.winRate.toStringAsFixed(1)} WR'),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final itemId in b.itemIds)
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Image.network(
                        _itemIcon(itemId),
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: Text(
                              '$itemId',
                              style: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
