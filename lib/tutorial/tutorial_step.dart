import 'package:flutter/widgets.dart';

import 'tutorial_targets.dart';

/// Schermata su cui il tutorial porta l'utente per il passo corrente.
/// [none] = nessun cambio schermata (es. card informativa centrale).
enum TutorialScreen {
  home,
  random,
  lists,
  movieDetail,
  couples,
  friends,
  settings,
  none,
}

/// Un passo del tutorial: su quale schermata, quali widget evidenziare
/// (target), il testo breve del fumetto e l'etichetta del pulsante d'azione.
class TutorialStep {
  TutorialStep({
    required this.screen,
    required this.title,
    required this.description,
    this.targetKeys = const [],
    this.actionLabel = 'Continua',
    this.isLast = false,
  });

  /// Schermata da mostrare mentre il passo è attivo.
  final TutorialScreen screen;

  /// Widget da evidenziare con il ritaglio. L'overlay unisce i rect di tutte
  /// le chiavi in un solo ritaglio (es. le sezioni delle impostazioni).
  /// Lista vuota = card informativa centrata (nessun widget reale da
  /// indicare, es. offline/senza film).
  final List<GlobalKey> targetKeys;

  final String title;
  final String description;

  /// Etichetta del pulsante d'azione: "Continua" o "Ok" sull'ultimo passo.
  final String actionLabel;

  /// True solo sull'ultimo passo: l'azione finale chiude il tutorial.
  final bool isLast;
}

/// Passi del tutorial (8, entro il limite richiesto). L'ordine segue la
/// navigazione reale dell'app: home → random → liste → (info) → couples →
/// friends → impostazioni.
///
/// Lista `final` (non `const`): i target sono GlobalKey, che non sono
/// espressioni costanti.
final List<TutorialStep> kTutorialSteps = [
  TutorialStep(
    screen: TutorialScreen.home,
    targetKeys: [tutorialHomeSearchKey],
    title: 'Cerca un film',
    description:
        'Scrivi il titolo di un film e aprine la scheda per vedere dettagli, '
        'trailer e azioni.',
  ),
  TutorialStep(
    screen: TutorialScreen.home,
    targetKeys: [tutorialHomeRandomKey],
    title: 'Film random',
    description:
        'Lascia decidere all\'app: sceglie un film in base ai filtri che '
        'imposti. Poi "Rigira" propone un altro film.',
  ),
  TutorialStep(
    screen: TutorialScreen.random,
    targetKeys: [tutorialRandomControlsKey],
    title: 'Filtri e "Scegli un film"',
    description:
        'Regola genere, durata, anno e voto, poi premi "Scegli un film". '
        'Puoi anche salvare i filtri usati di più.',
  ),
  TutorialStep(
    screen: TutorialScreen.lists,
    targetKeys: [tutorialListsTabsKey],
    title: 'Le tue liste',
    description: 'Preferiti, Da vedere, Visti e cronologia restano salvati sul '
        'dispositivo, anche con l\'app chiusa.',
  ),
  TutorialStep(
    screen: TutorialScreen.movieDetail,
    targetKeys: [tutorialMovieActionsKey],
    title: 'Preferiti, Da vedere, Visto',
    description:
        'Ogni film ha questi pulsanti (nella scheda e nei risultati): ti '
        'dicono subito in quali liste è salvato. Cliccando "Già visto" il '
        'film passa da "Da vedere" a "Visti".',
  ),
  TutorialStep(
    screen: TutorialScreen.couples,
    targetKeys: [tutorialCouplesSearchKey],
    title: 'Film di coppia',
    description:
        'Due liste (Lei e Lui): aggiungi film per titolo ed estraerne uno a '
        'caso quando non decidete.',
  ),
  TutorialStep(
    screen: TutorialScreen.friends,
    targetKeys: [tutorialFriendsAddKey],
    title: 'Serata tra amici',
    description:
        'Ognuno propone un film, si vota a turni e vince la proposta più '
        'votata.',
  ),
  TutorialStep(
    screen: TutorialScreen.settings,
    targetKeys: [
      tutorialSettingsTmdbKey,
      tutorialSettingsDemoKey,
      tutorialSettingsThemeKey,
      tutorialSettingsCacheKey,
    ],
    title: 'Impostazioni',
    description: 'Tema, chiave API, modalità demo e cache: le sezioni citate '
        'si gestiscono qui. Da questo schermo riattivi il tutorial quando '
        'vuoi.',
    actionLabel: 'Ok',
    isLast: true,
  ),
];
