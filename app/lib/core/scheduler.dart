import 'dates.dart';

/// Auto-évaluation après une récitation.
enum Rating { rate, difficile, bien, parfait }

extension RatingX on Rating {
  String get label => const ['Raté', 'Difficile', 'Bien', 'Parfait'][index];
  String get code => name; // rate | difficile | bien | parfait
  static Rating fromCode(String c) => Rating.values.firstWhere((r) => r.name == c, orElse: () => Rating.bien);
}

/// Niveau déclaré pour un poème déjà su (import).
enum KnownLevel { fragile, moyen, bien }

extension KnownLevelX on KnownLevel {
  String get label => const ['Fragile', 'Moyen', 'Bien su'][index];
  static KnownLevel fromCode(String c) => KnownLevel.values.firstWhere((r) => r.name == c, orElse: () => KnownLevel.moyen);
}

class ReviewResult {
  final int stage;
  final int gap;
  final DateTime nextDue;
  const ReviewResult(this.stage, this.gap, this.nextDue);
}

class ImportRequest {
  final String id;
  final KnownLevel level;
  const ImportRequest(this.id, this.level);
}

class ImportPlanItem {
  final String id;
  final int stage;
  final DateTime nextDue;
  const ImportPlanItem(this.id, this.stage, this.nextDue);
}

/// Répétition espacée : J+1, J+3, J+7, J+14, J+30, J+60 après l'apprentissage,
/// puis une révision d'entretien tous les 90 jours.
///
/// `stage` = nombre de révisions réussies. L'écart (en jours) avant la prochaine
/// révision dépend du stade : [1, 2, 4, 7, 16, 30] (soit J+1, J+3, J+7, J+14, J+30,
/// J+60 quand on révise à l'heure), puis 90.
///
/// Étalement : chaque révision peut être décalée dans une fenêtre de tolérance autour
/// de sa date idéale pour viser ~`perDay` poème(s) à réciter par jour.
class Scheduler {
  static const offsets = [1, 3, 7, 14, 30, 60];
  static const gaps = [1, 2, 4, 7, 16, 30];
  static const maintenanceGap = 90;
  static const maxStage = 6;

  static int gapForStage(int stage) => stage < gaps.length ? gaps[stage] : maintenanceGap;

  /// Tolérance (jours avant / après la date idéale) selon l'écart.
  static ({int early, int late}) tolerance(int gap) =>
      (early: (gap ~/ 7).clamp(0, 3), late: (gap ~/ 4).clamp(1, 5));

  /// Charge par jour : nombre de poèmes à réciter. Les retards comptent pour aujourd'hui.
  static Map<String, int> buildLoad(Iterable<DateTime?> dues, DateTime today) {
    final t = dateOnly(today);
    final load = <String, int>{};
    for (final d in dues) {
      if (d == null) continue;
      var day = dateOnly(d);
      if (day.isBefore(t)) day = t;
      load.update(ymd(day), (v) => v + 1, ifAbsent: () => 1);
    }
    return load;
  }

  static double _cost(int load, int dist, bool early, int perDay) {
    final over = load >= perDay ? load - perDay + 1 : 0;
    return over * 10.0 + load + dist + (early ? 0.5 : 0);
  }

  /// Choisit le jour d'une révision idéalement prévue à `today + gap`.
  /// Jamais avant demain, jamais plus tôt que la tolérance, jamais plus tard non plus.
  static DateTime pickDay({
    required DateTime today,
    required int gap,
    required Map<String, int> load,
    int perDay = 1,
  }) {
    final t = dateOnly(today);
    final ideal = addDays(t, gap);
    final tol = tolerance(gap);
    final lo = addDays(ideal, -tol.early);
    final minDay = addDays(t, 1);
    final from = lo.isBefore(minDay) ? minDay : lo;
    final to = addDays(ideal, tol.late);
    DateTime best = ideal;
    double bestCost = double.infinity;
    for (var d = from; !d.isAfter(to); d = addDays(d, 1)) {
      final c = _cost(load[ymd(d)] ?? 0, daysBetween(ideal, d).abs(), d.isBefore(ideal), perDay);
      if (c < bestCost) {
        bestCost = c;
        best = d;
      }
    }
    return best;
  }

  /// Prochaine étape après une récitation.
  static ReviewResult applyRating({
    required int stage,
    required Rating rating,
    required DateTime today,
    required Map<String, int> load,
    int perDay = 1,
  }) {
    int newStage;
    int gap;
    switch (rating) {
      case Rating.rate:
        newStage = (stage - 2).clamp(0, maxStage);
        gap = 1;
        break;
      case Rating.difficile:
        newStage = stage.clamp(0, maxStage);
        gap = (gapForStage(newStage) / 2).ceil().clamp(1, 45);
        break;
      case Rating.bien:
        newStage = (stage + 1).clamp(0, maxStage);
        gap = gapForStage(newStage);
        break;
      case Rating.parfait:
        newStage = (stage + 1).clamp(0, maxStage);
        gap = (gapForStage(newStage) * 1.5).round();
        break;
    }
    final due = pickDay(today: today, gap: gap, load: load, perDay: perDay);
    return ReviewResult(newStage, gap, due);
  }

  /// Date de la 1re révision d'un poème tout juste appris.
  static DateTime firstReview({required DateTime today, required Map<String, int> load, int perDay = 1}) =>
      pickDay(today: today, gap: gaps[0], load: load, perDay: perDay);

  static int stageForLevel(KnownLevel l) => switch (l) {
        KnownLevel.fragile => 0,
        KnownLevel.moyen => 2,
        KnownLevel.bien => 4,
      };

  // (date idéale, fenêtre souhaitée [min, max]) en jours à partir d'aujourd'hui
  static ({int ideal, int min, int max}) _importWindow(KnownLevel l) => switch (l) {
        KnownLevel.fragile => (ideal: 1, min: 1, max: 5),
        KnownLevel.moyen => (ideal: 4, min: 2, max: 10),
        KnownLevel.bien => (ideal: 16, min: 8, max: 28),
      };

  /// Planifie d'un coup l'import de poèmes déjà connus : l'intervalle initial dépend du
  /// niveau, puis les dates sont étalées (les fragiles d'abord) pour viser `perDay`
  /// poème(s) par jour. `load` = charge existante (modifiée en place).
  static List<ImportPlanItem> planImport({
    required List<ImportRequest> items,
    required DateTime today,
    required Map<String, int> load,
    int perDay = 1,
  }) {
    final t = dateOnly(today);
    final order = [...items]..sort((a, b) => a.level.index.compareTo(b.level.index));
    final plan = <String, ImportPlanItem>{};
    for (final it in order) {
      final w = _importWindow(it.level);
      DateTime? best;
      var bestCost = double.infinity;
      for (var n = 1; n <= 120; n++) {
        final d = addDays(t, n);
        final outside = n < w.min ? (w.min - n) : (n > w.max ? n - w.max : 0);
        final l = load[ymd(d)] ?? 0;
        final over = l >= perDay ? l - perDay + 1 : 0;
        final c = over * 40.0 + l + outside * 3.0 + (n - w.ideal).abs() * 0.3;
        if (c < bestCost) {
          bestCost = c;
          best = d;
        }
      }
      load.update(ymd(best!), (v) => v + 1, ifAbsent: () => 1);
      plan[it.id] = ImportPlanItem(it.id, stageForLevel(it.level), best);
    }
    // restitue dans l'ordre d'origine
    return [for (final it in items) plan[it.id]!];
  }
}
