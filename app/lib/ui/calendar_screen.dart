import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../state/app_state.dart';
import 'poem_screen.dart';
import 'recite_screen.dart';
import 'widgets.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime month;
  DateTime? selected;

  @override
  void initState() {
    super.initState();
    final t = context.read<AppState>().today;
    month = DateTime(t.year, t.month);
    selected = t;
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final first = month;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final offset = first.weekday - 1; // lundi = 0
    final cells = <DateTime?>[for (var i = 0; i < offset; i++) null, for (var d = 1; d <= daysInMonth; d++) DateTime(month.year, month.month, d)];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final dayList = selected == null ? [] : st.dueOn(selected!);

    return Scaffold(
      appBar: AppBar(title: const Text('Calendrier des révisions')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Center(child: Text('${moisFr(month.month)} ${month.year}'.replaceFirstMapped(RegExp(r'^.'), (m) => m[0]!.toUpperCase()), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)))),
          IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
        ]),
        Row(children: [for (final d in ['L', 'M', 'M', 'J', 'V', 'S', 'D']) Expanded(child: Center(child: Text(d, style: t.bodyMedium?.copyWith(color: cs.secondary))))]),
        const SizedBox(height: 6),
        for (var w = 0; w < cells.length ~/ 7; w++)
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: _Cell(day: cells[w * 7 + i], selected: selected, today: st.today, onTap: (d) => setState(() => selected = d))),
          ]),
        const SizedBox(height: 10),
        if (selected != null) ...[
          SectionTitle(dateLongue(selected!)[0].toUpperCase() + dateLongue(selected!).substring(1)),
          if (dayList.isEmpty) Text(st.queued.isEmpty ? 'Aucune récitation prévue.' : 'Aucune récitation prévue. Marque le poème comme appris pour planifier les révisions.', style: t.bodyLarge),
          for (final p in dayList)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MyPoemTile(
                poem: p,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => selected == st.today ? ReciteScreen(id: p.id) : PoemScreen(id: p.id))),
              ),
            ),
        ],
        if (st.queued.isNotEmpty) ...[
          const SectionTitle('À apprendre'),
          Text("Ces poèmes n'ont pas encore de révisions. Marque-les comme appris pour planifier les récitations (J+1, J+3, J+7, J+14, J+30, J+60) : elles apparaîtront ici tout de suite.", style: t.bodyLarge),
          const SizedBox(height: 8),
          for (final p in st.queued)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MyPoemTile(poem: p, trailingText: '${p.verses} vers'),
                const SizedBox(height: 6),
                LearnedButton(poem: p, compact: true),
              ]),
            ),
        ],
      ]),
    );
  }
}

class _Cell extends StatelessWidget {
  final DateTime? day;
  final DateTime? selected;
  final DateTime today;
  final void Function(DateTime) onTap;
  const _Cell({required this.day, required this.selected, required this.today, required this.onTap});
  @override
  Widget build(BuildContext context) {
    if (day == null) return const SizedBox(height: 52);
    final st = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final n = day!.isBefore(today) ? 0 : st.dueOn(day!).length;
    final isSel = selected == day;
    final isToday = day == today;
    return GestureDetector(
      onTap: () => onTap(day!),
      child: Container(
        height: 52,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isSel ? cs.primary.withValues(alpha: 0.18) : n > 0 ? cs.primary.withValues(alpha: 0.06) : null,
          borderRadius: BorderRadius.circular(10),
          border: isToday ? Border.all(color: cs.primary, width: 1.5) : null,
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${day!.day}', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: isToday ? FontWeight.w800 : FontWeight.w500)),
          if (n > 0)
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(8)),
              child: Text('$n', style: TextStyle(color: cs.onPrimary, fontSize: 12, fontWeight: FontWeight.w700)),
            )
          else
            const SizedBox(height: 16),
        ]),
      ),
    );
  }
}
