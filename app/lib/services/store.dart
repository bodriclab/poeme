import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Persistance JSON atomique dans le dossier de l'appli (tout fonctionne hors ligne).
class Store {
  final File file;
  Store(this.file);

  static Future<Store> open() async {
    final dir = await getApplicationDocumentsDirectory();
    return Store(File('${dir.path}/poeme_data.json'));
  }

  Future<Map<String, dynamic>> read() async {
    try {
      if (await file.exists()) {
        return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      }
      final bak = File('${file.path}.bak');
      if (await bak.exists()) return jsonDecode(await bak.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      final bak = File('${file.path}.bak');
      try {
        if (await bak.exists()) return jsonDecode(await bak.readAsString()) as Map<String, dynamic>;
      } catch (_) {}
    }
    return {};
  }

  Future<void> write(Map<String, dynamic> data) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    if (await file.exists()) {
      try {
        await file.copy('${file.path}.bak');
      } catch (_) {}
    }
    await tmp.rename(file.path);
  }
}
