import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/i18n.dart';
import '../../../core/legal_footer.dart';
import '../view_models/host_view_model.dart';

class HostView extends StatelessWidget {
  const HostView({super.key, required this.vm});

  final HostViewModel vm;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: vm,
        builder: (context, _) => Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _card(
                    icon: vm.lcuConnected ? Icons.check_circle : Icons.search,
                    color: vm.lcuConnected ? Colors.green : Colors.orange,
                    title: vm.lcuConnected
                        ? t('Connected to League Client', 'League istemcisine bağlı')
                        : t('Waiting for League Client...',
                            'League istemcisi bekleniyor...'),
                    subtitle: vm.lcuConnected
                        ? '${t('Status', 'Durum')}: ${phaseLabel(vm.phase)}'
                        : t('Open the League of Legends client.',
                            'League of Legends istemcisini aç.'),
                  ),
                  _card(
                    icon: Icons.phone_android,
                    color: vm.phoneCount > 0 ? Colors.green : Colors.grey,
                    title: t('Phones connected: ', 'Bağlı telefon: ') +
                        vm.phoneCount.toString(),
                    subtitle: t(
                      'On your phone open LoLBoard and scan the QR code (or enter the address and code).',
                      'Telefonda LoLBoard\'u aç ve QR kodu tara (ya da adresi ve kodu gir).',
                    ),
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (vm.pairingUri.isNotEmpty)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: QrImageView(
                                  data: vm.pairingUri,
                                  size: 180,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            ),
                          Text(t('Pairing code', 'Eşleşme kodu'),
                              style: Theme.of(context).textTheme.labelLarge),
                          SelectableText(
                            vm.pairingCode,
                            style: Theme.of(context)
                                .textTheme
                                .displaySmall
                                ?.copyWith(letterSpacing: 6),
                          ),
                          TextButton(
                            onPressed: vm.regenerateCode,
                            child: Text(t('New code', 'Yeni kod')),
                          ),
                          const SizedBox(height: 12),
                          Text(t('PC address (same Wi-Fi)',
                              'PC adresi (aynı Wi-Fi)'),
                              style: Theme.of(context).textTheme.labelLarge),
                          if (vm.addresses.isEmpty)
                            Text(t('No network found.', 'Ağ bulunamadı.'))
                          else
                            for (final a in vm.addresses)
                              SelectableText('$a  (${t('port', 'port')} ${HostViewModel.port})'),
                          if (vm.serverError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              '${t('Server error', 'Sunucu hatası')}: ${vm.serverError}',
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Card(
                    child: ExpansionTile(
                      title: const Text('Log'),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            vm.logLines.isEmpty
                                ? '-'
                                : vm.logLines.join('\n'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const LegalFooter(),
          ],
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
