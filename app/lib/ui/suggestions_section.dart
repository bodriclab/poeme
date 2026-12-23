import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/poem_parser.dart';
import '../state/app_state.dart';
import 'poem_screen.dart';
import 'widgets.dart';

/// 3 poèmes au choix : grands classiques d'abord, époques variées.
class SuggestionsSection extends StatefulWidget {
  final String title;
  const SuggestionsSection({super.key, this.title = 'Trois poèmes au choix'});
  @override
  State<SuggestionsSection> createState() => _SuggestionsSectionState();
}

class _SuggestionsSectionState extends State<SuggestionsSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final st = context.read<AppState>();
      if (st.suggestionCards.isEmpty && !st.suggestionsLoading) st.loadSuggestions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(widget.title),
      if (st.suggestionsLoading && st.suggestionCards.isEmpty)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (st.suggestionCards.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(st.suggestionsError ?? 'Aucune suggestion pour le moment.', style: t.bodyLarge),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => st.loadSuggestions(), child: const Text('Réessayer')),
            ]),
          ),
        )
      else ...[
        for (final p in st.suggestionCards) Padding(padding: const EdgeInsets.only(bottom: 10), child: SuggestionCard(poem: p)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: st.suggestionsLoading ? null : () => st.loadSuggestions(more: true),
            icon: st.suggestionsLoading
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
            label: const Text('Autres suggestions'),
          ),
        ),
      ],
    ]);
  }
}

class SuggestionCard extends StatelessWidget {
  final ParsedPoem poem;
  const SuggestionCard({super.key, required this.poem});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final st = context.watch<AppState>();
    final friends = st.friendsForPoem(poem.page);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(preview: poem))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(poem.title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
            const SizedBox(height: 4),
            Text(poem.poet, style: t.titleSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w700)),
            if (poem.collection.isNotEmpty) Text(poem.collection, style: t.bodyMedium?.copyWith(color: cs.secondary, fontStyle: FontStyle.italic)),
            const SizedBox(height: 8),
            if (friends.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.group_outlined, size: 18, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(child: Text(AppState.friendsPoemSentence(friends), style: t.bodyMedium?.copyWith(color: cs.primary, fontStyle: FontStyle.italic))),
                ]),
              ),
            Text('« ${poem.firstLine} »', style: t.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            Row(children: [
              Chip(label: Text('${poem.verses} vers'), visualDensity: VisualDensity.compact),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 18)),
                onPressed: () {
                  final e = st.addQueued(poem);
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(id: e.id)));
                },
                child: const Text('Apprendre celui-ci'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
