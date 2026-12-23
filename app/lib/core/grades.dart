/// Grades déblocables selon les gemmes (1 gemme = 1 point de score : vers × solidité).
/// Les mêmes seuils sont utilisés par le serveur (server/app/main.py : GRADES).
class Grade {
  final int index;
  final String name;
  final int minGems;
  final String blurb;
  const Grade(this.index, this.name, this.minGems, this.blurb);
}

const kGrades = <Grade>[
  Grade(0, 'Apprenti', 0, 'Tu poses les premiers vers.'),
  Grade(1, 'Récitant', 10, 'Tu récites sans trembler.'),
  Grade(2, 'Lettré', 40, 'Les poèmes te sont devenus familiers.'),
  Grade(3, 'Rhapsode', 100, 'Tu enchaînes les vers comme un chant.'),
  Grade(4, 'Aède', 220, 'La mémoire des anciens vit en toi.'),
  Grade(5, 'Maître', 450, 'Une anthologie vivante.'),
  Grade(6, 'Grand Maître', 800, 'Ta mémoire est un recueil entier.'),
  Grade(7, 'Poète', 1300, 'Les vers t\'habitent.'),
  Grade(8, 'Immortel', 2000, 'Digne du quai Conti.'),
  Grade(9, 'Légende', 3000, 'On cite ton nom parmi les grands.'),
];

class GradeProgress {
  final int gems;
  final Grade grade;
  final Grade? next;

  /// Avancement (0..1) vers le grade suivant ; 1 au grade maximal.
  final double fraction;
  final int toNext;
  const GradeProgress(this.gems, this.grade, this.next, this.fraction, this.toNext);
}

GradeProgress gradeProgress(int gems) {
  final g = gems < 0 ? 0 : gems;
  var cur = kGrades.first;
  for (final x in kGrades) {
    if (g >= x.minGems) cur = x;
  }
  final next = cur.index + 1 < kGrades.length ? kGrades[cur.index + 1] : null;
  if (next == null) return GradeProgress(g, cur, null, 1, 0);
  final span = next.minGems - cur.minGems;
  return GradeProgress(g, cur, next, ((g - cur.minGems) / span).clamp(0.0, 1.0), next.minGems - g);
}
