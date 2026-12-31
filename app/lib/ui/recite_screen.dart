import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../models/poem.dart';
import '../core/scheduler.dart';
import '../state/app_state.dart';
import 'voice_check_screen.dart';
import 'widgets.dart';

/// Récitation : on récite de mémoire, on révèle le texte, puis on s'auto-évalue.
class ReciteScreen extends StatefulWidget {
  final String id;

  /// Morceau à réciter (poème en cours d'apprentissage par morceaux), ou null pour le poème entier.
  final int? chunk;
  const ReciteScreen({super.key, required this.id, this.chunk});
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
    final ci = widget.chunk;
    if (ci != null && (ci >= p.chunks.length || !p.inChunks)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Récitation')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              p.chunks.isEmpty && p.isActive
                  ? 'Tous les morceaux sont appris : ce poème se récite maintenant en entier.'
                  : "Ce morceau n'est plus à réciter.",
              style: t0(context),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final lines = ci == null ? p.lines : p.chunkLinesAt(ci);
    final verses = ci == null ? p.verses : p.chunkVerseCount(ci);
    final firstLine = ci == null ? p.firstLine : lines.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    final chunkLabel = ci == null ? null : 'Morceau ${ci + 1}/${p.chunks.length}';
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final preview = revealed ? (ci == null ? st.previewRatings(p.id) : st.previewChunkRatings(p.id, ci)) : null;

    return Scaffold(
      appBar: AppBar(title: Text(chunkLabel == null ? 'Récitation' : 'Récitation · ${chunkLabel.toLowerCase()}')),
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
                Text(
                  ci == null
                      ? 'Récite le poème de mémoire, à voix haute ou dans ta tête.'
                      : 'Récite ce morceau de mémoire, à voix haute ou dans ta tête.',
                  style: t.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(chunkLabel == null ? '$verses vers' : '$chunkLabel · $verses vers', style: t.bodyMedium?.copyWith(color: cs.secondary)),
                if (hint) ...[
                  const SizedBox(height: 16),
                  Text('Premier vers :', style: t.bodySmall),
                  Text(firstLine, style: t.titleLarge?.copyWith(fontStyle: FontStyle.italic)),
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
            onPressed: () async {
              // La vérification peut renvoyer la note choisie sur son écran de résultat :
              // même effet que la note donnée après « Voir le texte ».
              final rated = await Navigator.of(context).push<Rating>(MaterialPageRoute(
                builder: (_) => VoiceCheckScreen(
                  title: p.title,
                  poet: p.poet,
                  lines: st.displayLines(lines, p.poet),
                  origin: VoiceCheckOrigin.recitation,
                  poemId: p.id,
                  chunk: ci,
                ),
              ));
              if (rated != null && context.mounted) _rate(context, context.read<AppState>(), p.id, rated, ci);
            },
          ),
        ] else ...[
          PoemText(st.displayLines(lines, p.poet), size: 20),
          const Divider(),
          const SizedBox(height: 14),
          Text('Comment était ta récitation ?', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final r in Rating.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RatingButton(
                rating: r,
                caption: 'Prochaine révision ${relatif(preview![r]!.nextDue, st.today)}',
                onTap: () => _rate(context, st, p.id, r, ci),
              ),
            ),
        ],
      ]),
    );
  }

  void _rate(BuildContext context, AppState st, String id, Rating r, int? chunk) {
    final res = chunk == null ? st.review(id, r) : st.reviewChunk(id, chunk, r);
    final current = ReviewItem(st.poem(id)!, chunk);
    final others = st.dueToday.where((e) => e != current).toList();
    final nav = Navigator.of(context);
    final msg = ScaffoldMessenger.of(context);
    msg.hideCurrentSnackBar();
    msg.showSnackBar(SnackBar(content: Text('${r.label} — prochaine révision ${relatif(res.nextDue, st.today)}')));
    if (others.isNotEmpty) {
      nav.pushReplacement(MaterialPageRoute(builder: (_) => ReciteScreen(id: others.first.poem.id, chunk: others.first.chunk)));
    } else {
      nav.pop();
    }
  }
}

TextStyle? t0(BuildContext context) => Theme.of(context).textTheme.titleMedium;
