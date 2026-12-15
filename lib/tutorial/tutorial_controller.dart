import 'package:flutter/material.dart';

import '../controllers/app_controller.dart';
import '../models/movie.dart';
import '../screens/couples_screen.dart';
import '../screens/friends_screen.dart';
import '../screens/lists_screen.dart';
import '../screens/movie_detail_screen.dart';
import '../screens/random_screen.dart';
import '../screens/settings_screen.dart';
import 'tutorial_step.dart';
import 'tutorial_targets.dart';

/// Controller del tutorial on-demand. Vive sopra il navigator (fornito in
/// [MultiProvider] in app.dart) e gestisce: stato attivo, passo corrente,
/// navigazione tra le schermate dei passi e persistenza del flag
/// `tutorialEnabled` su [AppController] (tabella settings del DB).
///
/// Regole di persistenza (dalla spec):
/// - primo avvio post-installazione → ON (default del flag);
/// - "Salta tutorial" o l'ultimo "Ok" → OFF;
/// - chiusura a metà → resta ON (riparte dal primo passo al riavvio);
/// - interruttore nelle impostazioni → riattiva da zero.
class TutorialController extends ChangeNotifier {
  TutorialController(this.app);

  final AppController app;

  bool _active = false;
  int _index = 0;

  bool get active => _active;
  int get stepIndex => _index;
  int get totalSteps => kTutorialSteps.length;
  TutorialStep get currentStep => kTutorialSteps[_index];

  /// Avvia il tutorial dal primo passo. No-op se già attivo.
  Future<void> start() async {
    if (_active) return;
    _active = true;
    _index = 0;
    notifyListeners();
    await _goTo(currentStep.screen);
  }

  /// Avanza al passo successivo; sull'ultimo chiude il tutorial (come
  /// premendo "Ok").
  Future<void> next() async {
    if (!_active) return;
    if (_index >= kTutorialSteps.length - 1) {
      await finish();
      return;
    }
    _index++;
    notifyListeners();
    await _goTo(currentStep.screen);
  }

  /// "Salta tutorial": chiude e mette il flag in OFF.
  Future<void> skip() => _deactivate();

  /// Ultimo "Ok": chiude e mette il flag in OFF.
  Future<void> finish() => _deactivate();

  Future<void> _deactivate() async {
    if (!_active) return;
    _active = false;
    notifyListeners();
    try {
      await app.setTutorialEnabled(false);
    } catch (_) {
      // Persistenza non riuscita: l'overlay è comunque chiuso; al prossimo
      // avvio il tutorial viene riproposto (meglio così che perderlo in
      // silenzio).
    }
    // Torna alla home qualunque schermata il tutorial abbia aperto.
    tutorialNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  /// Porta l'utente sulla schermata del passo: prima torna alla prima route
  /// (home), poi pusha la schermata target. `home`/`none` = solo popUntil.
  /// Se il navigator non è ancora montato (test unitari) la navigazione è
  /// un no-op: lo stato del controller resta comunque corretto.
  Future<void> _goTo(TutorialScreen screen) async {
    final nav = tutorialNavigatorKey.currentState;
    if (nav == null) return;
    nav.popUntil((route) => route.isFirst);
    final Widget? target = switch (screen) {
      TutorialScreen.home => null,
      TutorialScreen.random => const RandomScreen(),
      TutorialScreen.lists => const ListsScreen(),
      TutorialScreen.movieDetail => MovieDetailScreen(movie: _filmTutorial()),
      TutorialScreen.couples => const CouplesScreen(),
      TutorialScreen.friends => const FriendsScreen(),
      TutorialScreen.settings => const SettingsScreen(),
      TutorialScreen.none => null,
    };
    if (target != null) {
      nav.push(MaterialPageRoute(builder: (_) => target));
    }
  }

  /// Film di esempio per il passo "Preferiti, Da vedere, Visto": un film
  /// reale dell'utente se disponibile (così i pulsanti mostrano lo stato
  /// vero), altrimenti un film demo locale (id null: nessuna rete, nessun
  /// errore di caricamento).
  Movie _filmTutorial() {
    if (app.favorites.isNotEmpty) return app.favorites.first;
    if (app.watchlist.isNotEmpty) return app.watchlist.first;
    return const Movie(id: null, title: 'Film di esempio', year: 0);
  }
}
