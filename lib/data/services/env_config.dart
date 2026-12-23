import 'dart:io';

/// Reads the private `.env` file (never uploaded to GitHub, never bundled
/// into the app). Example line:  RIOT_API_KEY=RGAPI-xxxxxxxx
class EnvConfig {
  static Future<String?> riotApiKey() async {
    for (final file in _candidateFiles()) {
      try {
        if (!await file.exists()) continue;
        final value = _parse(await file.readAsString())['RIOT_API_KEY'];
        if (value != null && value.isNotEmpty) return value;
      } catch (_) {
        // try the next location
      }
    }
    return null;
  }

  /// Looks in the working folder, the folder of the app and their parents,
  /// so it works from `flutter run` (project folder) and next to the .exe.
  static List<File> _candidateFiles() {
    final starts = <Directory>{
      Directory.current,
      File(Platform.resolvedExecutable).parent,
    };
    final files = <File>[];
    for (final start in starts) {
      var dir = start;
      for (var i = 0; i < 8; i++) {
        files.add(File('${dir.path}${Platform.pathSeparator}.env'));
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    return files;
  }

  static Map<String, String> _parse(String text) {
    final result = <String, String>{};
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      var value = line.substring(eq + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1);
      }
      result[line.substring(0, eq).trim()] = value;
    }
    return result;
  }
}
