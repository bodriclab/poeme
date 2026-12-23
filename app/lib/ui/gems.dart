import 'package:flutter/material.dart';

import '../core/grades.dart';
import '../state/app_state.dart';
import 'package:provider/provider.dart';

/// Gemme : la « monnaie » de l'appli (sobre, couleur d'accent du thème papier).
class GemIcon extends StatelessWidget {
  final double size;
  const GemIcon({super.key, this.size = 22});
  @override
  Widget build(BuildContext context) => Icon(Icons.diamond_outlined, size: size, color: Theme.of(context).colorScheme.primary);
}

class GemCount extends StatelessWidget {
  final int gems;
  final TextStyle? style;
  final double iconSize;
  const GemCount(this.gems, {super.key, this.style, this.iconSize = 20});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        GemIcon(size: iconSize),
        const SizedBox(width: 4),
        Text('$gems', style: style ?? Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ]);
}

/// Barre de progression vers le grade suivant.
class GradeBar extends StatelessWidget {
  final GradeProgress p;
  const GradeBar(this.p, {super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: p.fraction, minHeight: 8, backgroundColor: cs.outlineVariant, color: cs.primary),
      ),
      const SizedBox(height: 4),
      Text(p.next == null ? 'Grade maximal atteint.' : '${p.toNext} gemme${p.toNext > 1 ? 's' : ''} avant « ${p.next!.name} »', style: t.bodySmall?.copyWith(color: cs.secondary)),
    ]);
  }
}

/// « Mes grades » : tous les paliers, débloqués ou non.
class GradesScreen extends StatelessWidget {
  const GradesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final p = st.gradeProg;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes grades')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Card(
          color: cs.primary.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                GemIcon(size: 34),
                const SizedBox(width: 8),
                Text('${p.gems}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, color: cs.primary, height: 1)),
                const SizedBox(width: 8),
                Text('gemmes', style: t.titleMedium),
              ]),
              const SizedBox(height: 8),
              Text(p.grade.name, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
              Text(p.grade.blurb, style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
              const SizedBox(height: 12),
              GradeBar(p),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text("Les gemmes se gagnent en apprenant des poèmes : chaque vers vaut une gemme multipliée par la solidité de ta mémoire (30 % juste après l'apprentissage, jusqu'à 100 % quand le poème est bien installé ; elle baisse si une révision est en retard). Plus un poème est long et bien su, plus il rapporte.", style: t.bodyMedium),
        const SizedBox(height: 6),
        Text('${st.score.verses} vers · ${st.score.words} mots dans ${st.score.poems} poème${st.score.poems > 1 ? 's' : ''}', style: t.bodyMedium?.copyWith(color: cs.secondary)),
        const SectionHeader('Les grades'),
        for (final g in kGrades)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              color: g.index == p.grade.index ? cs.primary.withValues(alpha: 0.10) : null,
              child: ListTile(
                leading: Icon(g.index <= p.grade.index ? Icons.check_circle : Icons.lock_outline, color: g.index <= p.grade.index ? cs.primary : cs.outline),
                title: Text(g.name, style: TextStyle(fontWeight: g.index == p.grade.index ? FontWeight.w800 : FontWeight.w600)),
                subtitle: Text(g.blurb),
                trailing: GemCount(g.minGems),
              ),
            ),
          ),
      ]),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String text;
  const SectionHeader(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
      );
}

/// Message sobre au passage de grade.
Future<void> showPromotion(BuildContext context, Grade g) {
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Nouveau grade'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.4, end: 1),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.scale(scale: v, child: child)),
          child: const GemIcon(size: 64),
        ),
        const SizedBox(height: 12),
        Text('Tu deviens ${g.name}', style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700), textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(g.blurb, style: Theme.of(c).textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic), textAlign: TextAlign.center),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Merci'))],
    ),
  );
}
