import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

const kRepo = 'bodriclab/poeme';

class UpdateInfo {
  final String version; // sans le « v »
  final String tag;
  final String apkUrl;
  final String notes;
  final int size;
  const UpdateInfo(this.version, this.tag, this.apkUrl, this.notes, this.size);
}

/// Compare deux versions « 1.2.3 » (le suffixe +build ou -rc est ignoré).
int compareVersions(String a, String b) {
  List<int> parse(String v) {
    final core = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split(RegExp(r'[+\-]')).first;
    final parts = core.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts;
  }

  final pa = parse(a), pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

/// Décode la réponse de `GET /repos/<repo>/releases/latest` ; null si pas d'APK.
UpdateInfo? parseRelease(Map<String, dynamic> j) {
  if (j['draft'] == true || j['prerelease'] == true) return null;
  final tag = (j['tag_name'] as String?) ?? '';
  final assets = ((j['assets'] as List?) ?? const []).cast<Map<String, dynamic>>();
  final apk = assets.where((a) => (a['name'] as String).toLowerCase().endsWith('.apk')).toList();
  if (tag.isEmpty || apk.isEmpty) return null;
  return UpdateInfo(tag.replaceFirst(RegExp(r'^[vV]'), ''), tag, apk.first['browser_download_url'] as String,
      (j['body'] as String?) ?? '', (apk.first['size'] as num?)?.toInt() ?? 0);
}

class Updater {
  static const _channel = MethodChannel('poeme/installer');
  final http.Client _http;
  Updater({http.Client? client}) : _http = client ?? http.Client();

  Future<String> currentVersion() async => (await PackageInfo.fromPlatform()).version;

  /// Renvoie la mise à jour disponible (plus récente que la version installée) ou null.
  Future<UpdateInfo?> check() async {
    final r = await _http
        .get(Uri.parse('https://api.github.com/repos/$kRepo/releases/latest'),
            headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Poeme-app'})
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 404) return null; // pas encore de release
    if (r.statusCode != 200) throw Exception('GitHub: HTTP ${r.statusCode}');
    final info = parseRelease(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
    if (info == null) return null;
    final cur = await currentVersion();
    return compareVersions(info.version, cur) > 0 ? info : null;
  }

  /// Télécharge l'APK (progression 0..1) et renvoie son chemin.
  Future<String> download(UpdateInfo info, void Function(double) onProgress) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/poeme-${info.version}.apk');
    final req = http.Request('GET', Uri.parse(info.apkUrl))..headers['User-Agent'] = 'Poeme-app';
    final resp = await _http.send(req).timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) throw Exception('Téléchargement impossible (HTTP ${resp.statusCode})');
    final total = resp.contentLength ?? info.size;
    var got = 0;
    final sink = file.openWrite();
    try {
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress((got / total).clamp(0, 1).toDouble());
      }
    } finally {
      await sink.close();
    }
    return file.path;
  }

  Future<bool> canInstall() async => (await _channel.invokeMethod<bool>('canInstall')) ?? false;
  Future<void> openInstallSettings() => _channel.invokeMethod('openInstallSettings');

  /// Lance l'installateur système. Renvoie 'started' ou 'permission' (autorisation « sources inconnues » à accorder).
  Future<String> install(String apkPath) async => (await _channel.invokeMethod<String>('install', {'path': apkPath})) ?? 'error';
}
