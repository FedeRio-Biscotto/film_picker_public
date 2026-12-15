import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'controllers/app_controller.dart';
import 'controllers/couples_controller.dart';
import 'controllers/friends_controller.dart';
import 'controllers/random_controller.dart';
import 'screens/api_key_screen.dart';
import 'screens/home_screen.dart';
import 'tutorial/tutorial_controller.dart';
import 'tutorial/tutorial_overlay.dart';
import 'tutorial/tutorial_targets.dart';

/// Root dell'app: fornisce il controller condiviso e i tre controller per-modalità,
/// poi costruisce il MaterialApp con il tema.
class FilmPickerApp extends StatelessWidget {
  final AppController app;

  const FilmPickerApp({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider(create: (_) => RandomController(app)),
        ChangeNotifierProvider(create: (_) => CouplesController(app)),
        ChangeNotifierProvider(create: (_) => FriendsController(app)),
        ChangeNotifierProvider(create: (_) => TutorialController(app)),
      ],
      // Consumer: il MaterialApp si ricostruisce quando cambia il tema
      // (notifyListeners su AppController.setThemeMode / init).
      child: Consumer<AppController>(
        builder: (context, app, _) => MaterialApp(
          title: 'Film Picker',
          debugShowCheckedModeBanner: false,
          themeMode: app.themeMode,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          // Chiave globale: il TutorialController naviga tra le schermate
          // dei passi da qui (popUntil + push).
          navigatorKey: tutorialNavigatorKey,
          // Overlay del tutorial SOPRA il navigator: barriera, fumetto e
          // "Salta tutorial" restano visibili su qualunque route.
          // StackFit.expand: il navigator occupa tutto lo schermo anche
          // dentro lo Stack (vincoli rigidi, non allentati).
          builder: (context, child) => Stack(
            fit: StackFit.expand,
            children: [
              child!,
              const TutorialOverlayHost(),
            ],
          ),
          // Primo avvio senza chiave API TMDB: schermata guidata che spiega
          // come ottenerla e permette di incollarla (con uscita in modalità
          // demo). Con chiave o modalità demo forzata si va dritti alla home.
          home: (app.hasApiKey || app.forceMock)
              ? const HomeScreen()
              : const _FirstLaunchKeyGate(),
        ),
      ),
    );
  }

  /// Tema per luminosità data. Lo stesso seed viola per chiaro e scuro:
  /// il tema scuro mantiene i colori originali dell'app, il chiaro usa gli
  /// schemi colore generati dal seed (nessun colore scuro hardcoded).
  ThemeData _theme(Brightness brightness) {
    const seed = Color(0xFF6C3BD8);
    // WidgetStatePropertyAll non è const in questa versione di Flutter:
    // via il const dall'intero letterale.
    final segmentedButtonTheme = SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
    if (brightness == Brightness.light) {
      return ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        segmentedButtonTheme: segmentedButtonTheme,
      );
    }
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.dark,
        surfaceContainerHighest: const Color(0xFF26232F),
      ),
      scaffoldBackgroundColor: const Color(0xFF14121A),
      cardTheme: CardThemeData(
        color: const Color(0xFF1D1A26),
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: EdgeInsets.zero,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF14121A),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFF26232F),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
      sliderTheme: const SliderThemeData(
        trackHeight: 4,
      ),
      segmentedButtonTheme: segmentedButtonTheme,
    );
  }
}

/// Gate di primo avvio: senza chiave API TMDB (e senza modalità demo forzata)
/// mostra la schermata guidata [ApiKeyScreen] invece della home.
/// "Continua in modalità demo" tiene l'utente nell'app per la sessione.
class _FirstLaunchKeyGate extends StatefulWidget {
  const _FirstLaunchKeyGate();

  @override
  State<_FirstLaunchKeyGate> createState() => _FirstLaunchKeyGateState();
}

class _FirstLaunchKeyGateState extends State<_FirstLaunchKeyGate> {
  bool _demoSkipped = false;

  @override
  Widget build(BuildContext context) {
    if (_demoSkipped) return const HomeScreen();
    return ApiKeyScreen(
      onSkipDemo: () => setState(() => _demoSkipped = true),
    );
  }
}
