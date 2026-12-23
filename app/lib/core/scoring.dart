import 'dates.dart';

/// Solidité de mémorisation (0–1) d'un poème selon son stade de révision.
/// Un poème en retard de révision perd progressivement en solidité.
class Scoring {
  static const stageStrength = [0.30, 0.45, 0.60, 0.72, 0.84, 0.93, 1.0];

  static double strength({
    required int stage,
    required DateTime? nextDue,
    required DateTime today,
    int? gapDays,
  }) {
    final base = stageStrength[stage.clamp(0, 6)];
    if (nextDue == null) return base;
    final late = daysBetween(nextDue, today);
    if (late <= 0) return base;
    final gap = (gapDays ?? 7).clamp(1, 365);
    final factor = (1 - late / (gap * 4.0)).clamp(0.6, 1.0);
    return base * factor;
  }
}

class ScoreBreakdown {
  /// Score global : somme de (nombre de vers × solidité), arrondi.
  final double score;
  final int poems;
  final int learned;
  final int known;
  final int verses;
  final int words;

  /// Mots mémorisés « pondérés » par la solidité.
  final double weightedWords;
  const ScoreBreakdown({
    required this.score,
    required this.poems,
    required this.learned,
    required this.known,
    required this.verses,
    required this.words,
    required this.weightedWords,
  });
  static const zero = ScoreBreakdown(score: 0, poems: 0, learned: 0, known: 0, verses: 0, words: 0, weightedWords: 0);
}
