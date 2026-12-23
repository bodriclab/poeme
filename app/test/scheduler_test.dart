import 'package:flutter_test/flutter_test.dart';
import 'package:poeme/core/dates.dart';
import 'package:poeme/core/scheduler.dart';
import 'package:poeme/core/scoring.dart';

void main() {
  final today = DateTime(2026, 12, 23);

  test('premier rappel : demain (J+1) quand rien d\'autre', () {
    final d = Scheduler.firstReview(today: today, load: {});
    expect(d, DateTime(2026, 12, 24));
  });

  test('intervalles nominaux J+1, J+3, J+7, J+14, J+30, J+60 (révisions à l\'heure, jours libres)', () {
    var stage = 0;
    var day = today; // jour d'apprentissage
    final learned = today;
    final offsets = <int>[];
    var due = Scheduler.firstReview(today: day, load: {});
    for (var i = 0; i < 6; i++) {
      offsets.add(daysBetween(learned, due));
      day = due;
      final r = Scheduler.applyRating(stage: stage, rating: Rating.bien, today: day, load: {});
      stage = r.stage;
      due = r.nextDue;
    }
    expect(offsets, [1, 3, 7, 14, 30, 60]);
    expect(stage, 6);
    // ensuite : entretien tous les 90 jours
    final r = Scheduler.applyRating(stage: 6, rating: Rating.bien, today: day, load: {});
    expect(daysBetween(day, r.nextDue), 90);
  });

  test('notes : Raté recule, Difficile répète plus tôt, Parfait allonge', () {
    final bien = Scheduler.applyRating(stage: 3, rating: Rating.bien, today: today, load: {});
    final parfait = Scheduler.applyRating(stage: 3, rating: Rating.parfait, today: today, load: {});
    final diff = Scheduler.applyRating(stage: 3, rating: Rating.difficile, today: today, load: {});
    final rate = Scheduler.applyRating(stage: 3, rating: Rating.rate, today: today, load: {});
    expect(bien.stage, 4);
    expect(daysBetween(today, bien.nextDue), 16);
    expect(parfait.stage, 4);
    expect(daysBetween(today, parfait.nextDue), greaterThan(16));
    expect(diff.stage, 3);
    expect(daysBetween(today, diff.nextDue), lessThan(7));
    expect(rate.stage, 1);
    expect(daysBetween(today, rate.nextDue), 1);
  });

  test('étalement : un jour déjà occupé est évité, dans la tolérance', () {
    final load = {ymd(DateTime(2026, 12, 30)): 1}; // J+7 occupé
    final d = Scheduler.pickDay(today: today, gap: 7, load: load);
    expect(d, isNot(DateTime(2026, 12, 30)));
    final off = daysBetween(addDays(today, 7), d).abs();
    final tol = Scheduler.tolerance(7);
    expect(off <= (d.isBefore(addDays(today, 7)) ? tol.early : tol.late), true);
  });

  test('jamais avant demain et jamais hors tolérance, même si tout est chargé', () {
    final load = {for (var i = 0; i < 100; i++) ymd(addDays(today, i)): 3};
    for (final gap in [1, 2, 4, 7, 16, 30, 90]) {
      final d = Scheduler.pickDay(today: today, gap: gap, load: load);
      final tol = Scheduler.tolerance(gap);
      final off = daysBetween(addDays(today, gap), d);
      expect(d.isAfter(today), true, reason: 'gap $gap');
      expect(off >= -tol.early && off <= tol.late, true, reason: 'gap $gap off $off');
    }
  });

  test('simulation : 40 poèmes appris 1 par semaine — la charge reste proche de 1/jour', () {
    // un poème appris tous les 7 jours pendant 40 semaines ; on récite tout à l'heure (Bien).
    final dues = <int, DateTime>{}; // id -> due
    final stages = <int, int>{};
    final loadByDay = <String, int>{};
    var day = today;
    var nextId = 0;
    for (var d = 0; d < 7 * 40; d++) {
      day = addDays(today, d);
      // récitations du jour
      for (final id in dues.keys.toList()) {
        if (!dues[id]!.isAfter(day)) {
          loadByDay.update(ymd(day), (v) => v + 1, ifAbsent: () => 1);
          final others = Scheduler.buildLoad([for (final e in dues.entries) if (e.key != id) e.value], day);
          final r = Scheduler.applyRating(stage: stages[id]!, rating: Rating.bien, today: day, load: others);
          stages[id] = r.stage;
          dues[id] = r.nextDue;
        }
      }
      if (d % 7 == 0) {
        final id = nextId++;
        stages[id] = 0;
        dues[id] = Scheduler.firstReview(today: day, load: Scheduler.buildLoad(dues.values, day));
      }
    }
    final maxLoad = loadByDay.values.fold<int>(0, (m, v) => v > m ? v : m);
    expect(maxLoad, lessThanOrEqualTo(3));
    final over2 = loadByDay.values.where((v) => v > 2).length;
    expect(over2, lessThan(10));
  });

  test('import : intervalle initial selon le niveau, dates étalées', () {
    final items = [
      for (var i = 0; i < 10; i++) ImportRequest('f$i', KnownLevel.fragile),
      for (var i = 0; i < 10; i++) ImportRequest('m$i', KnownLevel.moyen),
      for (var i = 0; i < 10; i++) ImportRequest('b$i', KnownLevel.bien),
    ];
    final plan = Scheduler.planImport(items: items, today: today, load: {});
    final byId = {for (final p in plan) p.id: p};
    expect(byId['f0']!.stage, 0);
    expect(byId['m0']!.stage, 2);
    expect(byId['b0']!.stage, 4);
    final perDay = <String, int>{};
    for (final p in plan) {
      perDay.update(ymd(p.nextDue), (v) => v + 1, ifAbsent: () => 1);
      expect(p.nextDue.isAfter(today), true);
    }
    expect(perDay.values.reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(1));
    // les fragiles passent avant les "bien su"
    final lastFragile = [for (var i = 0; i < 10; i++) byId['f$i']!.nextDue].reduce((a, b) => a.isAfter(b) ? a : b);
    final firstBien = [for (var i = 0; i < 10; i++) byId['b$i']!.nextDue].reduce((a, b) => a.isBefore(b) ? a : b);
    expect(lastFragile.isBefore(firstBien), true);
    // pas tous le même jour : au moins 25 dates distinctes
    expect(perDay.length, greaterThanOrEqualTo(25));
  });

  test('import : tient compte de la charge existante', () {
    final load = {ymd(addDays(today, 1)): 1, ymd(addDays(today, 2)): 1};
    final plan = Scheduler.planImport(items: const [ImportRequest('a', KnownLevel.fragile)], today: today, load: load);
    expect(plan.single.nextDue, addDays(today, 3));
  });

  test('score : somme des vers pondérée par la solidité', () {
    expect(Scoring.strength(stage: 0, nextDue: today, today: today), 0.30);
    expect(Scoring.strength(stage: 6, nextDue: addDays(today, 5), today: today), 1.0);
    // en retard : la solidité baisse mais plafonne à 60 %
    final late = Scoring.strength(stage: 4, nextDue: addDays(today, -10), today: today, gapDays: 16);
    expect(late, lessThan(0.84));
    expect(late, greaterThanOrEqualTo(0.84 * 0.6));
    expect(Scoring.strength(stage: 4, nextDue: addDays(today, -1000), today: today, gapDays: 16), closeTo(0.84 * 0.6, 1e-9));
  });
}
