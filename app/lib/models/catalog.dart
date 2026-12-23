import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

import '../services/wikisource.dart' show foldKey;

class CatalogPoem {
  final String title;
  final String page;
  final CatalogPoet poet;
  const CatalogPoem(this.title, this.page, this.poet);
}

class CatalogCollection {
  final String title;
  final String prefix; // finit par '/'
  final CatalogPoet poet;
  const CatalogCollection(this.title, this.prefix, this.poet);
}

class CatalogPoet {
  final String name;
  final String dates;
  final List<CatalogCollection> collections = [];
  final List<CatalogPoem> popular = [];
  CatalogPoet(this.name, this.dates);

  int? get birthYear => int.tryParse(RegExp(r'\d{4}').firstMatch(dates)?.group(0) ?? '');
  /// Siècle d'activité (≈ naissance + 30 ans), ex. 19 pour le XIXe.
  int get century => (((birthYear ?? 1800) + 30) ~/ 100) + 1;
}

/// Poètes les plus classiques : proposés en premier.
const topPoetNames = [
  'Victor Hugo', 'Charles Baudelaire', 'Paul Verlaine', 'Arthur Rimbaud', 'Guillaume Apollinaire', 'Pierre de Ronsard',
  'Joachim du Bellay', 'Alphonse de Lamartine', 'Alfred de Musset', 'Jean de La Fontaine',
];

class Catalog {
  final List<CatalogPoet> poets;
  Catalog(this.poets);

  static Future<Catalog> load() async => Catalog.parse(await rootBundle.loadString('assets/catalog.json'));

  factory Catalog.parse(String jsonText) {
    final j = jsonDecode(jsonText) as Map<String, dynamic>;
    final poets = <CatalogPoet>[];
    for (final p in (j['poets'] as List)) {
      final poet = CatalogPoet(p['name'] as String, p['dates'] as String? ?? '');
      for (final c in (p['collections'] as List)) {
        poet.collections.add(CatalogCollection(c['title'] as String, c['prefix'] as String, poet));
      }
      final seen = <String>{};
      for (final x in (p['popular'] as List)) {
        if (seen.add(foldKey(x['title'] as String))) {
          poet.popular.add(CatalogPoem(x['title'] as String, x['page'] as String, poet));
        }
      }
      poets.add(poet);
    }
    return Catalog(poets);
  }

  Iterable<CatalogPoem> get allPopular => poets.expand((p) => p.popular);

  bool isTop(CatalogPoet p) => topPoetNames.contains(p.name);

  /// Recherche locale instantanée (poètes, recueils, poèmes populaires).
  ({List<CatalogPoet> poets, List<CatalogCollection> collections, List<CatalogPoem> poems}) search(String query) {
    final tokens = foldKey(query).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return (poets: [], collections: [], poems: []);
    bool all(String hay) {
      final h = foldKey(hay);
      return tokens.every(h.contains);
    }

    return (
      poets: poets.where((p) => all('${p.name} ${p.collections.map((c) => c.title).join(' ')}')).toList(),
      collections: [for (final p in poets) for (final c in p.collections) if (all('${c.title} ${p.name}')) c],
      poems: [for (final p in poets) for (final x in p.popular) if (all('${x.title} ${p.name}')) x],
    );
  }
}
