import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/random_controller.dart';
import '../models/genre.dart';
import '../models/movie.dart';
import '../models/saved_filter.dart';
import '../tutorial/tutorial_targets.dart';
import '../utils/duration_format.dart';
import '../widgets/movie_card.dart';
import '../widgets/state_views.dart';
import '../widgets/watched_toggle.dart';
import 'movie_detail_screen.dart';

// Limiti di sanità per i campi filtro: non bloccano il servizio, servono a
// beccare input assurdi (anni a 5 cifre, durate negative, typos) prima che
// escano verso l'API.
const int _kAnnoMinimo = 1888; // primo anno della storia del cinema
const int _kDurataMinima = 1; // sotto 1 minuto il filtro non ha senso
const int _kDurataMassima = 600; // 10 ore: oltre è quasi certamente un typo

/// Valori parsati dei campi filtro (null = campo vuoto, filtro disattivato).
class _ValoriFiltri {
  const _ValoriFiltri({
    this.minYear,
    this.maxYear,
    this.minRuntime,
    this.maxRuntime,
  });

  final int? minYear;
  final int? maxYear;
  final int? minRuntime;
  final int? maxRuntime;
}

/// Modalità 1 — "Film random in base ai tuoi gusti".
///
/// Il flusso è: imposta i filtri → "Scegli un film" → il servizio restituisce
/// i candidati (tenuti in memoria come pool) → ne vengono mostrati
/// "Quanti film mostrare" (1..10, default 1), ognuno con le proprie azioni
/// (Preferiti / Da vedere / Già visto) → "Rigira" pesca dal pool senza nuove
/// chiamate TMDB. Ogni film mostrato finisce nella cronologia (ultimi 5).
///
/// I filtri (anno, durata, voto minimo, conteggio) vivono in un pannello
/// collassabile per non affollare la schermata principale su schermo piccolo;
/// da chiusi mostrano un riepilogo dei filtri attivi. "Applica" scrive i
/// filtri nel controller e richiama discover() solo se era già stata fatta
/// una ricerca.
/// Preset di filtri iniziali per [RandomScreen]: apre la Modalità 1 con già
/// impostato un genere (es. dal vincitore "genere" della Serata tra amici).
/// Estensibile: nuovi filtri iniziali si aggiungono come campi. Vale per
/// quell'apertura e NON sovrascrive i filtri salvati dall'utente.
class RandomPreset {
  const RandomPreset({this.genreId});

  /// Genere da pre-selezionare ("Genere della serata"), o null.
  final int? genreId;
}

class RandomScreen extends StatefulWidget {
  const RandomScreen({super.key, this.preset});

  /// Filtri iniziali opzionali (es. genere scelto dalla Serata tra amici).
  final RandomPreset? preset;

  @override
  State<RandomScreen> createState() => _RandomScreenState();
}

class _RandomScreenState extends State<RandomScreen> {
  final _minDurationCtrl = TextEditingController();
  final _maxDurationCtrl = TextEditingController();
  final _minYearCtrl = TextEditingController();
  final _maxYearCtrl = TextEditingController();

  /// Pannello "Filtri" aperto/chiuso (chiuso di default su schermo piccolo).
  bool _filtriAperti = false;

  /// Errore di validazione dei campi filtro, mostrato inline nel pannello.
  String? _filterError;

  @override
  void initState() {
    super.initState();
    final c = context.read<RandomController>();
    // Preset iniziale (es. genere dalla Serata tra amici): pre-seleziona il
    // genere senza toccare i filtri salvati. Vale per questa apertura.
    final presetGenreId = widget.preset?.genreId;
    if (presetGenreId != null) {
      c.setGenre(presetGenreId);
    }
    c.loadGenres();
    c.loadFavorites();
    c.loadSavedFilters();
    c.loadWatchlist();
  }

  @override
  void dispose() {
    _minDurationCtrl.dispose();
    _maxDurationCtrl.dispose();
    _minYearCtrl.dispose();
    _maxYearCtrl.dispose();
    super.dispose();
  }

  /// Parsa un campo numerico. Campo vuoto → null (filtro disattivato);
  /// testo non numerico → messaggio d'errore raccolto in [errori].
  int? _parseCampo(String testo, String etichetta, List<String> errori) {
    final t = testo.trim();
    if (t.isEmpty) return null;
    final v = int.tryParse(t);
    if (v == null) {
      errori.add('$etichetta: inserisci un numero intero valido.');
      return null;
    }
    return v;
  }

  /// Validazione condivisa da "Applica" e "Scegli un film": i campi devono
  /// essere numerici (o vuoti), dentro i range di sanità e con min ≤ max.
  /// NON tocca il controller: ritorna gli errori trovati (vuoti se tutto ok)
  /// e i valori parsati; chi chiama applica i valori solo in assenza di
  /// errori.
  ({List<String> errori, _ValoriFiltri valori}) _validaFiltri() {
    final errori = <String>[];
    final annoMin = _parseCampo(_minYearCtrl.text, 'Anno minimo', errori);
    final annoMax = _parseCampo(_maxYearCtrl.text, 'Anno massimo', errori);
    final durMin = _parseCampo(_minDurationCtrl.text, 'Durata minima', errori);
    final durMax = _parseCampo(_maxDurationCtrl.text, 'Durata massima', errori);
    if (errori.isEmpty) {
      final annoMaxConsentito = DateTime.now().year;
      void controllaRange(int? v, String etichetta, int min, int max) {
        if (v != null && (v < min || v > max)) {
          errori.add('$etichetta: usa un valore tra $min e $max.');
        }
      }

      controllaRange(annoMin, 'Anno minimo', _kAnnoMinimo, annoMaxConsentito);
      controllaRange(annoMax, 'Anno massimo', _kAnnoMinimo, annoMaxConsentito);
      controllaRange(durMin, 'Durata minima', _kDurataMinima, _kDurataMassima);
      controllaRange(durMax, 'Durata massima', _kDurataMinima, _kDurataMassima);
      if (annoMin != null && annoMax != null && annoMin > annoMax) {
        errori.add("L'anno minimo è maggiore di quello massimo.");
      }
      if (durMin != null && durMax != null && durMin > durMax) {
        errori.add('La durata minima è maggiore di quella massima.');
      }
    }
    return (
      errori: errori,
      valori: _ValoriFiltri(
        minYear: annoMin,
        maxYear: annoMax,
        minRuntime: durMin,
        maxRuntime: durMax,
      ),
    );
  }

  /// Mostra gli errori di validazione e apre il pannello, così il messaggio
  /// è visibile anche su schermo piccolo.
  void _mostraErroriFiltri(List<String> errori) {
    setState(() {
      _filterError = errori.join('\n');
      _filtriAperti = true;
    });
  }

  /// Scrive i valori validati nel controller. Da chiamare solo con
  /// [errori] vuota da [_validaFiltri].
  void _scriviFiltri(RandomController c, _ValoriFiltri valori) {
    c.minYear = valori.minYear;
    c.maxYear = valori.maxYear;
    c.minRuntime = valori.minRuntime;
    c.maxRuntime = valori.maxRuntime;
  }

  /// "Applica": valida, scrive i filtri nel controller e richiama discover()
  /// SOLO se era già stata fatta una ricerca; altrimenti basta aggiornare i
  /// campi (l'utente preme "Scegli").
  Future<void> _applicaFiltri(RandomController c) async {
    final risultato = _validaFiltri();
    if (risultato.errori.isNotEmpty) {
      _mostraErroriFiltri(risultato.errori);
      return;
    }
    setState(() {
      _filterError = null;
      _scriviFiltri(c, risultato.valori);
    });
    if (c.searched) await c.discover();
  }

  Future<void> _scegli(RandomController c) async {
    final risultato = _validaFiltri();
    if (risultato.errori.isNotEmpty) {
      // Filtri non validi: niente discover, apri il pannello con l'errore.
      _mostraErroriFiltri(risultato.errori);
      return;
    }
    setState(() {
      _filterError = null;
      _scriviFiltri(c, risultato.valori);
    });
    await c.discover();
  }

  /// "Azzera filtri": riporta i campi del controller ai valori di default
  /// (null / 0) e svuota i TextField. Il genere non viene toccato.
  void _azzeraFiltri(RandomController c) {
    _minYearCtrl.clear();
    _maxYearCtrl.clear();
    _minDurationCtrl.clear();
    _maxDurationCtrl.clear();
    setState(() {
      _filterError = null;
      c.minYear = null;
      c.maxYear = null;
      c.minRuntime = null;
      c.maxRuntime = null;
      c.minRating = 0;
    });
  }

  /// Riequilibra i TextField coi valori del controller, dopo l'applicazione
  /// di un filtro salvato (il controller è la fonte di verità).
  void _sincronizzaCampi(RandomController c) {
    _minYearCtrl.text = c.minYear?.toString() ?? '';
    _maxYearCtrl.text = c.maxYear?.toString() ?? '';
    _minDurationCtrl.text = c.minRuntime?.toString() ?? '';
    _maxDurationCtrl.text = c.maxRuntime?.toString() ?? '';
  }

  /// Applica un filtro salvato (manuale o "Dalla mia lista") e, se era già
  /// stata fatta una ricerca, riparte subito con i nuovi filtri.
  Future<void> _applicaSalvato(RandomController c, SavedFilter f) async {
    setState(() {
      _filterError = null;
      c.applySavedFilter(f);
      _sincronizzaCampi(c);
    });
    if (c.searched) await c.discover();
  }

  /// Dialog "Salva questo filtro": chiede il nome e salva la combinazione
  /// corrente di filtri nel controller. I campi testuali (anno/durata)
  /// vivono nei TextField e vengono scritti nel controller solo ad
  /// "Applica"/"Scegli": qui si validano e si commitano PRIMA di salvare,
  /// altrimenti un filtro salvato senza aver premuto "Applica" perderebbe
  /// quei valori (bug: salvavano solo voto e checkbox "visti").
  Future<void> _salvaFiltro(RandomController c) async {
    final risultato = _validaFiltri();
    if (risultato.errori.isNotEmpty) {
      _mostraErroriFiltri(risultato.errori);
      return;
    }
    setState(() {
      _filterError = null;
      _scriviFiltri(c, risultato.valori);
    });
    final nome = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          key: const Key('dialog-salva-filtro'),
          title: const Text('Salva questo filtro'),
          content: TextField(
            key: const Key('salva-filtro-nome'),
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nome del filtro'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: const Text('Salva'),
            ),
          ],
        );
      },
    );
    if (nome == null || nome.trim().isEmpty) return;
    await c.saveCurrentFilter(nome);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Filtro "${nome.trim()}" salvato')),
      );
    }
  }

  /// Riepilogo testuale dei filtri attivi, mostrato nel header del pannello
  /// quando è chiuso. Null se non c'è nessun filtro attivo.
  String? _riepilogoFiltri(RandomController c) {
    final parti = <String>[];
    if (c.minYear != null || c.maxYear != null) {
      parti.add('Anno ${c.minYear ?? '—'}–${c.maxYear ?? '—'}');
    }
    final durRange = formatDurationRange(c.minRuntime, c.maxRuntime);
    if (durRange != null) {
      parti.add('Durata $durRange');
    }
    if (c.minRating > 0) {
      parti.add('Voto ≥ ${c.minRating.toStringAsFixed(1)}');
    }
    return parti.isEmpty ? null : parti.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.watch<RandomController>();
    final riepilogo = _riepilogoFiltri(c);

    return Scaffold(
      appBar: AppBar(title: const Text('Film random')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // (La riga "Preferiti" in cima è stata rimossa: i preferiti
            // vivono nella loro sezione, "Liste salvate".)
            // Tutorial passo 3: l'area controlli intera (genere + pannello
            // filtri + "Scegli un film") è il target; una singola GlobalKey
            // attorno al blocco garantisce che il ritaglio sia agganciato ai
            // widget reali.
            KeyedSubtree(
              key: tutorialRandomControlsKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: 'Genere della serata'),
                  _GenreDropdown(
                    genres: c.genres,
                    selectedId: c.genreId,
                    onChanged: (id) => c.setGenre(id),
                  ),
                  // Pannello filtri collassabile: da chiuso mostra solo il riepilogo
                  // dei filtri attivi, da aperto espone i controlli con validazione.
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () =>
                              setState(() => _filtriAperti = !_filtriAperti),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14),
                            child: Row(
                              children: [
                                // Badge col numero di filtri attivi (durata/anno/
                                // voto): viola del tema (ColorScheme, niente hardcoded),
                                // visibile solo con almeno 1 filtro — Badge.count
                                // nasconde il contatore a 0.
                                Badge.count(
                                  count: c.activeFiltersCount,
                                  backgroundColor: theme.colorScheme.primary,
                                  textStyle: TextStyle(
                                    color: theme.colorScheme.onPrimary,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  child: Icon(
                                    Icons.tune,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Filtri',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                if (!_filtriAperti && riepilogo != null)
                                  Expanded(
                                    child: Text(
                                      riepilogo,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  )
                                else
                                  const Spacer(),
                                AnimatedRotation(
                                  turns: _filtriAperti ? 0.5 : 0,
                                  duration: const Duration(milliseconds: 200),
                                  child: const Icon(Icons.expand_more),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_filtriAperti)
                          Padding(
                            key: const Key('filtri-contenuto'),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _labelPannello(theme, 'Durata (minuti)'),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        key: const Key('durata-min'),
                                        controller: _minDurationCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Min',
                                          prefixIcon:
                                              Icon(Icons.hourglass_empty),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: TextField(
                                        key: const Key('durata-max'),
                                        controller: _maxDurationCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Max',
                                          prefixIcon:
                                              Icon(Icons.hourglass_full),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                _labelPannello(theme, 'Anno (da / a)'),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        key: const Key('anno-min'),
                                        controller: _minYearCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Min',
                                          prefixIcon:
                                              Icon(Icons.calendar_today),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: TextField(
                                        key: const Key('anno-max'),
                                        controller: _maxYearCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Max',
                                          prefixIcon:
                                              Icon(Icons.calendar_today),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                _labelPannello(theme, 'Voto minimo (0–10)'),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Slider(
                                        value: c.minRating,
                                        min: 0,
                                        max: 10,
                                        divisions: 20, // step 0.5
                                        label: c.minRating == 0
                                            ? 'Qualunque'
                                            : c.minRating.toStringAsFixed(1),
                                        onChanged: (v) =>
                                            setState(() => c.minRating = v),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 88, // spazio anche per "Qualunque"
                                      child: Text(
                                        c.minRating == 0
                                            ? 'Qualunque'
                                            : c.minRating.toStringAsFixed(1),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_filterError != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    _filterError!,
                                    key: const Key('filtri-error'),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                // "Quanti film mostrare" (1..10, default 1): fa
                                // parte dei filtri salvati (results_count).
                                const SizedBox(height: 14),
                                _labelPannello(theme, 'Quanti film mostrare'),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Slider(
                                        key: const Key('filtri-count'),
                                        value: c.displayCount.toDouble(),
                                        min: 1,
                                        max: 10,
                                        divisions: 9,
                                        label: '${c.displayCount}',
                                        onChanged: (v) => setState(
                                            () => c.setDisplayCount(v.round())),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 32,
                                      child: Text(
                                        '${c.displayCount}',
                                        textAlign: TextAlign.right,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                // Checkbox "Includi anche i film già visti"
                                // (default OFF): da OFF la ricerca esclude i film
                                // già visti. Fa parte dei filtri salvati.
                                CheckboxListTile(
                                  key: const Key('filtri-include-visti'),
                                  value: c.includeWatched,
                                  onChanged: (v) =>
                                      c.setIncludeWatched(v ?? false),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  title: const Text(
                                      'Includi anche i film già visti'),
                                ),
                                const SizedBox(height: 12),
                                // Checkbox "sorgente": estrai a caso dai film
                                // salvati nel database invece di interrogare
                                // TMDB. Fa parte dei filtri salvati.
                                _labelPannello(theme, 'Estrai dalle tue liste'),
                                CheckboxListTile(
                                  key: const Key('filtri-pick-favorites'),
                                  value: c.pickFromFavorites,
                                  onChanged: (v) =>
                                      c.setPickFromFavorites(v ?? false),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  title: const Text('Scegli dai preferiti'),
                                ),
                                CheckboxListTile(
                                  key: const Key('filtri-pick-watchlist'),
                                  value: c.pickFromWatchlist,
                                  onChanged: (v) =>
                                      c.setPickFromWatchlist(v ?? false),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  title:
                                      const Text('Scegli dai guarda più tardi'),
                                ),
                                // Wrap invece di Row: i bottoni non vanno in
                                // overflow su schermi stretti.
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      key: const Key('filtri-applica'),
                                      onPressed: c.loading
                                          ? null
                                          : () => _applicaFiltri(c),
                                      icon: const Icon(Icons.check),
                                      label: const Text('Applica'),
                                    ),
                                    OutlinedButton.icon(
                                      key: const Key('filtri-salva'),
                                      onPressed: () => _salvaFiltro(c),
                                      icon: const Icon(
                                          Icons.bookmark_add_outlined),
                                      label: const Text('Salva questo filtro'),
                                    ),
                                    OutlinedButton.icon(
                                      key: const Key('filtri-azzera'),
                                      onPressed: () => _azzeraFiltri(c),
                                      icon: const Icon(
                                          Icons.filter_alt_off_outlined),
                                      label: const Text('Azzera filtri'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  KeyedSubtree(
                    key: tutorialRandomScegliKey,
                    child: FilledButton.icon(
                      onPressed: c.loading ? null : () => _scegli(c),
                      icon: const Icon(Icons.casino_outlined),
                      label: const Text('Scegli un film'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        textStyle: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SectionHeader(title: 'Filtri salvati'),
            _SavedFiltersSection(
              controller: c,
              genres: c.genres,
              onApplica: (f) => _applicaSalvato(c, f),
              onRinomina: (f) async {
                final nome = await showDialog<String>(
                  context: context,
                  builder: (ctx) {
                    final ctrl = TextEditingController(text: f.name);
                    return AlertDialog(
                      key: const Key('dialog-rinomina-filtro'),
                      title: const Text('Rinomina filtro'),
                      content: TextField(
                        key: const Key('rinomina-filtro-nome'),
                        controller: ctrl,
                        autofocus: true,
                        decoration: const InputDecoration(labelText: 'Nome'),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Annulla'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(ctrl.text),
                          child: const Text('Salva'),
                        ),
                      ],
                    );
                  },
                );
                if (nome == null || nome.trim().isEmpty) return;
                await c.renameSavedFilter(f.id!, nome);
              },
              onElimina: (f) => c.deleteSavedFilter(f.id!),
            ),
            const SizedBox(height: 24),
            _ResultSection(
              controller: c,
              onResetFilters: () => _azzeraFiltri(c),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  /// Etichetta di campo dentro il pannello filtri (più leggera di
  /// SectionHeader, che ha paddings pensati per la schermata principale).
  Widget _labelPannello(ThemeData theme, String testo) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          testo,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
}

class _GenreDropdown extends StatelessWidget {
  final List<Genre> genres;
  final int? selectedId;
  final ValueChanged<int?> onChanged;

  const _GenreDropdown({
    required this.genres,
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int>(
      key: ValueKey(selectedId),
      initialValue: selectedId,
      // isExpanded: senza questo il testo dell'item non va in Expanded
      // e con nomi di genere lunghi il Row interno va in overflow.
      isExpanded: true,
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.category_outlined),
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<int>(
          value: null,
          child: Text('Tutti i generi'),
        ),
        ...genres.map((g) => DropdownMenuItem<int>(
              value: g.id,
              child: Text(g.name),
            )),
      ],
      onChanged: onChanged,
    );
  }
}

class _ResultSection extends StatelessWidget {
  final RandomController controller;

  /// Reset dei filtri usato dall'empty state "nessun candidato con questi
  /// filtri": permette di azzerarli senza riaprire il pannello.
  final VoidCallback onResetFilters;

  const _ResultSection({
    required this.controller,
    required this.onResetFilters,
  });

  @override
  Widget build(BuildContext context) {
    if (controller.loading) {
      return const LoadingState(message: 'Ricerca candidati…');
    }
    if (controller.initError != null) {
      return ErrorState(
        message: controller.initError!,
        onRetry: controller.reloadInit,
        title: 'Impossibile caricare i dati iniziali',
      );
    }
    if (controller.error != null) {
      return ErrorState(
        message: controller.error!,
        onRetry: () => controller.discover(),
        title: 'Impossibile recuperare i film',
      );
    }
    if (controller.current == null) {
      if (!controller.searched) {
        return const EmptyState(
          icon: Icons.casino_outlined,
          title: 'Nessun film ancora scelto',
          subtitle: 'Imposta i filtri e premi "Scegli un film".',
        );
      }
      // Empty state dedicato: la ricerca aveva candidati ma TUTTI erano
      // già stati esclusi perché visti (e la checkbox è OFF). Messaggio
      // chiaro + azione diretta, invece del generico "nessun candidato".
      if (controller.allCandidatesWatched) {
        return EmptyState(
          icon: Icons.visibility_off_outlined,
          title: 'Tutti i film trovati sono già stati visti',
          subtitle: 'I candidati corrispondevano ai filtri, ma li hai tutti '
              'già visti. Attiva l\'opzione nei filtri per vederli comunque.',
          action: FilledButton.icon(
            key: const Key('empty-include-visti'),
            onPressed: () {
              controller.setIncludeWatched(true);
              controller.discover();
            },
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Includi i film visti'),
          ),
        );
      }
      // Estrazione dalle liste salvate senza film coerenti coi filtri:
      // messaggio dedicato (checkbox "sorgente" attive).
      if (controller.listEmpty) {
        return const EmptyState(
          icon: Icons.playlist_remove,
          title: 'Nessun film nelle tue liste con questi filtri',
          subtitle: 'Aggiungi film a preferiti o "da vedere", oppure '
              'allarga o azzera i filtri impostati.',
        );
      }
      // Cercato senza candidati: se i filtri erano attivi il messaggio li
      // nomina esplicitamente e offre il reset diretto.
      final haFiltri = controller.minYear != null ||
          controller.maxYear != null ||
          controller.minRuntime != null ||
          controller.maxRuntime != null ||
          controller.minRating > 0;
      return EmptyState(
        icon: Icons.search_off,
        title: 'Nessun candidato trovato',
        subtitle: haFiltri
            ? "Nessun candidato con questi filtri: allarga l'intervallo o azzerali."
            : 'Nessun film corrisponde ai filtri impostati. Prova ad allentarli.',
        action: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (haFiltri)
              OutlinedButton.icon(
                onPressed: onResetFilters,
                icon: const Icon(Icons.filter_alt_off_outlined),
                label: const Text('Azzera filtri'),
              ),
            OutlinedButton.icon(
              onPressed: () => controller.discover(),
              icon: const Icon(Icons.refresh),
              label: const Text('Riprova'),
            ),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final films = controller.results;
    // "Trovati solo X film con questi filtri": la ricerca ha prodotto meno
    // film di quanti se ne possono mostrare.
    final trovatiSolo =
        controller.searched && films.length < controller.displayCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Suggerimento',
          action: Text(
            '${controller.suggestions.length} candidati',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (trovatiSolo) ...[
          Text(
            key: const Key('risultato-trovati-solo'),
            'Trovati solo ${films.length} film con questi filtri',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
        ],
        // Una card per film, ognuna con le proprie azioni. Con un solo film
        // in vetrina il layout è quello richiesto: riga [Rigira][Da vedere],
        // poi [Preferiti][Già visto]; con più film le azioni vivono su ogni
        // card e "Rigira" è globale (sostituisce tutti i film in vetrina).
        for (var i = 0; i < films.length; i++) ...[
          if (i > 0) const SizedBox(height: 20),
          _ResultCard(
            controller: controller,
            film: films[i],
            index: i,
          ),
        ],
        if (controller.displayCount > 1) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('risultato-rigira'),
            onPressed:
                controller.canRigira ? () => controller.nextSuggestion() : null,
            icon: const Icon(Icons.shuffle_outlined),
            label: Text(
              films.length == controller.displayCount
                  ? 'Rigira tutti'
                  : 'Rigira',
            ),
          ),
        ],
      ],
    );
  }
}

/// Card di un film in vetrina: poster/dati + azioni sulle liste. Le icone
/// riflettono lo stato letto dal controller (toggle: ricliccare rimuove il
/// film dalla lista). Nessuno SnackBar di successo: lo stato delle icone è
/// il feedback (P3).
class _ResultCard extends StatelessWidget {
  final RandomController controller;
  final Movie film;
  final int index;

  const _ResultCard({
    required this.controller,
    required this.film,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Hero tag univoco per card (indice): niente collisioni fra più film in
    // vetrina né con eventuali altri "current" montati insieme — P3-2.
    final heroTag = 'random-${film.id ?? film.title}-$index';
    final fav = controller.isFavorite(film);
    final daVedere = controller.isInWatchlist(film);
    final solo = controller.displayCount == 1;

    final preferiti = OutlinedButton.icon(
      key: Key('risultato-preferiti-$index'),
      onPressed: () => controller.toggleFavorite(film),
      icon: Icon(fav ? Icons.favorite : Icons.favorite_border),
      label: const Text('Preferiti'),
      style: fav
          ? OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
            )
          : null,
    );
    final daVedereButton = solo
        ? FilledButton.icon(
            key: const Key('risultato-da-vedere'),
            onPressed: () => controller.toggleWatchlist(film),
            icon:
                Icon(daVedere ? Icons.playlist_add_check : Icons.playlist_add),
            label: Text(daVedere ? 'In da vedere' : 'Da vedere'),
          )
        : OutlinedButton.icon(
            key: Key('risultato-da-vedere-$index'),
            onPressed: () => controller.toggleWatchlist(film),
            icon:
                Icon(daVedere ? Icons.playlist_add_check : Icons.playlist_add),
            label: Text(daVedere ? 'In da vedere' : 'Da vedere'),
            style: daVedere
                ? OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.primary,
                  )
                : null,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MovieCard(
          movie: film,
          heroTag: heroTag,
          onTap: () => openMovieDetail(context, film, heroTag: heroTag),
        ),
        const SizedBox(height: 8),
        if (solo) ...[
          // Riga 1: [Rigira][Da vedere]; riga 2: [Preferiti][Già visto].
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('risultato-rigira-card'),
                  onPressed: controller.canRigira
                      ? () => controller.nextSuggestion()
                      : null,
                  icon: const Icon(Icons.shuffle_outlined),
                  label: const Text('Rigira'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: daVedereButton),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              preferiti,
              _WatchedToggle(film: film, keySuffix: '-$index'),
            ],
          ),
        ] else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              preferiti,
              daVedereButton,
              _WatchedToggle(film: film, keySuffix: '-$index'),
            ],
          ),
        ],
      ],
    );
  }
}

/// Toggle "Segna come visto" / "Già visto" per un film, coerente con lo
/// stato in [AppController]. Passa dall'helper condiviso (nessun messaggio:
/// lo stato si legge dalle icone). [keySuffix] rende univoca la key quando
/// più film sono in vetrina.
class _WatchedToggle extends StatelessWidget {
  final Movie film;
  final String keySuffix;

  const _WatchedToggle({required this.film, this.keySuffix = ''});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final visto = app.watchedFor(film) != null;
    return OutlinedButton.icon(
      key: Key('risultato-toggle-visto$keySuffix'),
      onPressed: () => toggleWatched(app, film),
      icon: Icon(visto ? Icons.check_circle : Icons.check_circle_outline),
      label: Text(visto ? 'Già visto' : 'Segna visto'),
      style: visto
          ? OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.primary,
            )
          : null,
    );
  }
}

/// Sezione "Filtri salvati": il filtro automatico "Dalla mia lista" (se
/// disponibile) SEMPRE in cima, poi i filtri salvati dall'utente.
///
/// - Tap su un filtro → lo applica ai filtri correnti.
/// - I filtri manuali hanno Rinomina/Elimina; il filtro automatico no.
/// - Con meno di 3 film in "da vedere" il filtro automatico è disabilitato
///   e mostra il motivo.
class _SavedFiltersSection extends StatelessWidget {
  final RandomController controller;
  final List<Genre> genres;
  final ValueChanged<SavedFilter> onApplica;
  final ValueChanged<SavedFilter> onRinomina;
  final ValueChanged<SavedFilter> onElimina;

  const _SavedFiltersSection({
    required this.controller,
    required this.genres,
    required this.onApplica,
    required this.onRinomina,
    required this.onElimina,
  });

  String _nomeGenere(int id) {
    for (final g in genres) {
      if (g.id == id) return g.name;
    }
    return 'Genere $id';
  }

  String _riepilogo(SavedFilter f) {
    final parti = <String>[];
    if (f.genreIds.isNotEmpty) {
      parti.add(f.genreIds.map(_nomeGenere).join(', '));
    }
    if (f.yearFrom != null || f.yearTo != null) {
      parti.add('Anno ${f.yearFrom ?? "—"}–${f.yearTo ?? "—"}');
    }
    final durRange = formatDurationRange(f.runtimeMin, f.runtimeMax);
    if (durRange != null) {
      parti.add('Durata $durRange');
    }
    if (f.minRating > 0) {
      parti.add('Voto ≥ ${f.minRating.toStringAsFixed(1)}');
    }
    if (f.includeWatched) parti.add('Include visti');
    return parti.isEmpty ? 'Nessun filtro attivo' : parti.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auto = controller.autoFilter;
    final manuali = controller.savedFilters;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Filtro automatico "Dalla mia lista": sempre in cima, calcolato
        // dall'unione di preferiti + "da vedere". Cliccabile come gli altri
        // filtri: al tocco lo applica alla ricerca.
        if (auto == null)
          Card(
            key: const Key('salvato-auto-disabilitato'),
            child: ListTile(
              leading: Icon(Icons.auto_awesome,
                  color: theme.colorScheme.onSurfaceVariant),
              title: Text(
                SavedFilter.autoFilterName,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Aggiungi almeno 3 film'),
                  Text(
                    'Preferiti + Guarda più tardi: '
                    '${controller.autoFilterSourceCount} film',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              enabled: false,
            ),
          )
        else
          Card(
            key: const Key('salvato-auto'),
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              leading:
                  Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
              title: Text(
                auto.name,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Calcolato da: Preferiti + Guarda più tardi '
                    '(${controller.autoFilterSourceCount} film)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // Riepilogo dei valori calcolati: generi, fascia di
                  // durata, range di anni (intervalli di 25 anni), voto.
                  Text(_riepilogo(auto)),
                ],
              ),
              trailing: const Icon(Icons.touch_app_outlined),
              onTap: () => onApplica(auto),
            ),
          ),
        if (manuali.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Nessun filtro salvato. Imposta i filtri e premi '
              '"Salva questo filtro".',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ...manuali.map(
            (f) => Card(
              key: Key('salvato-${f.id}'),
              child: ListTile(
                leading: Icon(Icons.bookmark_border,
                    color: theme.colorScheme.primary),
                title: Text(
                  f.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(_riepilogo(f)),
                trailing: PopupMenuButton<String>(
                  key: Key('menu-filtro-${f.id}'),
                  onSelected: (v) {
                    if (v == 'rinomina') {
                      onRinomina(f);
                    } else if (v == 'elimina') {
                      onElimina(f);
                    }
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(
                      value: 'rinomina',
                      child: Text('Rinomina'),
                    ),
                    PopupMenuItem(
                      value: 'elimina',
                      child: Text('Elimina'),
                    ),
                  ],
                ),
                onTap: () => onApplica(f),
              ),
            ),
          ),
      ],
    );
  }
}
