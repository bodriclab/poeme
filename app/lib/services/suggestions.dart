import 'dart:math';

import '../models/catalog.dart';
import 'poem_parser.dart';
import 'wikisource.dart';

/// Propose 3 poèmes à apprendre : grands classiques d'abord, époques variées,
/// jamais un poème déjà dans la liste ou déjà proposé et écarté.
class SuggestionPicker {
  final Catalog catalog;
  final Random rng;
  SuggestionPicker(this.catalog, {Random? rng}) : rng = rng ?? Random();

  /// Choisit [count] candidats (pages) parmi le catalogue, sans fetch réseau.
  List<CatalogPoem> pick({required Set<String> excluded, int count = 3, Set<String> preferred = const {}}) {
    final pool = catalog.allPopular.where((p) => !excluded.contains(p.page)).toList();
    final chosen = <CatalogPoem>[];
    while (chosen.length < count && pool.isNotEmpty) {
      CatalogPoem? best;
      var bestScore = -1e9;
      for (final c in pool) {
        var s = catalog.isTop(c.poet) ? 30.0 : 8.0;
        // variété : époque et poète différents de ceux déjà choisis
        if (chosen.any((x) => x.poet.century == c.poet.century)) s -= 12;
        if (chosen.any((x) => x.poet == c.poet)) s -= 25;
        s += rng.nextDouble() * 10;
        // poèmes qu'un ami apprend ou a appris : privilégiés, sans supprimer le choix parmi 3
        if (preferred.contains(c.page)) s += 22;
        if (s > bestScore) {
          bestScore = s;
          best = c;
        }
      }
      chosen.add(best!);
      pool.remove(best);
    }
    return chosen;
  }

  /// Trois suggestions complètes (titre, poète, recueil, nombre de vers), vérifiées sur Wikisource.
  /// Les pages inutilisables sont remplacées par d'autres candidats.
  Future<List<ParsedPoem>> pick3(WikisourceClient wiki, {required Set<String> excluded, int count = 3, Set<String> preferred = const {}}) async {
    final result = <ParsedPoem>[];
    final skip = {...excluded};
    for (var round = 0; round < 4 && result.length < count; round++) {
      final cands = pick(excluded: skip, count: count - result.length, preferred: preferred);
      if (cands.isEmpty) break;
      final fetched = await Future.wait(cands.map((c) async {
        skip.add(c.page);
        try {
          return await wiki.fetchPoem(c.page);
        } on WikisourceException catch (e) {
          if (e.offline) rethrow;
          return null;
        }
      }));
      result.addAll(fetched.whereType<ParsedPoem>());
    }
    return result;
  }
}
