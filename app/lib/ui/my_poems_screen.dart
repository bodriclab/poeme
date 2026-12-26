import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/poem.dart';
import '../services/wikisource.dart';
import '../state/app_state.dart';
import 'widgets.dart';

class MyPoemsScreen extends StatefulWidget {
  const MyPoemsScreen({super.key});
  @override
  State<MyPoemsScreen> createState() => _MyPoemsScreenState();
}

class _MyPoemsScreenState extends State<MyPoemsScreen> {
  String view = 'all'; // all | poet | collection
  PoemStatus? status;
  String filter = '';

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    var list = st.all.where((p) => status == null || p.status == status).where((p) {
      if (filter.isEmpty) return true;
      final h = foldKey('${p.title} ${p.poet} ${p.collection}');
      return foldKey(filter).split(' ').every(h.contains);
    }).toList();
    list.sort((a, b) {
      final o = a.status.index.compareTo(b.status.index);
      if (view == 'all' && o != 0) return o;
      return foldKey(a.title).compareTo(foldKey(b.title));
    });

    Widget body;
    if (st.all.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.menu_book_outlined, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text("Ta liste est vide.\nAjoute un poème depuis l'onglet « Ajouter ».", textAlign: TextAlign.center, style: t.titleMedium),
          ]),
        ),
      );
    } else if (view == 'all') {
      body = ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        for (final p in list) Padding(padding: const EdgeInsets.only(bottom: 8), child: MyPoemTile(poem: p, trailingText: p.isActive ? nextDueLabel(p, st.today) : null)),
      ]);
    } else {
      final groups = <String, List<PoemEntry>>{};
      for (final p in list) {
        final key = view == 'poet' ? (p.poet.isEmpty ? 'Poète inconnu' : p.poet) : (p.collection.isEmpty ? 'Sans recueil' : p.collection);
        groups.putIfAbsent(key, () => []).add(p);
      }
      final keys = groups.keys.toList()..sort((a, b) => foldKey(a).compareTo(foldKey(b)));
      body = ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        for (final k in keys)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  initiallyExpanded: keys.length <= 3,
                  title: Text(k, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      view == 'collection'
                          ? '${groups[k]!.first.poet} · ${groups[k]!.length} poème${groups[k]!.length > 1 ? 's' : ''}'
                          : '${groups[k]!.length} poème${groups[k]!.length > 1 ? 's' : ''}'),
                  childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  children: [for (final p in groups[k]!) Padding(padding: const EdgeInsets.only(bottom: 6), child: MyPoemTile(poem: p))],
                ),
              ),
            ),
          ),
      ]);
    }

    return Scaffold(
      appBar: AppBar(title: Text('Mes poèmes (${st.all.length})')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: const AddPoemSearchBar(),
        ),
        if (st.all.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(onChanged: (v) => setState(() => filter = v.trim()), decoration: const InputDecoration(hintText: 'Filtrer ma liste…', prefixIcon: Icon(Icons.search))),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: 'all', label: Text('Tous')), ButtonSegment(value: 'poet', label: Text('Par poète')), ButtonSegment(value: 'collection', label: Text('Par recueil'))],
              selected: {view},
              onSelectionChanged: (s) => setState(() => view = s.first),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              for (final (label, s) in <(String, PoemStatus?)>[('Tous', null), ('Appris', PoemStatus.learned), ('Déjà connus', PoemStatus.known), ('À apprendre', PoemStatus.queued)])
                Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(label), selected: status == s, onSelected: (_) => setState(() => status = s))),
            ]),
          ),
        ],
        Expanded(child: body),
      ]),
    );
  }
}
