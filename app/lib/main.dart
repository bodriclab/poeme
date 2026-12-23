import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'models/catalog.dart';
import 'services/notifications.dart';
import 'services/spelling.dart';
import 'services/store.dart';
import 'services/updater.dart';
import 'state/app_state.dart';
import 'ui/home_shell.dart';
import 'ui/onboarding.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart' show navigatorKey;

/// Remplace la « zone grise » silencieuse des builds release par un message lisible.
Widget readableError(FlutterErrorDetails d) => Material(
      color: const Color(0xFFFBF3E6),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SingleChildScrollView(
          child: Text(
            "Erreur d'affichage : ${d.exceptionAsString()}",
            style: const TextStyle(color: Color(0xFF7A2E26), fontSize: 12, decoration: TextDecoration.none),
          ),
        ),
      ),
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = readableError;
  PlatformDispatcher.instance.onError = (e, st) {
    debugPrint('Erreur non gérée : $e');
    return true;
  };
  final catalog = await Catalog.load();
  await loadLexicon();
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
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: st.settings.onboarded ? const HomeShell() : const OnboardingScreen(),
    );
  }
}
