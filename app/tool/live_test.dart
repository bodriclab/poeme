// Test « réel » de l'intégration Wikisource (réseau requis) :
//   dart run tool/live_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/wikisource.dart';

Future<void> main() async {
  final wiki = WikisourceClient();
  var failures = 0;
  void check(bool ok, String what) {
    stdout.writeln('${ok ? 'OK  ' : 'FAIL'} $what');
    if (!ok) failures++;
  }

  // 1. recherche
  final s = await wiki.searchPoems("Demain dès l'aube Hugo");
  check(s.any((p) => p.poet.contains('Hugo') && p.verses >= 10), "recherche « Demain dès l'aube Hugo » → ${s.take(3).map((p) => '${p.title} (${p.poet})').toList()}");
  final s2 = await wiki.searchPoems('Baudelaire albatros');
  check(s2.any((p) => p.title.toLowerCase().contains('albatros')), 'recherche « Baudelaire albatros » → ${s2.take(3).map((p) => p.title).toList()}');
  final s3 = await wiki.searchPoems('Fleurs du mal');
  check(s3.isNotEmpty, 'recherche par recueil « Fleurs du mal » → ${s3.length} poèmes');

  // 2. recueils
  for (final prefix in ['Alcools/', 'Les Contemplations/', 'Les Fleurs du mal (1868)/']) {
    final items = await wiki.listCollection(prefix);
    check(items.length > 30, 'recueil $prefix → ${items.length} pages (ex. ${items.take(3).map((e) => e.label).toList()})');
  }

  // 3. tout le catalogue de poèmes célèbres : chaque page doit donner un poème exploitable
  final cat = jsonDecode(File('assets/catalog.json').readAsStringSync()) as Map<String, dynamic>;
  final pages = <(String, String)>[];
  for (final p in cat['poets'] as List) {
    for (final x in p['popular'] as List) {
      pages.add((p['name'] as String, x['page'] as String));
    }
  }
  var next = 0, ok = 0;
  final bad = <String>[];
  final noPoet = <String>[];
  var totalVerses = 0;
  Future<void> worker() async {
    while (true) {
      final i = next++;
      if (i >= pages.length) return;
      final (poet, page) = pages[i];
      try {
        final p = await wiki.fetchPoem(page);
        if (p.verses < 4) {
          bad.add('$page (${p.verses} vers)');
        } else {
          ok++;
          totalVerses += p.verses;
          if (p.poet.isEmpty) noPoet.add(page);
          if (p.lines.any((l) => l.contains('<') || l.contains('&nbsp;'))) bad.add('$page (balises résiduelles)');
        }
      } on WikisourceException catch (e) {
        bad.add('$page : ${e.message}');
      }
    }
  }

  await Future.wait(List.generate(4, (_) => worker()));
  check(bad.isEmpty, 'catalogue : $ok/${pages.length} poèmes exploitables ($totalVerses vers au total)');
  for (final b in bad) {
    stdout.writeln('   ✗ $b');
  }
  stdout.writeln('   (sans poète dans l\'en-tête : ${noPoet.length})');
  wiki.dispose();
  exit(failures == 0 ? 0 : 1);
}
