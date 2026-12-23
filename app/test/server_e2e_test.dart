// Test de bout en bout contre un VRAI serveur local :
//   POEME_E2E_URL=http://127.0.0.1:8765 POEME_E2E_CODE=123 flutter test test/server_e2e_test.dart
// (ignoré si POEME_E2E_URL n'est pas défini).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/models/catalog.dart';
import 'package:poeme/services/social.dart';
import 'package:poeme/state/app_state.dart';

void main() {
  final url = Platform.environment['POEME_E2E_URL'];
  final code = Platform.environment['POEME_E2E_CODE'] ?? '123';
  final skip = url == null ? 'POEME_E2E_URL non défini' : false;
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());

  test('test de connexion, rejoindre, pseudo déjà pris, mauvais code', () async {
    final h = await SocialClient(baseUrl: url!).health();
    expect(h['ok'], true);

    final suffix = DateTime.now().millisecondsSinceEpoch % 100000;
    final a = AppState(catalog: catalog);
    await a.connect(url, 'Test$suffix', code);
    expect(a.social, isNotNull);
    expect(a.settings.pseudo, 'Test$suffix');
    expect(a.settings.serverUrl, normalizeServerUrl(url));

    final b = AppState(catalog: catalog);
    await expectLater(
        b.connect(url, 'Test$suffix', code), throwsA(isA<SocialException>().having((e) => e.message, 'message', contains('déjà pris'))));
    await expectLater(b.connect(url, 'Autre$suffix', 'mauvais'), throwsA(isA<SocialException>().having((e) => e.message, 'message', contains('incorrect'))));
    await expectLater(b.connect('http://127.0.0.1:1', 'Z$suffix', code), throwsA(isA<SocialException>()));
    a.dispose();
    b.dispose();
  }, skip: skip);
}
