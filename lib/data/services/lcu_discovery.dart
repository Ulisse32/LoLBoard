import 'dart:io';

/// Port and password of the local League Client API (LCU).
class LcuCredentials {
  const LcuCredentials(this.port, this.password);
  final int port;
  final String password;
}

/// Finds the running League Client on this PC (Windows).
/// 1) Reads the `lockfile` in common install folders.
/// 2) Falls back to the command line of the LeagueClientUx.exe process.
/// Returns null when the client is not running.
Future<LcuCredentials?> findLcuCredentials() async {
  const lockfiles = [
    r'C:\Riot Games\League of Legends\lockfile',
    r'D:\Riot Games\League of Legends\lockfile',
    r'E:\Riot Games\League of Legends\lockfile',
  ];
  for (final path in lockfiles) {
    try {
      final file = File(path);
      if (await file.exists()) {
        // Format: name:pid:port:password:protocol
        final parts = (await file.readAsString()).trim().split(':');
        if (parts.length >= 4) {
          return LcuCredentials(int.parse(parts[2]), parts[3]);
        }
      }
    } catch (_) {
      // try the next option
    }
  }

  try {
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "Get-CimInstance Win32_Process -Filter \"name='LeagueClientUx.exe'\" "
          '| Select-Object -ExpandProperty CommandLine',
    ]);
    final out = result.stdout.toString();
    final port = RegExp(r'--app-port=(\d+)').firstMatch(out)?.group(1);
    final token =
        RegExp(r'--remoting-auth-token=([\w-]+)').firstMatch(out)?.group(1);
    if (port != null && token != null) {
      return LcuCredentials(int.parse(port), token);
    }
  } catch (_) {
    // client not found
  }
  return null;
}
