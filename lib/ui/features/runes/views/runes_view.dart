import 'package:flutter/material.dart';

import '../../../../data/services/rune_presets.dart';
import '../../../core/i18n.dart';
import '../../host/view_models/host_view_model.dart';
import '../../remote/view_models/remote_view_model.dart';

/// Runes screen for both PC and phone.
/// Lists existing League Client rune pages (tap to activate) and offers
/// one-tap quick rune templates written directly to an editable page.
class RunesView extends StatefulWidget {
  const RunesView({super.key, this.host, this.remote});

  final HostViewModel? host;
  final RemoteViewModel? remote;

  @override
  State<RunesView> createState() => _RunesViewState();
}

class _RunesViewState extends State<RunesView> {
  bool _initialLoaded = false;

  Listenable get _listenable => (widget.host ?? widget.remote)!;

  List<Map<String, dynamic>> get _pages =>
      widget.host != null ? widget.host!.runePages : widget.remote!.runePages;

  int? get _currentId => widget.host != null
      ? widget.host!.currentRunePageId
      : widget.remote!.currentRunePageId;

  bool get _loading => widget.host != null
      ? widget.host!.runesLoading
      : widget.remote!.runesLoading;

  String? get _error => widget.host != null
      ? widget.host!.runesError
      : widget.remote!.runesError;

  bool get _lcuReady {
    if (widget.host != null) return widget.host!.lcuConnected;
    return widget.remote!.status == RemoteStatus.connected &&
        widget.remote!.state['lcu'] == true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryAutoLoad());
  }

  void _tryAutoLoad() {
    if (_initialLoaded || _loading) return;
    if (_lcuReady) {
      _initialLoaded = true;
      _refresh();
    }
  }

  void _refresh() {
    if (widget.host != null) {
      widget.host!.loadRunePages();
    } else {
      widget.remote!.requestRunePages();
    }
  }

  Future<void> _selectPage(int id, String name) async {
    try {
      if (widget.host != null) {
        await widget.host!.selectRunePage(id);
      } else {
        widget.remote!.selectRunePage(id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t('Active rune page: $name', 'Aktif rün sayfası: $name')),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      // error shown in _error card
    }
  }

  Future<void> _applyPreset(RunePreset preset) async {
    try {
      if (widget.host != null) {
        await widget.host!.applyRunePreset(preset);
      } else {
        widget.remote!.applyRunePreset(preset.id);
      }
      if (!mounted) return;
      final label = isTurkish ? preset.trName : preset.enName;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t(
            'Applied rune template: $label',
            'Rün şablonu uygulandı: $label',
          )),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      // error shown in _error card
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        if (!_initialLoaded && _lcuReady && _pages.isEmpty && !_loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _tryAutoLoad());
        }

        final cs = Theme.of(context).colorScheme;
        final pages = _pages;

        return RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Header + Refresh
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('Your Rune Pages', 'Mevcut Rün Sayfaların'),
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _loading ? null : _refresh,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(t('Refresh', 'Yenile')),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                ),

              if (_error != null) ...[
                Card(
                  color: cs.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      _error!,
                      style: TextStyle(color: cs.onErrorContainer),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (!_lcuReady)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      t(
                        'Open the League Client to view and switch your rune pages.',
                        'Rün sayfalarını görmek ve değiştirmek için League istemcisini aç.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else if (pages.isEmpty && !_loading)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      t(
                        'No rune pages loaded yet. Tap Refresh.',
                        'Henüz rün sayfası yüklenmedi. Yenile\'ye bas.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else
                Card(
                  child: Column(
                    children: [
                      for (final p in pages) _pageTile(context, p),
                    ],
                  ),
                ),

              const SizedBox(height: 20),

              // Quick templates section
              Text(
                t('Quick Rune Templates', 'Hızlı Rün Şablonları'),
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                t(
                  'One-tap applies the template to an editable page in your client and activates it.',
                  'Tek dokunuşla istemcindeki düzenlenebilir bir sayfaya yazar ve aktif eder.',
                ),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),

              for (final preset in kRunePresets) _presetCard(context, preset),
            ],
          ),
        );
      },
    );
  }

  Widget _pageTile(BuildContext context, Map<String, dynamic> p) {
    final cs = Theme.of(context).colorScheme;
    final id = p['id'] as int;
    final name = (p['name'] as String?) ?? 'Rune Page';
    final primary = (p['primaryStyleId'] as int?) ?? 0;
    final sub = (p['subStyleId'] as int?) ?? 0;
    final editable = p['isEditable'] == true;
    final active = (id == _currentId) || (p['isActive'] == true);

    final treeText =
        '${runeStyleName(primary, turkish: isTurkish)} / ${runeStyleName(sub, turkish: isTurkish)}';

    return ListTile(
      leading: Icon(
        active ? Icons.check_circle : Icons.auto_awesome_outlined,
        color: active ? cs.primary : cs.onSurfaceVariant,
      ),
      title: Text(
        name,
        style: TextStyle(
          fontWeight: active ? FontWeight.bold : FontWeight.normal,
          color: active ? cs.primary : null,
        ),
      ),
      subtitle: Text(
        editable
            ? '$treeText  •  ${t('Custom', 'Özel')}'
            : '$treeText  •  ${t('Preset', 'Hazır')}',
      ),
      trailing: active
          ? Chip(
              label: Text(t('Active', 'Aktif')),
              visualDensity: VisualDensity.compact,
            )
          : OutlinedButton(
              onPressed: _loading ? null : () => _selectPage(id, name),
              child: Text(t('Select', 'Seç')),
            ),
      onTap: (_loading || active) ? null : () => _selectPage(id, name),
    );
  }

  Widget _presetCard(BuildContext context, RunePreset preset) {
    final title = isTurkish ? preset.trName : preset.enName;
    final role = isTurkish ? preset.trRole : preset.enRole;
    final trees =
        '${runeStyleName(preset.primaryStyleId, turkish: isTurkish)} + ${runeStyleName(preset.subStyleId, turkish: isTurkish)}';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.bolt),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('$role  •  $trees'),
        trailing: FilledButton(
          onPressed: (!_lcuReady || _loading)
              ? null
              : () => _applyPreset(preset),
          child: Text(t('Apply', 'Uygula')),
        ),
      ),
    );
  }
}
