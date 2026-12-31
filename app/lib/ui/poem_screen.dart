import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/scheduler.dart';
import '../models/poem.dart';
import '../services/poem_parser.dart';
import '../state/app_state.dart';
import 'chunk_screen.dart';
import 'recite_screen.dart';
import 'suggest_poem.dart';
import 'voice_check_screen.dart';
import 'widgets.dart';

/// Fiche d'un poème : soit un poème de la liste ([id]), soit un aperçu Wikisource ([preview]).
class PoemScreen extends StatefulWidget {
  final String? id;
  final ParsedPoem? preview;
  const PoemScreen({super.key, this.id, this.preview}) : assert(id != null || preview != null);
  @override
  State<PoemScreen> createState() => _PoemScreenState();
}

class _PoemScreenState extends State<PoemScreen> {
  double size = 21;
  bool showOriginal = false;

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final String pid = widget.id ?? widget.preview!.page;
    final entry = st.poem(pid);
    final sourceLines = entry?.lines ?? widget.preview!.lines;
    final poetName = entry?.poet ?? widget.preview!.poet;
    final hasOriginal = st.hasOriginalSpelling(sourceLines, poetName);
    final lines = st.displayLines(sourceLines, poetName, original: showOriginal || !st.settings.modernSpelling);
    final title = entry?.title ?? widget.preview!.title;
    final poet = entry?.poet ?? widget.preview!.poet;
    final collection = entry?.collection ?? widget.preview!.collection;
    final verses = lines.where((l) => l.trim().isNotEmpty).length;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(tooltip: 'Texte plus petit', icon: const Icon(Icons.text_decrease), onPressed: () => setState(() => size = (size - 2).clamp(15, 32))),
          IconButton(tooltip: 'Texte plus grand', icon: const Icon(Icons.text_increase), onPressed: () => setState(() => size = (size + 2).clamp(15, 32))),
          if (entry != null || hasOriginal || st.social != null)
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'remove') {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Retirer ce poème ?'),
                      content: const Text('Son historique de révisions sera supprimé.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Retirer')),
                      ],
                    ),
                  );
                  if (ok == true && context.mounted) {
                    st.remove(entry!.id);
                    Navigator.pop(context);
                  }
                } else if (v == 'original') {
                  setState(() => showOriginal = !showOriginal);
                } else if (v == 'suggest') {
                  await suggestPoemToFriend(context, poemKey: pid, title: title, poet: poet, collection: collection);
                } else if (v == 'source') {
                  await Clipboard.setData(ClipboardData(text: entry!.sourceUrl));
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lien Wikisource copié')));
                }
              },
              itemBuilder: (_) => [
                if (hasOriginal && st.settings.modernSpelling)
                  PopupMenuItem(value: 'original', child: Text(showOriginal ? 'Voir l’orthographe moderne' : 'Voir l’orthographe d’origine')),
                if (st.social != null) const PopupMenuItem(value: 'suggest', child: Text('Suggérer à un ami')),
                if (entry != null) const PopupMenuItem(value: 'source', child: Text('Copier le lien Wikisource')),
                if (entry != null) const PopupMenuItem(value: 'remove', child: Text('Retirer de ma liste')),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text(title, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
          const SizedBox(height: 6),
          if (poet.isNotEmpty) Text(poet, style: t.titleMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600)),
          if (collection.isNotEmpty) Text(collection, style: t.bodyLarge?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Chip(label: Text('$verses vers'), visualDensity: VisualDensity.compact),
            if (entry != null)
              Chip(
                label: Text(entry.inChunks ? 'Par morceaux : ${entry.chunksLearned}/${entry.chunks.length} appris' : statusLabel(entry)),
                visualDensity: VisualDensity.compact,
              ),
            if (entry != null && entry.isActive && entry.nextDue != null)
              Chip(label: Text('Révision : ${nextDueLabel(entry, st.today)}'), visualDensity: VisualDensity.compact),
            if (entry != null && entry.status == PoemStatus.known && entry.level != null)
              Chip(label: Text('Niveau : ${entry.level!.label.toLowerCase()}'), visualDensity: VisualDensity.compact),
          ]),
          if (entry != null && entry.status == PoemStatus.known)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.tune),
                label: const Text('Changer le niveau'),
                onPressed: () async {
                  final lvl = await pickKnownLevel(context, title: 'À quel point le connais-tu maintenant ?');
                  if (lvl == null) return;
                  st.changeKnownLevel(entry.id, lvl);
                  if (context.mounted) {
                    final p = st.poem(entry.id);
                    final due = p?.nextDue;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Niveau : ${lvl.label.toLowerCase()}${due == null ? '' : ' · prochaine révision : ${nextDueLabel(p!, st.today)}'}'),
                    ));
                  }
                },
              ),
            ),
          if (entry != null && entry.isActive) ...[
            const SizedBox(height: 10),
            Row(children: [
              Text('Solidité', style: t.bodyMedium),
              const SizedBox(width: 10),
              Expanded(child: StrengthBar(st.strengthOf(entry))),
              const SizedBox(width: 10),
              Text('${(st.strengthOf(entry) * 100).round()} %', style: t.bodyMedium),
            ]),
          ],
          if (entry != null) ChunkSection(poem: entry),
          const SizedBox(height: 18),
          Divider(color: cs.outlineVariant),
          const SizedBox(height: 18),
          PoemText(lines, size: size),
          if (hasOriginal && st.settings.modernSpelling)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: Icon(showOriginal ? Icons.auto_fix_high : Icons.history_edu_outlined),
                label: Text(showOriginal ? 'Voir l’orthographe moderne' : 'Voir l’orthographe d’origine'),
                onPressed: () => setState(() => showOriginal = !showOriginal),
              ),
            ),
          if (hasOriginal && !st.settings.modernSpelling)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Orthographe d’origine (modernisation désactivée dans les réglages).', style: t.bodySmall?.copyWith(color: cs.secondary)),
            ),
          Divider(color: cs.outlineVariant),
          _CommentCard(entry: entry, serverConnected: st.social != null),
          if (entry != null && entry.history.isNotEmpty) ...[
            const SectionTitle('Historique'),
            for (final h in entry.history.reversed.take(8))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('${dateLongue(h.day)} — ${h.rating.label}', style: t.bodyLarge),
              ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: _Actions(entry: entry, preview: widget.preview))),
    );
  }
}

class _Actions extends StatelessWidget {
  final PoemEntry? entry;
  final ParsedPoem? preview;
  const _Actions({this.entry, this.preview});

  @override
  Widget build(BuildContext context) {
    final st = context.read<AppState>();
    final e = entry;
    if (e == null) {
      return Row(children: [
        Expanded(
          child: FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('À apprendre'),
            onPressed: () => quickAdd(context, page: preview!.page, parsed: preview),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton(
            onPressed: () async {
              final lvl = await pickKnownLevel(context);
              if (lvl == null) return;
              st.addQueued(preview!);
              st.markKnown(preview!.page, lvl);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('« ${preview!.title} » ajouté (déjà connu)')));
              }
            },
            child: const Text('Je le connais déjà'),
          ),
        ),
      ]);
    }
    if (e.status == PoemStatus.queued) {
      // Entraînement : petit bouton facultatif pour se tester à voix haute pendant qu'on apprend.
      if (e.inChunks) {
        // Apprentissage par morceaux : chaque morceau a ses propres boutons ; ici, seulement
        // la possibilité de déclarer le poème entier appris.
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.check),
            label: const Text("J'ai appris le poème entier"),
            onPressed: () => markLearnedWithFeedback(context, e.id),
          ),
        );
      }
      return Row(children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.mic_none),
          label: const Text('Me tester'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => VoiceCheckScreen(
              title: e.title,
              poet: e.poet,
              lines: st.displayLines(e.lines, e.poet),
              origin: VoiceCheckOrigin.training,
            ),
          )),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(e.inChunks ? "J'ai appris le poème entier" : "J'ai appris ce poème"),
            onPressed: () => markLearnedWithFeedback(context, e.id),
          ),
        ),
      ]);
    }
    return FilledButton.icon(
      icon: const Icon(Icons.record_voice_over_outlined),
      label: const Text('Réciter maintenant'),
      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReciteScreen(id: e.id))),
    );
  }
}

class _CommentCard extends StatelessWidget {
  final PoemEntry? entry;
  final bool serverConnected;
  const _CommentCard({this.entry, required this.serverConnected});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final c = entry?.comment;
    if (entry == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.auto_stories_outlined, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(child: Text('Pour mieux le connaître', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              if (c != null) Chip(label: const Text('Généré par IA'), visualDensity: VisualDensity.compact, avatar: const Icon(Icons.auto_awesome, size: 16)),
            ]),
            const SizedBox(height: 8),
            if (c != null) ...[
              Text(c.context, style: t.bodyLarge),
              for (final f in c.figures)
                Padding(padding: const EdgeInsets.only(top: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  '),
                  Expanded(child: Text(f, style: t.bodyLarge)),
                ])),
              const SizedBox(height: 8),
              Text("Commentaire généré par IA : à vérifier, il peut contenir des erreurs.", style: t.bodySmall?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic)),
            ] else
              Text(
                serverConnected
                    ? "Pas encore de commentaire (serveur sans clé IA ou injoignable). Il sera récupéré à la prochaine synchronisation."
                    : "Le commentaire (contexte historique, figures de style) est généré par l'IA par le serveur des amis : connecte-toi à un serveur dans l'onglet Amis pour l'obtenir.",
                style: t.bodyMedium?.copyWith(color: cs.secondary),
              ),
          ]),
        ),
      ),
    );
  }
}
