import 'package:flutter/material.dart';

import '../../../core/i18n.dart';
import '../../../core/legal_footer.dart';
import '../view_models/remote_view_model.dart';
import 'champ_select_view.dart';
import 'qr_scan_view.dart';

class RemoteView extends StatefulWidget {
  const RemoteView({super.key, required this.vm});

  final RemoteViewModel vm;

  @override
  State<RemoteView> createState() => _RemoteViewState();
}

class _RemoteViewState extends State<RemoteView> {
  final TextEditingController _host = TextEditingController();
  final TextEditingController _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.vm.loadSaved().then((saved) {
      if (saved == null || !mounted) return;
      _host.text = saved.host;
      _code.text = saved.code;
      widget.vm.connect(saved.host, saved.code);
    });
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScanView()),
    );
    if (raw == null || !mounted) return;
    final uri = Uri.tryParse(raw);
    final host = uri?.queryParameters['h'];
    final code = uri?.queryParameters['c'];
    if (host == null || code == null) return;
    _host.text = host;
    _code.text = code;
    widget.vm.connect(host, code);
  }

  @override
  void dispose() {
    _host.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
          listenable: widget.vm,
          builder: (context, _) => Column(
            children: [
              Expanded(
                child: widget.vm.status == RemoteStatus.connected
                    ? _connectedBody()
                    : _connectBody(),
              ),
              const LegalFooter(),
            ],
          ),
        );
  }

  String? _errorText() {
    switch (widget.vm.error) {
      case 'unreachable':
        return t('Could not reach the PC. Same Wi-Fi? Is the PC app open? '
            'Allow it in Windows Firewall (private network).',
            'PC\'ye ulaşılamadı. Aynı Wi-Fi\'da mısınız? PC uygulaması açık mı? '
            'Windows Güvenlik Duvarı\'nda (özel ağ) izin verin.');
      case 'wrong_code':
        return t('Wrong code.', 'Kod yanlış.');
      case 'lost':
        return t('Connection lost.', 'Bağlantı koptu.');
      default:
        return null;
    }
  }

  Widget _connectBody() {
    final busy = widget.vm.status == RemoteStatus.connecting;
    final error = _errorText();
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          t('Connect to your PC', 'PC\'ne bağlan'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(t('Open LoLBoard on your PC and enter the address and code shown there.',
            'PC\'de LoLBoard\'u aç ve orada yazan adresi ve kodu gir.')),
        const SizedBox(height: 24),
        TextField(
          controller: _host,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: t('PC address (e.g. 192.168.1.20)', 'PC adresi (örn. 192.168.1.20)'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          maxLength: 8,
          decoration: InputDecoration(
            labelText: t('Pairing code', 'Eşleşme kodu'),
            border: const OutlineInputBorder(),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(error, style: const TextStyle(color: Colors.redAccent)),
          ),
        OutlinedButton.icon(
          onPressed: busy ? null : _scan,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(t('Scan QR from PC', 'PC\'deki QR\'ı tara')),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: busy ? null : () => widget.vm.connect(_host.text, _code.text),
          child: Text(busy ? t('Connecting...', 'Bağlanıyor...') : t('Connect', 'Bağlan')),
        ),
      ],
    );
  }

  Widget _connectedBody() {
    final st = widget.vm.state;
    final lcu = st['lcu'] == true;
    final phase = (st['phase'] as String?) ?? 'None';
    final rc = st['readyCheck'] as Map<String, dynamic>?;

    if (lcu && phase == 'ChampSelect') {
      return Column(
        children: [
          ListTile(
            dense: true,
            leading: const Icon(Icons.link, color: Colors.green),
            title: Text(t('Connected to PC', 'PC\'ye bağlı')),
            trailing: TextButton(
              onPressed: widget.vm.disconnect,
              child: Text(t('Disconnect', 'Ayrıl')),
            ),
          ),
          Expanded(child: ChampSelectView(vm: widget.vm)),
        ],
      );
    }

    Widget center;
    if (!lcu) {
      center = _info(Icons.computer,
          t('League Client not found on the PC.', 'PC\'de League istemcisi bulunamadı.'));
    } else if (phase == 'ReadyCheck' && rc != null) {
      final response = rc['playerResponse'];
      if (response == 'Accepted') {
        center = _info(Icons.check_circle,
            t('Accepted. Waiting for others...', 'Kabul ettin. Diğerleri bekleniyor...'));
      } else if (response == 'Declined') {
        center = _info(Icons.cancel, t('Declined.', 'Reddettin.'));
      } else {
        center = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(phaseLabel(phase),
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 32),
            SizedBox(
              width: 260,
              height: 72,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.green),
                onPressed: widget.vm.accept,
                child: Text(t('ACCEPT', 'KABUL ET'),
                    style: const TextStyle(fontSize: 24)),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: widget.vm.decline,
              child: Text(t('Decline', 'Reddet')),
            ),
          ],
        );
      }
    } else {
      center = _info(Icons.sports_esports, phaseLabel(phase));
    }

    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.link, color: Colors.green),
          title: Text(t('Connected to PC', 'PC\'ye bağlı')),
          trailing: TextButton(
            onPressed: widget.vm.disconnect,
            child: Text(t('Disconnect', 'Ayrıl')),
          ),
        ),
        Expanded(child: Center(child: center)),
      ],
    );
  }

  Widget _info(IconData icon, String text) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 64),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge),
        ),
      ],
    );
  }
}
