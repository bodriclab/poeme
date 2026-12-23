import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/core/grades.dart';
import 'package:poeme/models/catalog.dart';
import 'package:poeme/services/poem_parser.dart';
import 'package:poeme/services/social.dart';
import 'package:poeme/state/app_state.dart';

ParsedPoem fake(String id, int verses) =>
    ParsedPoem(page: id, title: id, poet: 'Victor Hugo', collection: 'R', lines: [for (var i = 0; i < verses; i++) 'Vers numéro "+D+"i de "+D+"id']);

void main() {
  final catalog = Catalog.parse(File('assets/catalog.json').readAsStringSync());

  test('10 grades, seuils croissants, premier grade immédiat', () {
    expect(kGrades.length, 10);
    expect(kGrades.first.minGems, 0);
    for (var i = 1; i < kGrades.length; i++) {
      expect(kGrades[i].minGems, greaterThan(kGrades[i - 1].minGems));
      expect(kGrades[i].index, i);
    }
    expect(kGrades.map((g) => g.name), ['Apprenti', 'Récitant', 'Lettré', 'Rhapsode', 'Aède', 'Maître', 'Grand Maître', 'Poète', 'Immortel', 'Légende']);
  });

  test('gradeProgress : grade, suivant, fraction, gemmes restantes', () {
    var p = gradeProgress(0);
    expect(p.grade.name, 'Apprenti');
    expect(p.next!.name, 'Récitant');
    expect(p.toNext, 10);
    expect(p.fraction, 0);
    p = gradeProgress(25);
    expect(p.grade.name, 'Récitant');
    expect(p.toNext, 15);
    expect(p.fraction, closeTo(0.5, 1e-9));
    expect(gradeProgress(10).grade.name, 'Récitant');
    expect(gradeProgress(9).grade.name, 'Apprenti');
    p = gradeProgress(5000);
    expect(p.grade.name, 'Légende');
    expect(p.next, isNull);
    expect(p.fraction, 1);
    expect(gradeProgress(-4).grade.name, 'Apprenti');
  });

  test('calibrage : un 1er poème donne Récitant, les derniers grades demandent des mois', () {
    // 1 poème de 24 vers appris : 24 × 0,30 = 7 gemmes (Apprenti), Récitant dès la 1re révision réussie.
    expect((24 * 0.30).round(), lessThan(10));
    expect((24 * 0.45).round(), greaterThanOrEqualTo(10));
    // 1 poème/semaine de 20 vers, bien su : ~20 gemmes par semaine -> Maître vers 6 mois, Légende au-delà de 2 ans.
    final weeks = kGrades.map((g) => g.minGems / 18.0).toList();
    expect(weeks[5], greaterThan(20));
    expect(weeks[9], greaterThan(100));
  });

  test('AppState : passage de grade annoncé une seule fois, jamais rétroactif', () async {
    var now = DateTime(2026, 12, 23, 9);
    final st = AppState(catalog: catalog, clock: () => now);
    await st.load();
    expect(st.gems, 0);
    expect(st.pendingPromotion, isNull);
    st.addQueued(fake('A', 40));
    st.markLearned('A'); // 40 vers × 0,30 = 12 gemmes -> Récitant
    expect(st.gems, 12);
    expect(st.gradeProg.grade.name, 'Récitant');
    expect(st.pendingPromotion?.name, 'Récitant');
    expect(st.takePromotion()?.name, 'Récitant');
    expect(st.pendingPromotion, isNull);
    st.addQueued(fake('B', 5));
    st.markLearned('B'); // pas de nouveau grade : pas d'annonce
    expect(st.pendingPromotion, isNull);
    // rechargement : le grade déjà atteint n'est pas ré-annoncé
    final copy = AppState(catalog: catalog, clock: () => now);
    copy.settings = AppSettings.fromJson(jsonDecode(jsonEncode(st.settings.toJson())) as Map<String, dynamic>);
    expect(copy.settings.maxGrade, 1);
    st.dispose();
    copy.dispose();
  });

  test('FriendRow : serveur 0.2 (gemmes, grade, derniers poèmes) et serveur 0.1.x (score seul)', () {
    final neu = FriendRow.fromJson({
      'pseudo': 'Alice', 'rank': 1, 'poems_count': 4, 'score': 120.4, 'gems': 120, 'streak': 3,
      'recent': [
        {'type': 'learned', 'poem_key': 'k', 'poem_title': 'Le Lac', 'poet': 'Lamartine', 'day': '2026-12-20'}
      ]
    });
    expect(neu.gems, 120);
    expect(neu.grade.name, 'Rhapsode');
    expect(neu.recent.single.title, 'Le Lac');
    final old = FriendRow.fromJson({'pseudo': 'Bob', 'poems_count': 1, 'score': 41.6});
    expect(old.gems, 42);
    expect(old.grade.name, 'Lettré');
    expect(old.recent, isEmpty);
  });
}
