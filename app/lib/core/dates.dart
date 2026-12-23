/// Utilitaires de dates (jours calendaires locaux, sans heure).
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Ajoute [n] jours calendaires (sûr face au changement d'heure).
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Nombre de jours calendaires de [a] à [b] (négatif si b est avant a).
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseYmd(String s) {
  final p = s.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

const _mois = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
const _jours = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];

String moisFr(int month) => _mois[month - 1];
String jourFr(DateTime d) => _jours[d.weekday - 1];

/// « mercredi 23 décembre »
String dateLongue(DateTime d) => '${jourFr(d)} ${d.day} ${moisFr(d.month)}';

/// « aujourd'hui », « demain », « dans 5 jours », « il y a 2 jours »
String relatif(DateTime d, DateTime today) {
  final n = daysBetween(today, d);
  if (n == 0) return "aujourd'hui";
  if (n == 1) return 'demain';
  if (n == -1) return 'hier';
  if (n > 1) return 'dans $n jours';
  return 'il y a ${-n} jours';
}
