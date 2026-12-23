import 'package:flutter/material.dart';

import 'ui/core/app_settings.dart';
import 'ui/core/app_theme.dart';
import 'ui/shell/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load();
  runApp(const LoLBoardApp());
}

class LoLBoardApp extends StatelessWidget {
  const LoLBoardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) => MaterialApp(
        title: 'LoLBoard',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.of(AppSettings.instance.theme),
        home: const AppShell(),
      ),
    );
  }
}
