import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/catalog.dart';
import '../services/poem_parser.dart';
import '../services/wikisource.dart';
import '../state/app_state.dart';
import 'import_screen.dart';
import 'poem_screen.dart';
import 'suggestions_section.dart';
import 'widgets.dart';

class PickItem {
  final String page;
  final String title;
  final String poet;
  ParsedPoem? parsed;
  PickItem(this.page, this.title, this.poet, [this.parsed]);
}

/// Sélection multiple (import de poèmes déjà connus).
class PickerController extends ChangeNotifier {
  final Map<String, PickItem> selected = {};
  bool has(String page) => selected.containsKey(page);
  void toggle(PickItem i) {
    if (selected.remove(i.page) == null) selected[i.page] = i;
    notifyListeners();
  }

  void clear() {
    selected.clear();
    notifyListeners();
  }
}

class AddScreen extends StatelessWidget {
  /// Place le curseur dans la barre de recherche (ouverture depuis un autre écran).
  final bool autofocus;
  const AddScreen({super.key, this.autofocus = false});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ajouter un poème')),
        body: SearchBrowse(autofocus: autofocus),
      );
}

/// Barre de recherche unique (titre, poète ou recueil) + parcours par poète.
class SearchBrowse extends StatefulWidget {
  final PickerController? picker;
  final bool autofocus;
  const SearchBrowse({super.key, this.picker, this.autofocus = false});
  @override
  State<SearchBrowse> createState() => _SearchBrowseState();
}

class _SearchBrowseState extends State<SearchBrowse> {
  final ctrl = TextEditingController();
  Timer? _debounce;
  int _req = 0;
  String query = '';
  List<ParsedPoem> remote = [];
  bool loading = false;
  String? error;
  bool moreLoading = false;
  bool canLoadMore = false;

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    setState(() => query = v.trim());
    _debounce?.cancel();
    if (query.length < 2) {
      setState(() {
        remote = [];
        loading = false;
        error = null;
      });
      return;
    }
    setState(() => loading = true);
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(query));
  }

  Future<void> _search(String q, {bool more = false}) async {
    final id = ++_req;
    final wiki = context.read<AppState>().wiki;
    if (more) setState(() => moreLoading = true);
    try {
      final r = await wiki.searchPoems(q, offset: more ? remote.length + 8 : 0, limit: 12);
      if (id != _req || !mounted) return;
      setState(() {
        remote = more ? [...remote, ...r.where((p) => !remote.any((x) => x.page == p.page))] : r;
        loading = false;
        moreLoading = false;
        error = null;
        canLoadMore = r.length >= 4;
      });
    } on WikisourceException catch (e) {
      if (id != _req || !mounted) return;
      setState(() {
        loading = false;
        moreLoading = false;
        error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final picker = widget.picker;
    final local = st.catalog.search(query);
    final searching = query.length >= 2;
    final localPages = local.poems.map((p) => p.page).toSet();

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextField(
          controller: ctrl,
          autofocus: widget.autofocus,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          style: t.titleMedium,
          decoration: InputDecoration(
            hintText: 'Titre, poète ou recueil…',
            prefixIcon: const Icon(Icons.search, size: 28),
            suffixIcon: query.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () { ctrl.clear(); _onChanged(''); }),
            contentPadding: const EdgeInsets.symmetric(vertical: 18),
          ),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 90), children: [
          if (!searching) ...[
            if (picker == null) const SuggestionsSection(title: 'Suggestions pour toi'),
            if (picker == null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.playlist_add_check),
                  label: const Text('Importer des poèmes que je connais déjà'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
                ),
              ),
            SectionTitle(picker == null ? 'Parcourir par poète' : 'Choisis un poète'),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final p in [...st.catalog.poets.where(st.catalog.isTop), ...st.catalog.poets.where((p) => !st.catalog.isTop(p))])
                ActionChip(
                  label: Text(p.name),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoetScreen(poet: p, picker: picker))),
                ),
            ]),
          ] else ...[
            for (final p in local.poets)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${p.dates} · ${p.collections.length} recueil${p.collections.length > 1 ? 's' : ''}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoetScreen(poet: p, picker: picker))),
                ),
              ),
            for (final c in local.collections)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.collections_bookmark_outlined),
                  title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('Recueil · ${c.poet.name}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionScreen(collection: c, picker: picker))),
                ),
              ),
            for (final p in local.poems.take(12))
              PoemResultTile(page: p.page, title: p.title, poet: p.poet.name, picker: picker, parsed: st.wiki.cached(p.page)),
            SectionTitle('Sur Wikisource', trailing: loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null),
            if (error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(error!, style: t.bodyLarge?.copyWith(color: cs.error)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(icon: const Icon(Icons.refresh), label: const Text('Réessayer'), onPressed: () {
                      setState(() {
                        loading = true;
                        error = null;
                      });
                      _search(query);
                    }),
                  ]),
                ),
              )
            else if (!loading && remote.isEmpty && local.poems.isEmpty && local.poets.isEmpty && local.collections.isEmpty)
              Padding(padding: const EdgeInsets.all(8), child: Text('Aucun poème trouvé. Essaie avec le nom du poète ou un vers.', style: t.bodyLarge)),
            for (final p in remote.where((p) => !localPages.contains(p.page)))
              PoemResultTile(page: p.page, title: p.title, poet: p.poet, collection: p.collection, parsed: p, picker: picker),
            if (canLoadMore && remote.isNotEmpty)
              Center(
                child: TextButton(
                  onPressed: moreLoading ? null : () => _search(query, more: true),
                  child: moreLoading ? const CircularProgressIndicator() : const Text('Plus de résultats'),
                ),
              ),
          ],
        ]),
      ),
    ]);
  }
}

/// Un poème dans une liste de résultats : 1 tap sur « + » = ajouté ; tap sur la ligne = aperçu.
class PoemResultTile extends StatelessWidget {
  final String page;
  final String title;
  final String poet;
  final String? collection;
  final ParsedPoem? parsed;
  final PickerController? picker;
  const PoemResultTile({super.key, required this.page, required this.title, required this.poet, this.collection, this.parsed, this.picker});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final p = parsed ?? st.wiki.cached(page);
    final sub = [if (poet.isNotEmpty) poet, if ((collection ?? p?.collection ?? '').isNotEmpty) (collection ?? p!.collection), if (p != null) '${p.verses} vers'].join(' · ');
    final inList = st.has(page);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            if (picker != null) {
              picker!.toggle(PickItem(page, title, poet, p));
              return;
            }
            if (inList) {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(id: page)));
              return;
            }
            final parsedNow = await loadParsed(context, page);
            if (parsedNow != null && context.mounted) {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => PoemScreen(preview: parsedNow)));
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (sub.isNotEmpty) Text(sub, style: t.bodyMedium?.copyWith(color: cs.secondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
              if (picker != null)
                ListenableBuilder(
                  listenable: picker!,
                  builder: (_, _) => Checkbox(value: picker!.has(page) || inList, onChanged: inList ? null : (_) => picker!.toggle(PickItem(page, title, poet, p))),
                )
              else if (inList)
                Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.check_circle, color: cs.primary))
              else
                IconButton.filled(
                  tooltip: 'Ajouter à apprendre',
                  icon: const Icon(Icons.add),
                  onPressed: () => quickAdd(context, page: page, parsed: p),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class PoetScreen extends StatefulWidget {
  final CatalogPoet poet;
  final PickerController? picker;
  const PoetScreen({super.key, required this.poet, this.picker});
  @override
  State<PoetScreen> createState() => _PoetScreenState();
}

class _PoetScreenState extends State<PoetScreen> {
  List<ParsedPoem>? results;
  bool loading = false;
  String? error;

  Future<void> _search(String q) async {
    if (q.trim().length < 2) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await context.read<AppState>().wiki.searchPoems('${widget.poet.name} $q');
      if (mounted) setState(() => results = r);
    } on WikisourceException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.poet;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(p.name)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 90), children: [
        Text(p.dates, style: t.titleMedium?.copyWith(color: cs.secondary)),
        const SizedBox(height: 10),
        TextField(
          onSubmitted: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: "Chercher dans l'œuvre de ${p.name.split(' ').last}…", prefixIcon: const Icon(Icons.search)),
        ),
        if (loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        if (error != null) Padding(padding: const EdgeInsets.all(8), child: Text(error!, style: TextStyle(color: cs.error))),
        if (results != null) ...[
          const SectionTitle('Résultats'),
          if (results!.isEmpty) const Text('Aucun résultat.'),
          for (final r in results!) PoemResultTile(page: r.page, title: r.title, poet: r.poet, collection: r.collection, parsed: r, picker: widget.picker),
        ],
        if (p.popular.isNotEmpty) ...[
          const SectionTitle('Poèmes célèbres'),
          for (final x in p.popular) PoemResultTile(page: x.page, title: x.title, poet: p.name, picker: widget.picker),
        ],
        if (p.collections.isNotEmpty) ...[
          const SectionTitle('Recueils'),
          for (final c in p.collections)
            Card(
              child: ListTile(
                leading: const Icon(Icons.collections_bookmark_outlined),
                title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionScreen(collection: c, picker: widget.picker))),
              ),
            ),
        ],
      ]),
    );
  }
}

class CollectionScreen extends StatefulWidget {
  final CatalogCollection collection;
  final PickerController? picker;
  const CollectionScreen({super.key, required this.collection, this.picker});
  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  List<CollectionItem>? items;
  String? error;
  String filter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      error = null;
      items = null;
    });
    try {
      final r = await context.read<AppState>().wiki.listCollection(widget.collection.prefix);
      if (mounted) setState(() => items = r);
    } on WikisourceException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.collection;
    final shown = (items ?? []).where((i) => filter.isEmpty || foldKey(i.label).contains(foldKey(filter))).toList();
    return Scaffold(
      appBar: AppBar(title: Text(c.title)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => filter = v.trim()),
            decoration: const InputDecoration(hintText: 'Filtrer les poèmes du recueil…', prefixIcon: Icon(Icons.filter_list)),
          ),
        ),
        Expanded(
          child: error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(error!), const SizedBox(height: 8), OutlinedButton(onPressed: _load, child: const Text('Réessayer'))]))
              : items == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => PoemResultTile(page: shown[i].page, title: shown[i].label, poet: c.poet.name, picker: widget.picker),
                    ),
        ),
      ]),
    );
  }
}
