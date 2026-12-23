import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'connect_form.dart';
import 'import_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final page = PageController();
  int index = 0;
  bool imported = false;

  void _next() {
    page.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _finish() {
    context.read<AppState>().updateSettings((s) => s.onboarded = true);
  }

  String two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final s = st.settings;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget wrap(List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 24), children: children);

    final pages = <Widget>[
      wrap([
        const SizedBox(height: 40),
        Icon(Icons.menu_book, size: 64, color: cs.primary),
        const SizedBox(height: 16),
        Text('Poème', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Text("Apprends les grands poèmes de la langue française, et garde-les pour toujours.", style: t.titleLarge),
        const SizedBox(height: 20),
        for (final x in [
          'Un nouveau poème chaque semaine (réglable).',
          "Des rappels espacés : le lendemain, 3 jours après, une semaine après, puis de plus en plus tard.",
          "Un seul poème à réciter par jour environ : les révisions sont étalées.",
          'Fonctionne hors ligne ; le serveur des amis est facultatif.',
        ])
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.check, color: cs.primary), const SizedBox(width: 10), Expanded(child: Text(x, style: t.bodyLarge))])),
      ]),
      wrap([
        Text('Ton rythme', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 18),
        Card(
          child: ListTile(
            leading: const Icon(Icons.alarm),
            title: const Text('Rappel du matin'),
            subtitle: const Text('Heure de la notification quotidienne'),
            trailing: Text('${two(s.reminderHour)}:${two(s.reminderMinute)}', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: cs.primary)),
            onTap: () async {
              final r = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.reminderHour, minute: s.reminderMinute));
              if (r != null) st.updateSettings((x) { x.reminderHour = r.hour; x.reminderMinute = r.minute; });
            },
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Un nouveau poème tous les ${s.newPoemEveryDays} jours', style: t.titleMedium),
              Slider(value: s.newPoemEveryDays.toDouble(), min: 1, max: 30, divisions: 29, label: '${s.newPoemEveryDays}', onChanged: (v) => st.updateSettings((x) => x.newPoemEveryDays = v.round())),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.notifications_active_outlined),
          label: const Text('Autoriser les notifications'),
          onPressed: () async {
            var ok = false;
            try {
              ok = await st.notifier?.requestPermission() ?? false;
            } catch (_) {}
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Notifications activées ✓' : 'Notifications non autorisées. Tu pourras les activer plus tard dans les réglages Android.')));
          },
        ),
      ]),
      wrap([
        Text('Tes poèmes déjà connus', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Text("Tu connais déjà des poèmes par cœur ? Ajoute-les tous d'un coup, avec leur niveau (fragile, moyen, bien su) : l'appli planifie des révisions étalées pour ne pas les perdre.", style: t.bodyLarge),
        const SizedBox(height: 20),
        FilledButton.icon(
          icon: const Icon(Icons.playlist_add_check),
          label: Text(imported ? 'Ajouter d\'autres poèmes' : 'Ajouter mes poèmes connus'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ImportScreen(onDone: () { Navigator.of(context).pop(); setState(() => imported = true); }))),
        ),
        if (imported) Padding(padding: const EdgeInsets.only(top: 14), child: Row(children: [Icon(Icons.check_circle, color: cs.primary), const SizedBox(width: 8), Text('${st.all.length} poème${st.all.length > 1 ? 's' : ''} dans ta liste', style: t.titleMedium)])),
      ]),
      wrap([
        Text('Entre amis (facultatif)', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Text("Si un ami héberge un serveur Poème, rejoins-le avec son adresse et un code d'invitation. Tu pourras aussi le faire plus tard dans l'onglet Amis.", style: t.bodyLarge),
        const SizedBox(height: 16),
        if (st.social == null) ConnectForm(onConnected: _finish) else Row(children: [Icon(Icons.check_circle, color: cs.primary), const SizedBox(width: 8), Text('Connecté : ${s.pseudo}', style: t.titleMedium)]),
      ]),
    ];

    return Scaffold(
      body: SafeArea(child: PageView(controller: page, onPageChanged: (i) => setState(() => index = i), children: pages)),
      // barre du bas dans bottomNavigationBar : les messages (SnackBar) s'affichent au-dessus, jamais sur le bouton.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(children: [
            Row(children: [for (var i = 0; i < pages.length; i++) Container(width: 9, height: 9, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(shape: BoxShape.circle, color: i == index ? cs.primary : cs.outlineVariant))]),
            const Spacer(),
            if (index < pages.length - 1) FilledButton(onPressed: _next, child: Text(index == 2 && !imported ? 'Passer' : 'Suivant')) else FilledButton(onPressed: _finish, child: Text(st.social == null ? 'Plus tard, commencer' : 'Commencer')),
          ]),
        ),
      ),
    );
  }
}
