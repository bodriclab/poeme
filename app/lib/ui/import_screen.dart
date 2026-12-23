import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/scheduler.dart';
import '../services/wikisource.dart';
import '../state/app_state.dart';
import 'add_screen.dart';

/// Ajoute d'un coup tous les poèmes déjà connus : recherche, sélection multiple, puis niveau de chacun.
class ImportScreen extends StatefulWidget {
  /// Appelé après l'import (onboarding).
  final VoidCallback? onDone;
  const ImportScreen({super.key, this.onDone});
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final picker = PickerController();

  @override
  void dispose() {
    picker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Poèmes que je connais déjà')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text("Cherche tes poèmes (titre, poète, recueil) et coche tous ceux que tu sais déjà. Sur l'écran suivant, tu indiqueras à quel point tu connais chacun. Tu pourras aussi changer ce niveau plus tard depuis la fiche du poème.", style: Theme.of(context).textTheme.bodyLarge),
        ),
        Expanded(child: SearchBrowse(picker: picker)),
      ]),
      bottomNavigationBar: ListenableBuilder(
        listenable: picker,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton(
              onPressed: picker.selected.isEmpty
                  ? null
                  : () async {
                      final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ImportLevelsScreen(items: picker.selected.values.toList())));
                      if (done == true && context.mounted) {
                        if (widget.onDone != null) {
                          widget.onDone!();
                        } else {
                          Navigator.of(context).pop();
                        }
                      }
                    },
              child: Text(picker.selected.isEmpty ? 'Coche des poèmes pour continuer' : 'Continuer avec ${picker.selected.length} poème${picker.selected.length > 1 ? 's' : ''}'),
            ),
          ),
        ),
      ),
    );
  }
}

class ImportLevelsScreen extends StatefulWidget {
  final List<PickItem> items;
  const ImportLevelsScreen({super.key, required this.items});
  @override
  State<ImportLevelsScreen> createState() => _ImportLevelsScreenState();
}

class _ImportLevelsScreenState extends State<ImportLevelsScreen> {
  late final Map<String, KnownLevel> levels = {for (final i in widget.items) i.page: KnownLevel.moyen};
  bool busy = false;
  double progress = 0;
  String? error;

  void _all(KnownLevel l) => setState(() {
        for (final k in levels.keys.toList()) {
          levels[k] = l;
        }
      });

  Future<void> _import() async {
    final st = context.read<AppState>();
    setState(() {
      busy = true;
      progress = 0;
      error = null;
    });
    final out = <ImportItem>[];
    var done = 0;
    try {
      for (final it in widget.items) {
        final p = it.parsed ?? await st.wiki.fetchPoem(it.page);
        out.add(ImportItem(p, levels[it.page]!));
        done++;
        if (mounted) setState(() => progress = done / widget.items.length);
      }
    } on WikisourceException catch (e) {
      setState(() {
        busy = false;
        error = '${e.message} Réessaie (les poèmes déjà chargés sont conservés en mémoire).';
      });
      return;
    }
    final n = st.importKnown(out);
    final dues = st.active.where((p) => p.status.name == 'known').map((p) => p.nextDue!).toList()..sort();
    if (!mounted) return;
    final nav = Navigator.of(context);
    ScaffoldMessenger.of(nav.context).showSnackBar(SnackBar(
        content: Text(n == 0 ? 'Ces poèmes étaient déjà dans ta liste.' : '$n poème${n > 1 ? 's' : ''} ajouté${n > 1 ? 's' : ''} : révisions étalées pour ne pas tomber le même jour.'),
        duration: const Duration(seconds: 5)));
    dues.length; // (réservé : résumé des dates)
    nav.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('À quel point les connais-tu ?')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Text("Cela fixe la première date de révision : fragile = dans les prochains jours, moyen = sous une à deux semaines, bien su = dans un mois environ. Les dates sont ensuite étalées.", style: t.bodyLarge),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          const Padding(padding: EdgeInsets.only(top: 10), child: Text('Tout mettre en :')),
          for (final l in KnownLevel.values) ActionChip(label: Text(l.label), onPressed: busy ? null : () => _all(l)),
        ]),
        const SizedBox(height: 8),
        for (final it in widget.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  if (it.poet.isNotEmpty) Text(it.poet, style: t.bodyMedium?.copyWith(color: cs.secondary)),
                  const SizedBox(height: 8),
                  SegmentedButton<KnownLevel>(
                    showSelectedIcon: false,
                    segments: [for (final l in KnownLevel.values) ButtonSegment(value: l, label: Text(l.label))],
                    selected: {levels[it.page]!},
                    onSelectionChanged: busy ? null : (s) => setState(() => levels[it.page] = s.first),
                  ),
                ]),
              ),
            ),
          ),
        if (error != null) Text(error!, style: TextStyle(color: cs.error)),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: busy
              ? Column(mainAxisSize: MainAxisSize.min, children: [LinearProgressIndicator(value: progress), const SizedBox(height: 6), const Text('Chargement des poèmes…')])
              : FilledButton(onPressed: _import, child: Text(error != null ? 'Réessayer' : 'Importer ${widget.items.length} poème${widget.items.length > 1 ? 's' : ''}')),
        ),
      ),
    );
  }
}
