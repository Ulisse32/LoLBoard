import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/i18n.dart';
import '../features/coming_soon_view.dart';
import '../features/host/view_models/host_view_model.dart';
import '../features/host/views/host_view.dart';
import '../features/profile/views/profile_view.dart';
import '../features/remote/view_models/remote_view_model.dart';
import '../features/remote/views/remote_view.dart';
import '../features/runes/views/runes_view.dart';
import '../features/settings/settings_view.dart';

class _Destination {
  const _Destination(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Navigation frame: bottom bar on phones, side rail on wide (PC) windows.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final bool _isHost = Platform.isWindows;
  HostViewModel? _host;
  RemoteViewModel? _remote;
  int _index = 0;
  String _lastPhase = 'None';

  @override
  void initState() {
    super.initState();
    if (_isHost) {
      _host = HostViewModel()..start();
    } else {
      _remote = RemoteViewModel()..addListener(_onRemoteChanged);
    }
    AppSettings.instance.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    AppSettings.instance.removeListener(_onSettingsChanged);
    _host?.dispose();
    _remote?.removeListener(_onRemoteChanged);
    _remote?.dispose();
    super.dispose();
  }

  void _onSettingsChanged() {
    if (_remote?.catalog != null) _remote!.loadCatalog();
  }

  void _onRemoteChanged() {
    final phase = (_remote!.state['phase'] as String?) ?? 'None';
    if (phase == _lastPhase) return;
    _lastPhase = phase;
    if ((phase == 'ReadyCheck' || phase == 'ChampSelect') &&
        _index != 0 &&
        mounted) {
      setState(() => _index = 0);
    }
  }

  List<_Destination> get _destinations => [
        _Destination(Icons.home_outlined, Icons.home, t('Home', 'Ana ekran')),
        _Destination(Icons.person_outline, Icons.person, t('Profile', 'Profil')),
        _Destination(Icons.auto_awesome_outlined, Icons.auto_awesome,
            t('Runes', 'Rünler')),
        _Destination(
            Icons.construction_outlined, Icons.construction, t('Builds', 'Build')),
        _Destination(
            Icons.settings_outlined, Icons.settings, t('Settings', 'Ayarlar')),
      ];

  Widget _page(int i) {
    switch (i) {
      case 0:
        return _isHost ? HostView(vm: _host!) : RemoteView(vm: _remote!);
      case 1:
        return ProfileView(host: _host, remote: _remote);
      case 2:
        return RunesView(host: _host, remote: _remote);
      case 3:
        return ComingSoonView(
          icon: Icons.construction,
          title: t('Builds & counters', 'Build ve counter'),
          description: t(
            'Suggested builds and champion counters will appear here.',
            'Önerilen build\'ler ve şampiyon counter\'ları burada görünecek.',
          ),
        );
      default:
        return const SettingsView();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        final destinations = _destinations;
        final body = IndexedStack(
          index: _index,
          children: [for (var i = 0; i < destinations.length; i++) _page(i)],
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 720;
            return Scaffold(
              appBar: AppBar(title: Text('LoLBoard - ${destinations[_index].label}')),
              body: SafeArea(
                child: wide
                    ? Row(
                        children: [
                          NavigationRail(
                            selectedIndex: _index,
                            labelType: NavigationRailLabelType.all,
                            onDestinationSelected: (i) =>
                                setState(() => _index = i),
                            destinations: [
                              for (final d in destinations)
                                NavigationRailDestination(
                                  icon: Icon(d.icon),
                                  selectedIcon: Icon(d.selectedIcon),
                                  label: Text(d.label),
                                ),
                            ],
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(child: body),
                        ],
                      )
                    : body,
              ),
              bottomNavigationBar: wide
                  ? null
                  : NavigationBar(
                      selectedIndex: _index,
                      onDestinationSelected: (i) => setState(() => _index = i),
                      destinations: [
                        for (final d in destinations)
                          NavigationDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selectedIcon),
                            label: d.label,
                          ),
                      ],
                    ),
            );
          },
        );
      },
    );
  }
}
