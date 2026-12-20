import 'package:flutter/material.dart';

import '../../../core/i18n.dart';
import '../../../core/legal_footer.dart';
import '../view_models/host_view_model.dart';

class HostView extends StatefulWidget {
  const HostView({super.key});

  @override
  State<HostView> createState() => _HostViewState();
}

class _HostViewState extends State<HostView> {
  final HostViewModel _vm = HostViewModel();

  @override
  void initState() {
    super.initState();
    _vm.start();
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('LoLBoard - PC')),
      body: ListenableBuilder(
        listenable: _vm,
        builder: (context, _) => Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _card(
                    icon: _vm.lcuConnected ? Icons.check_circle : Icons.search,
                    color: _vm.lcuConnected ? Colors.green : Colors.orange,
                    title: _vm.lcuConnected
                        ? t('Connected to League Client', 'League istemcisine bağlı')
                        : t('Waiting for League Client...',
                            'League istemcisi bekleniyor...'),
                    subtitle: _vm.lcuConnected
                        ? '${t('Status', 'Durum')}: ${phaseLabel(_vm.phase)}'
                        : t('Open the League of Legends client.',
                            'League of Legends istemcisini aç.'),
                  ),
                  _card(
                    icon: Icons.phone_android,
                    color: _vm.phoneCount > 0 ? Colors.green : Colors.grey,
                    title: t('Phones connected: ', 'Bağlı telefon: ') +
                        _vm.phoneCount.toString(),
                    subtitle: t(
                      'On your phone open LoLBoard, enter the address and code below.',
                      'Telefonda LoLBoard\'u aç, aşağıdaki adresi ve kodu gir.',
                    ),
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t('Pairing code', 'Eşleşme kodu'),
                              style: Theme.of(context).textTheme.labelLarge),
                          SelectableText(
                            _vm.pairingCode,
                            style: Theme.of(context)
                                .textTheme
                                .displayMedium
                                ?.copyWith(letterSpacing: 6),
                          ),
                          const SizedBox(height: 12),
                          Text(t('PC address (same Wi-Fi)',
                              'PC adresi (aynı Wi-Fi)'),
                              style: Theme.of(context).textTheme.labelLarge),
                          if (_vm.addresses.isEmpty)
                            Text(t('No network found.', 'Ağ bulunamadı.'))
                          else
                            for (final a in _vm.addresses)
                              SelectableText('$a  (${t('port', 'port')} ${HostViewModel.port})'),
                          if (_vm.serverError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              '${t('Server error', 'Sunucu hatası')}: ${_vm.serverError}',
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const LegalFooter(),
          ],
        ),
      ),
    );
  }

  Widget _card({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: color, size: 32),
        title: Text(title),
        subtitle: Text(subtitle),
      ),
    );
  }
}
