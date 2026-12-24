import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/scheduler.dart';
import '../state/app_state.dart';
import 'voice_check_screen.dart';
import 'widgets.dart';

/// Récitation : on récite de mémoire, on révèle le texte, puis on s'auto-évalue.
class ReciteScreen extends StatefulWidget {
  final String id;
  const ReciteScreen({super.key, required this.id});
  @override
  State<ReciteScreen> createState() => _ReciteScreenState();
}

class _ReciteScreenState extends State<ReciteScreen> {
  bool hint = false;
  bool revealed = false;

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final p = st.poem(widget.id);
    if (p == null) return const Scaffold(body: Center(child: Text('Poème introuvable')));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final preview = revealed ? st.previewRatings(p.id) : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Récitation')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
        Text(p.title, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
        const SizedBox(height: 4),
        Text([p.poet, p.collection].where((s) => s.isNotEmpty).join(' · '), style: t.titleMedium?.copyWith(color: cs.secondary)),
        const SizedBox(height: 20),
        if (!revealed) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Récite le poème de mémoire, à voix haute ou dans ta tête.', style: t.titleMedium),
                const SizedBox(height: 6),
                Text('${p.verses} vers', style: t.bodyMedium?.copyWith(color: cs.secondary)),
                if (hint) ...[
                  const SizedBox(height: 16),
                  Text('Premier vers :', style: t.bodySmall),
                  Text(p.firstLine, style: t.titleLarge?.copyWith(fontStyle: FontStyle.italic)),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 16),
          if (!hint)
            OutlinedButton.icon(icon: const Icon(Icons.lightbulb_outline), label: const Text('Un indice (1er vers)'), onPressed: () => setState(() => hint = true)),
          const SizedBox(height: 10),
          FilledButton.icon(icon: const Icon(Icons.visibility_outlined), label: const Text('Voir le texte'), onPressed: () => setState(() => revealed = true)),
          const SizedBox(height: 10),
          // Vérification vocale facultative : n'empêche pas de voir le texte et de s'auto-évaluer.
          OutlinedButton.icon(
            icon: const Icon(Icons.mic_none),
            label: const Text('Vérifier ma récitation à voix haute'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => VoiceCheckScreen(
                title: p.title,
                poet: p.poet,
                lines: st.displayLines(p.lines, p.poet),
                origin: VoiceCheckOrigin.recitation,
              ),
            )),
          ),
        ] else ...[
          PoemText(st.displayLines(p.lines, p.poet), size: 20),
          const Divider(),
          const SizedBox(height: 14),
          Text('Comment était ta récitation ?', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final r in Rating.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _RatingButton(
                rating: r,
                caption: 'Prochaine révision ${relatif(preview![r]!.nextDue, st.today)}',
                onTap: () => _rate(context, st, p.id, r),
              ),
            ),
        ],
      ]),
    );
  }

  void _rate(BuildContext context, AppState st, String id, Rating r) {
    final res = st.review(id, r);
    final others = st.dueToday.where((e) => e.id != id).toList();
    final nav = Navigator.of(context);
    final msg = ScaffoldMessenger.of(context);
    msg.hideCurrentSnackBar();
    msg.showSnackBar(SnackBar(content: Text('${r.label} — prochaine révision ${relatif(res.nextDue, st.today)}')));
    if (others.isNotEmpty) {
      nav.pushReplacement(MaterialPageRoute(builder: (_) => ReciteScreen(id: others.first.id)));
    } else {
      nav.pop();
    }
  }
}

class _RatingButton extends StatelessWidget {
  final Rating rating;
  final String caption;
  final VoidCallback onTap;
  const _RatingButton({required this.rating, required this.caption, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (rating) {
      Rating.rate => const Color(0xFFB3382C),
      Rating.difficile => const Color(0xFFC77D1A),
      Rating.bien => const Color(0xFF4F7A3A),
      Rating.parfait => const Color(0xFF1F6F6B),
    };
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            Container(width: 6, height: 38, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(rating.label, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(caption, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.secondary)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
