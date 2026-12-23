import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../state/app_state.dart';
import 'calendar_screen.dart';
import 'poem_screen.dart';
import 'recite_screen.dart';
import 'settings_screen.dart';
import 'suggestions_section.dart';
import 'update_dialog.dart';
import 'widgets.dart';

class TodayScreen extends StatelessWidget {
  final VoidCallback onGoToAdd;
  const TodayScreen({super.key, required this.onGoToAdd});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final due = st.dueToday;
    final up = st.upcoming.take(5).toList();
    final queued = st.queued;
    final showSuggestions = st.newPoemDue || queued.isEmpty && st.active.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Poème'),
        actions: [
          IconButton(tooltip: 'Réglages et serveur', icon: const Icon(Icons.settings_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()))),
          IconButton(tooltip: 'Calendrier', icon: const Icon(Icons.calendar_month_outlined), onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CalendarScreen()))),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        if (st.availableUpdate != null) _UpdateBanner(),
        Text(dateLongue(st.today)[0].toUpperCase() + dateLongue(st.today).substring(1), style: t.titleMedium?.copyWith(color: cs.secondary)),
        const SizedBox(height: 10),
        const _ScoreCard(),
        SectionTitle(due.isEmpty ? "À réciter aujourd'hui" : "À réciter aujourd'hui (${due.length})"),
        if (due.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                Icon(Icons.check_circle_outline, color: cs.primary, size: 30),
                const SizedBox(width: 12),
                Expanded(child: Text(st.active.isEmpty ? "Aucun poème pour l'instant. Choisis-en un ci-dessous !" : "Rien à réciter aujourd'hui. Profite !", style: t.titleMedium)),
              ]),
            ),
          )
        else
          for (final p in due)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MyPoemTile(
                poem: p,
                trailingText: nextDueLabel(p, st.today),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReciteScreen(id: p.id))),
              ),
            ),
        SectionTitle(st.newPoemDue ? "C'est le moment d'un nouveau poème" : 'Nouveau poème'),
        if (!st.newPoemDue)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text('Prochain nouveau poème ${relatif(addDays(st.lastLearnedOn!, st.settings.newPoemEveryDays), st.today)}.', style: t.bodyLarge),
          ),
        if (queued.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 6), child: Text('Dans ta liste « à apprendre » :', style: t.bodyLarge)),
          for (final p in queued)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MyPoemTile(poem: p, trailingText: '${p.verses} vers', onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(id: p.id)))),
                const SizedBox(height: 6),
                LearnedButton(poem: p, compact: true),
              ]),
            ),
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text("Lis le poème, puis appuie sur « J'ai appris ce poème » : les révisions (demain, J+3, J+7…) apparaissent alors ici et dans le calendrier.", style: t.bodyMedium?.copyWith(color: cs.secondary))),
        ],
        if (showSuggestions) const SuggestionsSection(title: 'Trois poèmes au choix'),
        if (!showSuggestions)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: onGoToAdd, icon: const Icon(Icons.add), label: const Text('Chercher ou choisir un poème')),
          ),
        if (up.isNotEmpty) ...[
          SectionTitle('À venir', trailing: TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CalendarScreen())), child: const Text('Calendrier'))),
          for (final p in up)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MyPoemTile(poem: p, trailingText: relatif(p.nextDue!, st.today)),
            ),
        ],
      ]),
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard();
  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final s = st.score;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.primary.withValues(alpha: 0.08),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Score mémoire'),
            content: Text(
              "Le score additionne, pour chaque poème appris ou déjà connu, son nombre de vers multiplié par sa solidité de mémorisation (de 30 % juste après l'apprentissage à 100 % quand il est bien installé ; elle baisse si une révision est en retard).\n\n"
              "Tu as ${s.verses} vers et ${s.words} mots dans ${s.poems} poèmes ; environ ${s.weightedWords.round()} mots sont solidement mémorisés.",
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${s.score.round()}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, color: cs.primary, height: 1)),
              const SizedBox(width: 8),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('points de mémoire', style: t.titleMedium)),
              const Spacer(),
              Icon(Icons.info_outline, color: cs.outline, size: 20),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _Stat(icon: Icons.menu_book_outlined, text: '${s.poems} poème${s.poems > 1 ? 's' : ''}'),
              const SizedBox(width: 18),
              _Stat(icon: Icons.format_align_left, text: '${s.verses} vers'),
              const SizedBox(width: 18),
              _Stat(icon: Icons.local_fire_department_outlined, text: '${st.streak} j de suite'),
            ]),
            if (st.queued.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('+ ${st.queued.length} poème${st.queued.length > 1 ? 's' : ''} à apprendre (comptés quand tu les marques appris)', style: t.bodyMedium?.copyWith(color: cs.secondary)),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Stat({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.secondary),
        const SizedBox(width: 4),
        Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ]);
}

class _UpdateBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final u = st.availableUpdate!;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: cs.primary,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(children: [
            Icon(Icons.system_update, color: cs.onPrimary),
            const SizedBox(width: 12),
            Expanded(child: Text('Nouvelle version ${u.version} disponible', style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.w700, fontSize: 18))),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: cs.onPrimary, backgroundColor: cs.onPrimary.withValues(alpha: 0.18)),
              onPressed: () => showUpdateDialog(context),
              child: const Text('Mettre à jour'),
            ),
          ]),
        ),
      ),
    );
  }
}
