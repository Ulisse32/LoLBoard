import 'package:flutter/material.dart';

import '../../../../data/services/ddragon_service.dart';
import '../../../core/i18n.dart';
import '../view_models/remote_view_model.dart';

/// Champion select on the phone: teams, bans, search, hover and lock/ban.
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _icon(int id, {double size = 40, bool highlight = false}) {
    final catalog = widget.vm.catalog;
    Widget child;
    if (id <= 0) {
      child = Container(
        width: size,
        height: size,
        color: Colors.white12,
        alignment: Alignment.center,
        child: const Text('?'),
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
            child: Center(child: Text(champ.name, textAlign: TextAlign.center)),
          ),
        );
      } else {
        child = SizedBox(
          width: size,
          height: size,
          child: Center(child: Text('$id')),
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

  Widget _teamRow(List team, int localCell, {required bool mine}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final p in team)
          Padding(
            padding: const EdgeInsets.all(2),
            child: _icon(
              (((p['champ'] as int?) ?? 0) > 0
                      ? p['champ'] as int?
                      : p['intent'] as int?) ??
                  0,
              highlight: mine && p['cell'] == localCell,
            ),
          ),
      ],
    );
  }

  Widget _banRow(String label, List bans) {
    final ids = bans.whereType<int>().where((b) => b > 0).toList();
    return Row(
      children: [
        Text('$label: ', style: Theme.of(context).textTheme.labelMedium),
        for (final b in ids)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Opacity(opacity: 0.6, child: _icon(b, size: 28)),
          ),
      ],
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

    final catalog = vm.catalog;
    // The client's ban list is unreliable (can be tiny), so bans show everyone.
    final showAll = anyChampion || isBan || selectable.length < 20;
    final query = _search.text.trim().toLowerCase();
    final champs = (catalog?.champions ?? const <Champion>[])
        .where((c) => showAll || selectable.contains(c.key))
        .where((c) => query.isEmpty || c.name.toLowerCase().contains(query))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_timerPhase(timer?['phase'] as String?),
                  style: Theme.of(context).textTheme.titleMedium),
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
                Text('${secs}s', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
        _teamRow((cs['myTeam'] as List?) ?? const [], localCell, mine: true),
        const SizedBox(height: 4),
        _teamRow((cs['theirTeam'] as List?) ?? const [], localCell, mine: false),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _banRow(t('Your bans', 'Banların'), (cs['myBans'] as List?) ?? const []),
              const SizedBox(height: 4),
              _banRow(t('Enemy bans', 'Rakip banları'), (cs['theirBans'] as List?) ?? const []),
            ],
          ),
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
                  Text(t('Could not load champion list.', 'Şampiyon listesi yüklenemedi.')),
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
          padding: const EdgeInsets.all(8),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: t('Search champion', 'Şampiyon ara'),
              border: const OutlineInputBorder(),
              isDense: true,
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
                    _icon(c.key, size: 56, highlight: selected == c.key),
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
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isBan ? Colors.redAccent : Colors.green,
              ),
              onPressed: selected > 0 ? () => vm.lock(selected) : null,
              child: Text(
                isBan ? t('BAN', 'YASAKLA') : t('LOCK IN', 'KİLİTLE'),
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
