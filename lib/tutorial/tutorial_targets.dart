import 'package:flutter/widgets.dart';

/// Chiavi globali dei widget "target" del tutorial: l'overlay le usa per
/// trovare il render box e disegnare il ritaglio (spotlight) attorno al
/// widget vero. Vivono qui (e non nelle schermate) così controller e
/// overlay condividono le stesse istanze.
///
/// Nota: le GlobalKey vengono agganciate alle schermate con `KeyedSubtree`,
/// preservando eventuali `Key` esistenti (es. 'liste-schede' per i test).

/// Navigator dell'app: serve al controller del tutorial per navigare tra le
/// schermate dei vari passi. Va passata a `MaterialApp.navigatorKey`.
final GlobalKey<NavigatorState> tutorialNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'tutorialNavigator');

/// Home: card "Cerca un film".
final GlobalKey tutorialHomeSearchKey =
    GlobalKey(debugLabel: 'tutorialHomeSearch');

/// Home: card "Film random".
final GlobalKey tutorialHomeRandomKey =
    GlobalKey(debugLabel: 'tutorialHomeRandom');

/// Random: area controlli completa (genere della serata + pannello filtri +
/// pulsante "Scegli un film"). Il passo 3 evidenzia l'area intera, così il
/// ritaglio segue i widget reali invece di una posizione fissa.
final GlobalKey tutorialRandomControlsKey =
    GlobalKey(debugLabel: 'tutorialRandomControls');

/// Random: pulsante "Scegli un film" (annidato dentro l'area controlli).
final GlobalKey tutorialRandomScegliKey =
    GlobalKey(debugLabel: 'tutorialRandomScegli');

/// Liste: selettore schede (Preferiti / Da vedere / Visti / Cronologia).
final GlobalKey tutorialListsTabsKey =
    GlobalKey(debugLabel: 'tutorialListsTabs');

/// Scheda film: pulsanti Preferiti / Da vedere / Visto.
final GlobalKey tutorialMovieActionsKey =
    GlobalKey(debugLabel: 'tutorialMovieActions');

/// Couples: campo di ricerca film per titolo.
final GlobalKey tutorialCouplesSearchKey =
    GlobalKey(debugLabel: 'tutorialCouplesSearch');

/// Friends: pulsante "Aggiungi partecipante". Stessa chiave su entrambe le
/// varianti (stato vuoto e lista proposte): i rami sono mutuamente
/// esclusivi, quindi il target è sempre presente.
final GlobalKey tutorialFriendsAddKey =
    GlobalKey(debugLabel: 'tutorialFriendsAdd');

/// Impostazioni: interruttore "Tutorial".
final GlobalKey tutorialSettingsToggleKey =
    GlobalKey(debugLabel: 'tutorialSettingsToggle');

/// Impostazioni: sezione "Connessione TMDB" (chiave API).
final GlobalKey tutorialSettingsTmdbKey =
    GlobalKey(debugLabel: 'tutorialSettingsTmdb');

/// Impostazioni: sezione "Modalità demo".
final GlobalKey tutorialSettingsDemoKey =
    GlobalKey(debugLabel: 'tutorialSettingsDemo');

/// Impostazioni: sezione "Aspetto" (tema).
final GlobalKey tutorialSettingsThemeKey =
    GlobalKey(debugLabel: 'tutorialSettingsTheme');

/// Impostazioni: sezione "Manutenzione" (cache film).
final GlobalKey tutorialSettingsCacheKey =
    GlobalKey(debugLabel: 'tutorialSettingsCache');
