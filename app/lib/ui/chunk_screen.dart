import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/scheduler.dart';
import '../models/poem.dart';
import '../state/app_state.dart';
import 'poem_screen.dart';
import 'recite_screen.dart';
import 'voice_check_screen.dart';
import 'widgets.dart';

/// Un morceau d'un poème appris par morceaux : lecture, « Me tester », « J'ai appris ce morceau »,
/// puis récitation du morceau quand il est appris.
class ChunkScreen extends StatefulWidget {
  final String id;
  final int index;
  const ChunkScreen({super.key, required this.id, required this.index});
  @override
  State<ChunkScreen> createState() => _ChunkScreenState();
}

class _ChunkScreenState extends State<ChunkScreen> {
  double size = 21;

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final p = st.poem(widget.id);
    if (p == null || widget.index >= p.chunks.length) {
      // Le poème entier est appris (les morceaux ont été effacés) ou retiré.
      if (p != null) return PoemScreen(id: widget.id);
      return const Scaffold(body: Center(child: Text('Poème introuvable')));
    }
    final i = widget.index;
    final c = p.chunks[i];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final lines = st.displayLines(p.chunkLinesAt(i), p.poet);
    final label = 'Morceau ${i + 1}/${p.chunks.length}';

    // Rappel : dernier vers du morceau précédent, pour enchaîner.
    String? previousLast;
    if (i > 0) {
      final prev = st.displayLines(p.chunkLinesAt(i - 1), p.poet).where((l) => l.trim().isNotEmpty).toList();
      if (prev.isNotEmpty) previousLast = prev.last;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(label),
        actions: [
          IconButton(tooltip: 'Texte plus petit', icon: const Icon(Icons.text_decrease), onPressed: () => setState(() => size = (size - 2).clamp(15, 32))),
          IconButton(tooltip: 'Texte plus grand', icon: const Icon(Icons.text_increase), onPressed: () => setState(() => size = (size + 2).clamp(15, 32))),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
        Text(p.title, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
        const SizedBox(height: 4),
        if (p.poet.isNotEmpty) Text(p.poet, style: t.titleMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          Chip(label: Text(label), visualDensity: VisualDensity.compact),
          Chip(label: Text('${p.chunkVerseCount(i)} vers'), visualDensity: VisualDensity.compact),
          Chip(
            label: Text(c.learned ? 'Morceau appris' : 'À apprendre'),
            visualDensity: VisualDensity.compact,
          ),
          if (c.learned && c.nextDue != null) Chip(label: Text('Révision : ${dueLabelFor(c.nextDue, st.today)}'), visualDensity: VisualDensity.compact),
        ]),
        if (previousLast != null) ...[
          const SizedBox(height: 14),
          Text('Le morceau précédent s’achevait par :', style: t.bodySmall?.copyWith(color: cs.secondary)),
          Text('… $previousLast', style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic, color: cs.secondary)),
        ],
        const SizedBox(height: 14),
        Divider(color: cs.outlineVariant),
        const SizedBox(height: 14),
        PoemText(lines, size: size),
        if (c.history.isNotEmpty) ...[
          const SectionTitle('Historique'),
          for (final h in c.history.reversed.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text('${dateLongue(h.day)} — ${h.rating.label}', style: t.bodyLarge),
            ),
        ],
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.mic_none),
              label: const Text('Me tester'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => VoiceCheckScreen(
                  title: '${p.title} — ${label.toLowerCase()}',
                  poet: p.poet,
                  lines: lines,
                  origin: VoiceCheckOrigin.training,
                ),
              )),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: c.learned
                  ? FilledButton.icon(
                      icon: const Icon(Icons.record_voice_over_outlined),
                      label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Réciter ce morceau', maxLines: 1)),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReciteScreen(id: p.id, chunk: i))),
                    )
                  : FilledButton.icon(
                      icon: const Icon(Icons.check),
                      label: const FittedBox(fit: BoxFit.scaleDown, child: Text("J'ai appris ce morceau", maxLines: 1)),
                      onPressed: () => markChunkLearnedWithFeedback(context, p.id, i),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Marque un morceau comme appris ; si c'était le dernier, le poème entier devient appris.
void markChunkLearnedWithFeedback(BuildContext context, String id, int index) {
  final st = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final n = st.poem(id)?.chunks.length ?? 0;
  final whole = st.markChunkLearned(id, index);
  final p = st.poem(id);
  messenger.hideCurrentSnackBar();
  if (whole) {
    final d = p?.nextDue;
    messenger.showSnackBar(SnackBar(
      content: Text(d == null
          ? 'Tous les morceaux sont appris : le poème entier est appris.'
          : 'Tous les morceaux sont appris : le poème entier est appris. Première révision ${relatif(d, st.today)}.'),
      duration: const Duration(seconds: 6),
    ));
  } else {
    final d = p != null && index < p.chunks.length ? p.chunks[index].nextDue : null;
    final left = n - (p?.chunksLearned ?? 0);
    messenger.showSnackBar(SnackBar(
      content: Text('Morceau ${index + 1} appris${d == null ? '' : ' · première révision ${relatif(d, st.today)}'}. '
          'Encore $left morceau${left > 1 ? 'x' : ''} avant le poème entier.'),
      duration: const Duration(seconds: 5),
    ));
  }
}

/// Section « Apprendre par morceaux » de la fiche d'un poème à apprendre.
class ChunkSection extends StatelessWidget {
  final PoemEntry poem;
  const ChunkSection({super.key, required this.poem});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final p = poem;
    if (p.status != PoemStatus.queued) return const SizedBox.shrink();

    if (!p.inChunks) {
      if (!st.canLearnInChunks(p)) return const SizedBox.shrink();
      final preview = st.chunkPreview(p);
      return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.view_agenda_outlined, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(child: Text('Apprendre par morceaux', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              ]),
              const SizedBox(height: 8),
              Text(
                'Ce poème peut être appris en ${preview.length} morceaux (${preview.join(', ')} vers), '
                'coupés autant que possible entre les strophes. Chaque morceau se travaille puis se récite '
                'comme un poème ; quand tous sont appris, tu récites le poème entier.',
                style: t.bodyMedium,
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.splitscreen_outlined),
                  label: Text('Apprendre en ${preview.length} morceaux'),
                  onPressed: () => st.enableChunks(p.id),
                ),
              ),
            ]),
          ),
        ),
      );
    }

    final next = p.chunks.indexWhere((c) => !c.learned);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.view_agenda_outlined, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(child: Text('Apprentissage par morceaux', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              Text('${p.chunksLearned}/${p.chunks.length}', style: t.titleMedium?.copyWith(color: cs.secondary)),
            ]),
            const SizedBox(height: 6),
            for (var i = 0; i < p.chunks.length; i++)
              _ChunkRow(poem: p, index: i, isNext: i == next),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Revenir au poème entier ?'),
                      content: const Text('La progression des morceaux et leurs révisions seront abandonnées.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Poème entier')),
                      ],
                    ),
                  );
                  if (ok == true) st.disableChunks(p.id);
                },
                child: const Text('Revenir au poème entier'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ChunkRow extends StatelessWidget {
  final PoemEntry poem;
  final int index;
  final bool isNext;
  const _ChunkRow({required this.poem, required this.index, required this.isNext});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final c = poem.chunks[index];
    final lines = st.displayLines(poem.chunkLinesAt(index), poem.poet).where((l) => l.trim().isNotEmpty).toList();
    final first = lines.isEmpty ? '' : lines.first;
    final status = c.learned
        ? 'Appris${c.nextDue == null ? '' : ' · révision ${dueLabelFor(c.nextDue, st.today)}'}'
        : (isNext ? 'À apprendre maintenant' : 'À apprendre ensuite');
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChunkScreen(id: poem.id, index: index))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(children: [
          Icon(
            c.learned ? Icons.check_circle : (isNext ? Icons.radio_button_checked : Icons.radio_button_unchecked),
            color: c.learned ? cs.primary : (isNext ? cs.primary : cs.outline),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Morceau ${index + 1} · ${poem.chunkVerseCount(index)} vers', style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              Text('« ${first.replaceFirst(RegExp(r'^[«»"\s]+'), '')} »', style: t.bodyMedium?.copyWith(fontStyle: FontStyle.italic), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(status, style: t.bodySmall?.copyWith(color: cs.secondary)),
            ]),
          ),
          Icon(Icons.chevron_right, color: cs.outline),
        ]),
      ),
    );
  }
}
