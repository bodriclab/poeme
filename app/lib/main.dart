import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'models/catalog.dart';
import 'services/notifications.dart';
import 'services/store.dart';
import 'services/updater.dart';
import 'state/app_state.dart';
import 'ui/home_shell.dart';
import 'ui/onboarding.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart' show navigatorKey;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final catalog = await Catalog.load();
  final notifier = NotificationService();
  final state = AppState(store: await Store.open(), notifier: notifier, updater: Updater(), catalog: catalog);
  await state.load();
  runApp(ChangeNotifierProvider.value(value: state, child: const PoemeApp()));
  // Après le 1er affichage : rappels et vérification de mise à jour (sans bloquer l'ouverture).
  Future.microtask(() async {
    await state.rescheduleNotifications();
    await state.checkForUpdate();
    await state.syncNow();
  });
}

class PoemeApp extends StatefulWidget {
  const PoemeApp({super.key});
  @override
  State<PoemeApp> createState() => _PoemeAppState();
}

class _PoemeAppState extends State<PoemeApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      final st = context.read<AppState>();
      st.rescheduleNotifications();
      st.syncNow();
      st.refresh(); // la date a pu changer
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final mode = switch (st.settings.themeMode) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system };
    return MaterialApp(
      title: 'Poème',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: mode,
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: const [
        DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      home: st.settings.onboarded ? const HomeShell() : const OnboardingScreen(),
    );
  }
}
