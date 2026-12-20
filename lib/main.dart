import 'dart:io';

import 'package:flutter/material.dart';

import 'ui/features/host/views/host_view.dart';
import 'ui/features/remote/views/remote_view.dart';

void main() {
  runApp(const LoLBoardApp());
}

class LoLBoardApp extends StatelessWidget {
  const LoLBoardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LoLBoard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFFC89B3C),
      ),
      // PC runs the bridge to the League Client; the phone is the remote.
      home: Platform.isWindows ? const HostView() : const RemoteView(),
    );
  }
}
