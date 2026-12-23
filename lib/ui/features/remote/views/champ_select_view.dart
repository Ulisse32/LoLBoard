import 'package:flutter/material.dart';

import '../../../../data/services/ddragon_service.dart';
import '../../../../data/services/meta_service.dart';
import '../../../core/i18n.dart';
import '../view_models/remote_view_model.dart';

/// Champion select on the phone: teams, bans, optional compact counter strip,
/// full champion grid, search, hover and lock/ban.
/// Player names are intentionally never shown.
class ChampSelectView extends StatefulWidget {
  const ChampSelectView({super.key, required this.vm});

  final RemoteViewModel vm;

  @override
  State<ChampSelectView> createState() => _ChampSelectViewState();
}

class _ChampSelectViewState extends State<ChampSelectView> {
  final TextEditingController _search = TextEditingController();
  int? _picked;
  int? _lastActionId;
  int? _focusedEnemyChampId;
  bool _showCounters = true;
  Map<String, ChampionMeta> _metaByKey = const {};

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    try {
      final list = await MetaService.loadMeta();
      if (!mounted) return;
      setState(() {
        _metaByKey = {
          for (final c in list) c.championKey.toLowerCase(): c,
        };
      });
    } catch (_) {
      // Meta is optional; champ select works without it.
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _icon(int id, {double size = 34, bool highlight = false}) {
    final catalog = widget.vm.catalog;
    Widget child;
    if (id <= 0) {
      child = Container(
        width: size,
        height: size,
        color: Colors.white12,
        alignment: Alignment.center,
        child: const Text('?', style: TextStyle(fontSize: 12)),
      );
    } else {
      final champ = catalog?.byKey[id];
      if (champ != null && catalog != null) {
        child = Image.network(
          catalog.iconUrl(champ),
          width: size,
          height: size,
          cacheWidth: (size * 2).round(),
          errorBuilder: (_, __, ___) => SizedBox(
            width: size,
            height: size,
            child: Center(
              child: Text(
                champ.name,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 9),
              ),
            ),
          ),
        );
      } else {
        child = SizedBox(
          width: size,
          height: size,
          child: Center(child: Text('$id', style: const TextStyle(fontSize: 10))),
        );
      }
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(
          color: highlight ? Colors.amber : Colors.transparent,
          width: 2,
        ),
      ),
      child: child,
    );
  }

  String _timerPhase(String? p) {
    switch (p) {
      case 'PLANNING':
        return t('Planning', 'Planlama');
      case 'BAN_PICK':
        return t('Ban / Pick', 'Ban / Seçim');
      case 'FINALIZATION':
        return t('Finalizing', 'Son hazırlık');
      case 'GAME_STARTING':
        return t('Game starting', 'Oyun başlıyor');
      default:
        return p ?? '';
    }
  }

  Widget _teamRow(
    List team,
    int localCell, {
    required bool mine,
    int? activeEnemyChampId,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final p in team)
          Builder(
            builder: (context) {
              final champId = (((p['champ'] as int?) ?? 0) > 0
                      ? p['champ'] as int?
                      : p['intent'] as int?) ??
                  0;
              final isHighlighted = mine
                  ? p['cell'] == localCell
                  : (champId > 0 && champId == activeEnemyChampId);
              final iconWidget =
                  _icon(champId, size: 32, highlight: isHighlighted);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                child: (!mine && champId > 0)
                    ? GestureDetector(
                        onTap: () => setState(() {
                          _focusedEnemyChampId = champId;
                          _showCounters = true;
                        }),
                        child: iconWidget,
                      )
                    : iconWidget,
              );
            },
          ),
      ],
    );
  }

  Widget _bansCompact(List myBans, List theirBans) {
    final myIds = myBans.whereType<int>().where((b) => b > 0).toList();
    final theirIds = theirBans.whereType<int>().where((b) => b > 0).toList();
    if (myIds.isEmpty && theirIds.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (myIds.isNotEmpty) ...[
              Text('${t('Bans', 'Ban')}: ',
                  style: Theme.of(context).textTheme.labelSmall),
              for (final b in myIds)
                Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: Opacity(opacity: 0.6, child: _icon(b, size: 22)),
                ),
            ],
            if (myIds.isNotEmpty && theirIds.isNotEmpty)
              const SizedBox(width: 10),
            if (theirIds.isNotEmpty) ...[
              Text('${t('Enemy', 'Rakip')}: ',
                  style: Theme.of(context).textTheme.labelSmall),
              for (final b in theirIds)
                Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: Opacity(opacity: 0.6, child: _icon(b, size: 22)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  int? _resolveTargetEnemy(List myTeam, List theirTeam, int localCell) {
    final catalog = widget.vm.catalog;
    if (catalog == null || _metaByKey.isEmpty) return null;

    final enemyPicks = <Map<String, dynamic>>[];
    for (final p in theirTeam.whereType<Map>()) {
      final cid = (p['champ'] as int?) ?? 0;
      if (cid > 0) {
        enemyPicks.add({
          'champ': cid,
          'pos': (p['pos'] as String?) ?? '',
        });
      }
    }
    if (enemyPicks.isEmpty) return null;

    if (_focusedEnemyChampId != null &&
        enemyPicks.any((e) => e['champ'] == _focusedEnemyChampId)) {
      return _focusedEnemyChampId;
    }

    String myPos = '';
    for (final p in myTeam.whereType<Map>()) {
      if (p['cell'] == localCell) {
        myPos = (p['pos'] as String?) ?? '';
        break;
      }
    }

    if (myPos.isNotEmpty) {
      for (final e in enemyPicks) {
        if (e['pos'] == myPos) return e['champ'] as int;
      }
    }

    for (final e in enemyPicks) {
      final cid = e['champ'] as int;
      final champ = catalog.byKey[cid];
      if (champ != null) {
        final meta = _metaByKey[champ.id.toLowerCase()];
        if (meta != null && meta.counters.isNotEmpty) return cid;
      }
    }

    return enemyPicks.first['champ'] as int;
  }

  Champion? _findCatalogChampByKey(String key) {
    final catalog = widget.vm.catalog;
    if (catalog == null) return null;
    final low = key.toLowerCase();
    for (final c in catalog.champions) {
      if (c.id.toLowerCase() == low) return c;
    }
    return null;
  }

  /// Compact, optional, collapsible 1-row suggestion strip.
  /// Never hides or restricts the full champion list below.
  Widget _counterStrip({
    required int? enemyChampId,
    required bool canHoverPick,
    required bool showAll,
    required Set<int> selectable,
  }) {
    if (enemyChampId == null) return const SizedBox.shrink();
    final catalog = widget.vm.catalog;
    if (catalog == null) return const SizedBox.shrink();
    final enemyChamp = catalog.byKey[enemyChampId];
    if (enemyChamp == null) return const SizedBox.shrink();
    final meta = _metaByKey[enemyChamp.id.toLowerCase()];
    if (meta == null || meta.counters.isEmpty) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;

    if (!_showCounters) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
            ),
            onPressed: () => setState(() => _showCounters = true),
            icon: const Icon(Icons.lightbulb_outline, size: 16),
            label: Text(
              t('Show counters vs ${enemyChamp.name}',
                  '${enemyChamp.name} counter önerilerini göster'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      color: cs.surfaceContainerHighest.withOpacity(0.4),
      child: Row(
        children: [
          Text(
            'vs ${enemyChamp.name}:',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: cs.primary,
                ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: meta.counters.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final ctr = meta.counters[index];
                  final catalogChamp = _findCatalogChampByKey(ctr.championKey);
                  final champKey = catalogChamp?.key ?? 0;
                  final isPickable =
                      champKey > 0 && (showAll || selectable.contains(champKey));
                  final wrColor =
                      ctr.winRate >= 53.0 ? Colors.greenAccent : cs.primary;

                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    avatar: champKey > 0
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: _icon(champKey, size: 20),
                          )
                        : null,
                    label: Text(
                      '${catalogChamp?.name ?? ctr.name} %${ctr.winRate.toStringAsFixed(1)}',
                      style: TextStyle(fontSize: 11, color: wrColor),
                    ),
                    onPressed: (canHoverPick && isPickable)
                        ? () {
                            setState(() => _picked = champKey);
                            widget.vm.hover(champKey);
                          }
                        : null,
                  );
                },
              ),
            ),
          ),
          IconButton(
            tooltip: t('Hide', 'Gizle'),
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => setState(() => _showCounters = false),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final cs = vm.state['champSelect'] as Map<String, dynamic>?;
    if (cs == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final mine = cs['myAction'] as Map<String, dynamic>?;
    final actionId = mine?['id'] as int?;
    if (actionId != _lastActionId) {
      _lastActionId = actionId;
      _picked = null;
    }
    final isBan = mine?['type'] == 'ban';
    final selectable =
        ((cs['selectable'] as List?) ?? const []).whereType<int>().toSet();
    final anyChampion = cs['anyChampion'] == true;
    final timer = cs['timer'] as Map<String, dynamic>?;
    final msLeft = (timer?['msLeft'] as num?) ?? 0;
    final secs = (msLeft / 1000).ceil();
    final localCell = (cs['localCell'] as int?) ?? -1;
    final selected = _picked ?? ((mine?['championId'] as int?) ?? 0);

    final myTeam = (cs['myTeam'] as List?) ?? const [];
    final theirTeam = (cs['theirTeam'] as List?) ?? const [];
    final targetEnemyChampId = _resolveTargetEnemy(myTeam, theirTeam, localCell);

    final catalog = vm.catalog;
    // Always show all selectable champions (never filtered by counters).
    final showAll = anyChampion || isBan || selectable.length < 20;
    final query = _search.text.trim().toLowerCase();
    final champs = (catalog?.champions ?? const <Champion>[])
        .where((c) => showAll || selectable.contains(c.key))
        .where((c) => query.isEmpty || c.name.toLowerCase().contains(query))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_timerPhase(timer?['phase'] as String?),
                  style: Theme.of(context).textTheme.titleSmall),
              Text(
                mine == null
                    ? t('Waiting for your turn', 'Sıranı bekle')
                    : (isBan
                        ? t('Your turn: BAN', 'Sıra sende: BAN')
                        : t('Your turn: PICK', 'Sıra sende: SEÇİM')),
                style: TextStyle(
                  color: mine == null ? null : Colors.amber,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (timer?['infinite'] != true)
                Text('${secs}s', style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
        _teamRow(myTeam, localCell, mine: true),
        _teamRow(
          theirTeam,
          localCell,
          mine: false,
          activeEnemyChampId: targetEnemyChampId,
        ),
        _bansCompact(
          (cs['myBans'] as List?) ?? const [],
          (cs['theirBans'] as List?) ?? const [],
        ),
        if (!isBan)
          _counterStrip(
            enemyChampId: targetEnemyChampId,
            canHoverPick: mine != null && !isBan,
            showAll: showAll,
            selectable: selectable,
          ),
        const Divider(height: 1),
        Expanded(child: _pickerArea(mine, champs, selected, isBan)),
      ],
    );
  }

  Widget _pickerArea(
    Map<String, dynamic>? mine,
    List<Champion> champs,
    int selected,
    bool isBan,
  ) {
    final vm = widget.vm;
    if (mine == null) {
      return Center(
        child: Text(
          t('You can pick or ban when it is your turn.',
              'Sıra sende olunca seçim veya ban yapabilirsin.'),
          textAlign: TextAlign.center,
        ),
      );
    }
    if (vm.catalog == null) {
      return Center(
        child: vm.catalogFailed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t('Could not load champion list.',
                      'Şampiyon listesi yüklenemedi.')),
                  TextButton(
                    onPressed: vm.loadCatalog,
                    child: Text(t('Retry', 'Tekrar dene')),
                  ),
                ],
              )
            : const CircularProgressIndicator(),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _search.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                      },
                    )
                  : null,
              hintText: t('Search champion', 'Şampiyon ara'),
              border: const OutlineInputBorder(),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 72,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 0.8,
            ),
            itemCount: champs.length,
            itemBuilder: (context, i) {
              final c = champs[i];
              return GestureDetector(
                onTap: () {
                  setState(() => _picked = c.key);
                  vm.hover(c.key);
                },
                child: Column(
                  children: [
                    _icon(c.key, size: 52, highlight: selected == c.key),
                    Text(
                      c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (vm.commandError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              vm.commandError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isBan ? Colors.redAccent : Colors.green,
              ),
              onPressed: selected > 0 ? () => vm.lock(selected) : null,
              child: Text(
                isBan ? t('BAN', 'YASAKLA') : t('LOCK IN', 'KİLİTLE'),
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
