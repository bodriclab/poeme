import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/scheduler.dart';
import '../models/poem.dart';
import '../services/poem_parser.dart';
import '../services/wikisource.dart';
import '../state/app_state.dart';
import 'add_screen.dart';
import 'chunk_screen.dart';
import 'poem_screen.dart';

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
          ?trailing,
        ]),
      );
}

class StrengthBar extends StatelessWidget {
  final double value;
  const StrengthBar(this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: 5, backgroundColor: c.outlineVariant, color: c.primary),
    );
  }
}

/// Texte d'un poème : strophes espacées, vers alignés à gauche.
class PoemText extends StatelessWidget {
  final List<String> lines;
  final double size;
  const PoemText(this.lines, {super.key, this.size = 20});
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: size, height: 1.45);
    final stanzas = <List<String>>[];
    var cur = <String>[];
    for (final l in lines) {
      if (l.trim().isEmpty) {
        if (cur.isNotEmpty) stanzas.add(cur);
        cur = [];
      } else {
        cur.add(l);
      }
    }
    if (cur.isNotEmpty) stanzas.add(cur);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in stanzas)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final l in s) Text(l, style: style)]),
          ),
      ],
    );
  }
}

String statusLabel(PoemEntry p) => switch (p.status) {
      PoemStatus.queued => 'À apprendre',
      PoemStatus.learned => 'Appris',
      PoemStatus.known => 'Déjà connu',
    };

/// Ligne de poème de la liste personnelle.
class MyPoemTile extends StatelessWidget {
  final PoemEntry poem;
  final String? trailingText;
  final VoidCallback? onTap;
  const MyPoemTile({super.key, required this.poem, this.trailingText, this.onTap});
  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final sub = [if (poem.poet.isNotEmpty) poem.poet, if (poem.collection.isNotEmpty) poem.collection].join(' · ');
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap ?? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(id: poem.id))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(poem.title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                if (sub.isNotEmpty) Text(sub, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.secondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                if (poem.isActive) StrengthBar(st.strengthOf(poem)) else Text('${poem.verses} vers · à apprendre', style: t.bodySmall),
              ]),
            ),
            if (trailingText != null) ...[const SizedBox(width: 12), Text(trailingText!, style: t.bodyMedium, textAlign: TextAlign.right)],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.outline),
          ]),
        ),
      ),
    );
  }
}

/// Carte d'un poème « à apprendre » : le bouton « J'ai appris ce poème » est DANS la carte,
/// sous un filet discret, pour qu'il soit sans ambiguïté rattaché à ce poème.
class QueuedPoemCard extends StatelessWidget {
  final PoemEntry poem;
  final VoidCallback? onTap;
  const QueuedPoemCard({super.key, required this.poem, this.onTap});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final sub = [if (poem.poet.isNotEmpty) poem.poet, if (poem.collection.isNotEmpty) poem.collection].join(' · ');
    void open() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(id: poem.id)));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          label: '${poem.title} : ouvrir le poème',
          child: InkWell(
            onTap: onTap ?? open,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(poem.title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (sub.isNotEmpty) Text(sub, style: t.bodyMedium?.copyWith(color: cs.secondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    Text(
                      poem.inChunks
                          ? '${poem.verses} vers · par morceaux : ${poem.chunksLearned}/${poem.chunks.length} appris'
                          : '${poem.verses} vers · à apprendre',
                      style: t.bodySmall,
                    ),
                  ]),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, color: cs.outline),
              ]),
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: cs.outlineVariant),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: LearnedButton(poem: poem, compact: true),
        ),
      ]),
    );
  }
}

/// Niveau d'un poème déjà su (bottom sheet) — renvoie null si annulé.
Future<KnownLevel?> pickKnownLevel(BuildContext context, {String? title}) {
  return showModalBottomSheet<KnownLevel>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title ?? 'À quel point le connais-tu ?', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Cela fixe la première date de révision.', style: Theme.of(ctx).textTheme.bodyMedium),
          const SizedBox(height: 12),
          for (final (l, d) in [
            (KnownLevel.fragile, 'Je butte encore : à revoir dans les tout prochains jours'),
            (KnownLevel.moyen, 'Je le sais avec quelques hésitations'),
            (KnownLevel.bien, 'Je le récite sans problème'),
          ])
            Card(
              child: ListTile(
                title: Text(l.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(d),
                onTap: () => Navigator.pop(ctx, l),
              ),
            ),
        ]),
      ),
    ),
  );
}

/// Récupère le texte d'une page (avec indicateur) ; null + message en cas d'erreur.
Future<ParsedPoem?> loadParsed(BuildContext context, String page) async {
  final wiki = context.read<AppState>().wiki;
  final cached = wiki.cached(page);
  if (cached != null) return cached;
  final messenger = ScaffoldMessenger.of(context);
  try {
    return await wiki.fetchPoem(page);
  } on WikisourceException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  }
}

/// Ajout rapide : 1 tap = « à apprendre » ; 2e tap possible = « je le connais déjà ».
Future<void> quickAdd(BuildContext context, {required String page, ParsedPoem? parsed}) async {
  final st = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final p = parsed ?? await loadParsed(context, page);
  if (p == null) return;
  if (st.has(p.page)) {
    messenger.showSnackBar(const SnackBar(content: Text('Ce poème est déjà dans ta liste.')));
    return;
  }
  st.addQueued(p);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text('« ${p.title} » ajouté à apprendre'),
    duration: const Duration(seconds: 6),
    action: SnackBarAction(
      label: 'Déjà connu ?',
      onPressed: () async {
        final lvl = await pickKnownLevel(navigatorKey.currentContext!);
        if (lvl != null) {
          st.markKnown(p.page, lvl);
          messenger.showSnackBar(SnackBar(content: Text('« ${p.title} » marqué comme déjà connu (${lvl.label.toLowerCase()})')));
        }
      },
    ),
  ));
}

final navigatorKey = GlobalKey<NavigatorState>();

/// Marque un poème « à apprendre » comme appris : planifie J+1, J+3, J+7… et met tout à jour.
void markLearnedWithFeedback(BuildContext context, String id) {
  final st = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  st.markLearned(id);
  final d = st.poem(id)?.nextDue;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(content: Text(d == null ? 'Poème marqué comme appris.' : 'Bravo ! Première révision ${relatif(d, st.today)}, puis à J+3, J+7, J+14…')));
}

/// Bouton bien visible sur les poèmes « à apprendre ».
class LearnedButton extends StatelessWidget {
  final PoemEntry poem;
  final bool compact;
  const LearnedButton({super.key, required this.poem, this.compact = false});
  @override
  Widget build(BuildContext context) {
    if (poem.inChunks) {
      // Apprentissage par morceaux en cours : on ouvre la fiche pour continuer morceau par morceau,
      // sans risquer de marquer tout le poème comme appris d'un seul appui.
      return FilledButton.icon(
        icon: const Icon(Icons.view_agenda_outlined),
        label: const Text('Continuer les morceaux'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(id: poem.id))),
      );
    }
    return FilledButton.icon(
      icon: const Icon(Icons.check),
      label: Text(compact ? "J'ai appris ce poème" : "J'ai appris ce poème : planifier les révisions"),
      onPressed: () => markLearnedWithFeedback(context, poem.id),
    );
  }
}

String nextDueLabel(PoemEntry p, DateTime today) {
  if (p.nextDue == null) return '';
  final n = daysBetween(today, p.nextDue!);
  if (n < 0) return 'en retard (${-n} j)';
  if (n == 0) return "aujourd'hui";
  if (n == 1) return 'demain';
  return 'dans $n j';
}

/// Bouton de note d'une récitation (Raté, Difficile, Bien, Parfait), après « Voir le texte »
/// ou sur le résultat de la vérification vocale.
class RatingButton extends StatelessWidget {
  final Rating rating;
  final String caption;
  final VoidCallback onTap;
  const RatingButton({super.key, required this.rating, required this.caption, required this.onTap});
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

/// Barre de recherche visible pour ajouter un nouveau poème : un appui ouvre l'écran
/// « Ajouter un poème », curseur dans la recherche, sans passer par un petit bouton.
class AddPoemSearchBar extends StatelessWidget {
  const AddPoemSearchBar({super.key});
  @override
  Widget build(BuildContext context) {
    return TextField(
      readOnly: true,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddScreen(autofocus: true))),
      style: Theme.of(context).textTheme.titleMedium,
      decoration: const InputDecoration(
        hintText: 'Chercher un poème à ajouter…',
        prefixIcon: Icon(Icons.search, size: 28),
        contentPadding: EdgeInsets.symmetric(vertical: 16),
      ),
    );
  }
}

/// Tuile d'une récitation à faire : poème entier, ou morceau (« Morceau 2/4 »).
class ReviewItemTile extends StatelessWidget {
  final ReviewItem item;
  final String? trailingText;
  final VoidCallback? onTap;
  const ReviewItemTile({super.key, required this.item, this.trailingText, this.onTap});
  @override
  Widget build(BuildContext context) {
    if (!item.isChunk) return MyPoemTile(poem: item.poem, trailingText: trailingText, onTap: onTap);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final p = item.poem;
    final sub = [item.chunkLabel, if (p.poet.isNotEmpty) p.poet].join(' · ');
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap ?? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChunkScreen(id: p.id, index: item.chunk!))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(sub, style: t.bodyMedium?.copyWith(color: cs.primary), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Text('${p.chunkVerseCount(item.chunk!)} vers · apprentissage par morceaux', style: t.bodySmall?.copyWith(color: cs.secondary)),
              ]),
            ),
            if (trailingText != null) ...[const SizedBox(width: 12), Text(trailingText!, style: t.bodyMedium, textAlign: TextAlign.right)],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: cs.outline),
          ]),
        ),
      ),
    );
  }
}

/// Libellé de la prochaine révision d'une date.
String dueLabelFor(DateTime? nextDue, DateTime today) {
  if (nextDue == null) return '';
  final n = daysBetween(today, nextDue);
  if (n < 0) return 'en retard (${-n} j)';
  if (n == 0) return "aujourd'hui";
  if (n == 1) return 'demain';
  return 'dans $n j';
}
