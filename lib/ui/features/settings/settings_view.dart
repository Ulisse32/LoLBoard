import 'dart:io';

import 'package:flutter/material.dart';

import '../../../data/services/env_config.dart';
import '../../../data/services/riot_api_service.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/build_info.dart';
import '../../core/i18n.dart';
import '../../core/legal_footer.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    final titleStyle = Theme.of(context).textTheme.titleMedium;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(t('Theme', 'Tema'), style: titleStyle),
        const SizedBox(height: 8),
        SegmentedButton<AppThemeChoice>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: AppThemeChoice.purple,
              label: Text(t('Purple', 'Mor-lacivert')),
            ),
            ButtonSegment(
              value: AppThemeChoice.dark,
              label: Text(t('Dark', 'Düz koyu')),
            ),
            ButtonSegment(
              value: AppThemeChoice.light,
              label: Text(t('Light', 'Açık')),
            ),
          ],
          selected: {settings.theme},
          onSelectionChanged: (s) => settings.setTheme(s.first),
        ),
        const SizedBox(height: 24),
        Text(t('Language', 'Dil'), style: titleStyle),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: 'system',
              label: Text(t('System', 'Sistem')),
            ),
            const ButtonSegment(value: 'en', label: Text('English')),
            const ButtonSegment(value: 'tr', label: Text('Türkçe')),
          ],
          selected: {settings.languageOverride ?? 'system'},
          onSelectionChanged: (s) =>
              settings.setLanguage(s.first == 'system' ? null : s.first),
        ),
        if (Platform.isWindows) ...[
          const SizedBox(height: 24),
          Text('Riot API', style: titleStyle),
          const SizedBox(height: 8),
          const _RiotKeySection(),
        ],
        const SizedBox(height: 32),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('LoLBoard'),
          subtitle: Text('${t('Version', 'Sürüm')} 0.1.0 ($kBuild)'),
        ),
        const LegalFooter(),
      ],
    );
  }
}

/// PC only: checks that the key in the `.env` file is found and valid.
/// The key itself is never shown.
class _RiotKeySection extends StatefulWidget {
  const _RiotKeySection();

  @override
  State<_RiotKeySection> createState() => _RiotKeySectionState();
}

class _RiotKeySectionState extends State<_RiotKeySection> {
  String? _status;
  bool _busy = false;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    String message;
    final key = await EnvConfig.riotApiKey();
    if (key == null) {
      message = t(
        'No key found. Create a .env file with a RIOT_API_KEY=... line.',
        'Anahtar bulunamadı. İçinde RIOT_API_KEY=... satırı olan bir .env dosyası oluştur.',
      );
    } else {
      try {
        final code = await RiotApiService.checkKey(key);
        if (code == 200) {
          message = t('Key found and working.', 'Anahtar bulundu ve çalışıyor.');
        } else if (code == 401 || code == 403) {
          message = t(
            'Key found but invalid or expired. Regenerate it on the Developer Portal.',
            'Anahtar bulundu ama geçersiz ya da süresi dolmuş. Developer Portal\'dan yenile.',
          );
        } else {
          message = '${t('Unexpected answer', 'Beklenmeyen cevap')}: $code';
        }
      } catch (_) {
        message = t('Could not reach the Riot API.', 'Riot API\'ye ulaşılamadı.');
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : _check,
          icon: const Icon(Icons.vpn_key_outlined),
          label: Text(t('Check API key', 'API anahtarını kontrol et')),
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_status!),
          ),
      ],
    );
  }
}
