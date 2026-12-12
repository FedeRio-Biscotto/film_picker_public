import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/genre.dart';
import '../models/history_entry.dart';
import '../models/movie.dart';
import '../models/saved_filter.dart';
import '../services/filter_stats_service.dart';
import '../services/movie_service.dart';
import 'app_controller.dart';

/// Controller della Modalità 1 — "Film random in base ai tuoi gusti".
///
/// Flusso: imposta i filtri → "Scegli un film" → il servizio restituisce i
/// candidati (una pagina discover ≈ 20 film, tenuti in memoria come pool) →
/// ne vengono mostrati [displayCount] (1..10) → "Rigira" pesca dal pool SENZA
/// nuove chiamate TMDB; il servizio viene interpellato di nuovo solo se il
/// pool è esaurito o i filtri cambiano (nuovo [discover]).
///
/// Ogni film mostrato viene registrato nella cronologia (ultimi 5, upsert
/// per tmdb_id). Le azioni sulle liste (preferiti / da vedere) sono toggle:
/// ricliccare rimuove il film dalla lista.
///
/// Gestisce anche la lista "da vedere" (sorgente del filtro automatico
/// "Dalla mia lista") e i filtri salvati dall'utente.
class RandomController extends ChangeNotifier {
  final AppController app;

  RandomController(this.app);

  List<Genre> genres = [];

  /// Generi selezionati per la ricerca. Il dropdown dell'UI ne tiene al
  /// massimo uno; il filtro automatico "Dalla mia lista" può portarne fino
  /// a 3 e TUTTI arrivano alla query del servizio (OR lato TMDB).
  List<int> genreIds = [];

  /// Vista "semplice" dei generi per l'UI: primo della lista o null.
  /// Per cambiare selezione usare [setGenre].
  int? get genreId => genreIds.isEmpty ? null : genreIds.first;

  /// Numero di filtri attivi nel pannello "Filtri" (durata, anno, voto
  /// minimo): è il contatore del badge sulla card. Il genere ha il suo
  /// dropdown già visibile e non conta in questo badge.
  int get activeFiltersCount {
    var n = 0;
    if (minRuntime != null || maxRuntime != null) n++;
    if (minYear != null || maxYear != null) n++;
    if (minRating > 0) n++;
    return n;
  }

  int? minYear;
  int? maxYear;
  int? minRuntime;
  int? maxRuntime;
  double minRating = 0;

  /// Checkbox "Includi anche i film già visti" (default OFF): da OFF la
  /// ricerca esclude i film visti dai candidati. Fa parte dei filtri salvati.
  bool includeWatched = false;

  /// Checkbox "sorgente": se una delle due è attiva, "Scegli un film"
  /// estrae a caso dalle liste salvate nel database (preferiti e/o "da
  /// vedere", unione senza duplicati) applicando i filtri attivi
  /// localmente, invece di interrogare il servizio remoto. Fanno parte dei
  /// filtri salvati.
  bool pickFromFavorites = false;
  bool pickFromWatchlist = false;

  /// "Quanti film mostrare" (1..10, default 1). Fa parte dei filtri salvati.
  int displayCount = 1;

  /// Preferiti: la fonte unica di verità è [AppController.favorites] (liste
  /// condivise tra modalità). Qui è solo un alias read-only per la UI.
  List<Movie> get favorites => app.favorites;

  /// Lista "da vedere": sorgente del filtro automatico "Dalla mia lista".
  /// Fonte unica di verità: [AppController.watchlist].
  List<Movie> get watchlist => app.watchlist;

  /// Filtri salvati manualmente. Il filtro automatico "Dalla mia lista" NON
  /// vive qui: è sempre ricalcolato da [watchlist] (campo [autoFilter]) e la
  /// UI lo mostra in cima all'elenco, non eliminabile né rinominabile.
  List<SavedFilter> savedFilters = [];

  /// Filtro automatico calcolato dall'UNIONE di preferiti e lista "da
  /// vedere" (senza duplicati); null se l'unione ha meno di
  /// [FilterStatsService.minMovies] film.
  SavedFilter? autoFilter;

  /// Film nell'unione Preferiti + Guarda più tardi (sorgente del filtro
  /// automatico): la UI lo mostra nel riepilogo "Calcolato da: ...".
  int autoFilterSourceCount = 0;

  /// True quando la ricerca ha trovato candidati ma TUTTI sono stati esclusi
  /// perché già visti: la UI mostra un messaggio dedicato invece del
  /// generico "nessun candidato".
  bool allCandidatesWatched = false;

  /// True quando l'estrazione dalle liste salvate non ha trovato nessun
  /// film coerente con i filtri attivi: la UI mostra il messaggio dedicato
  /// "Nessun film nelle tue liste con questi filtri".
  bool listEmpty = false;

  /// Tutti i candidati trovati (pool di riferimento): servono al contatore
  /// "N candidati", al top-up da TMDB e al fallback offline.
  List<Movie> suggestions = [];

  /// Film in vetrina (al massimo [displayCount]): uno per card, ciascuno con
  /// le proprie azioni. [current] resta la vista "semplice" (il primo).
  List<Movie> results = [];
  Movie? get current => results.isEmpty ? null : results.first;

  bool loading = false;
  String? error;

  /// Errore del caricamento iniziale (generi, preferiti, filtri salvati,
  /// lista "da vedere"), tenuto separato da [error] (che riguarda discover)
  /// così la UI può offrire il Riprova giusto.
  String? initError;

  /// True dopo il primo discover completato con successo: distingue
  /// "non ancora cercato" da "cercato senza candidati".
  bool searched = false;

  final _rng = Random();
  static const _filterStats = FilterStatsService();

  /// Candidati non ancora in vetrina ( pesca顺序): [discover] lo riempie e
  /// lo mescola, "Rigira" pesca in testa senza nuove chiamate TMDB.
  final List<Movie> _pool = [];

  /// Quanti film tenere in cronologia (gli ultimi 5 estratti).
  static const int _historyKeep = 5;

  Future<void> loadGenres() async {
    try {
      genres = await app.service.genres();
      initError = null;
    } catch (e) {
      initError = e is MovieServiceException
          ? e.message
          : 'Errore nel caricare i generi: $e';
    }
    notifyListeners();
  }

  Future<void> loadFavorites() async {
    try {
      await app.loadFavorites();
      _ricalcolaAutoFilter();
      initError = null;
    } catch (e) {
      initError = 'Errore nel caricare i preferiti: $e';
    }
    notifyListeners();
  }

  Future<void> loadSavedFilters() async {
    try {
      savedFilters = await app.db.getSavedFilters();
      initError = null;
    } catch (e) {
      initError = 'Errore nel caricare i filtri salvati: $e';
    }
    notifyListeners();
  }

  /// Carica la lista "da vedere" e ricalcola il filtro automatico
  /// "Dalla mia lista" (vive in memoria: niente copia su disco da invalidare
  /// a ogni modifica della lista). Il filtro si calcola sull'UNIONE di
  /// preferiti e lista "da vedere".
  Future<void> loadWatchlist() async {
    try {
      await app.loadWatchlist();
      _ricalcolaAutoFilter();
      initError = null;
    } catch (e) {
      initError = 'Errore nel caricare la lista "da vedere": $e';
    }
    notifyListeners();
  }

  /// Ricalcola il filtro automatico "Dalla mia lista" dall'unione di
  /// preferiti e "da vedere" (dedup per titolo, prima occorrenza vince).
  /// Va chiamato dopo OGNI modifica a una delle due liste: così il filtro
  /// non resta mai stale rispetto ai dati salvati.
  void _ricalcolaAutoFilter() {
    final union = <String, Movie>{};
    for (final m in favorites) {
      union.putIfAbsent(m.title, () => m);
    }
    for (final m in watchlist) {
      union.putIfAbsent(m.title, () => m);
    }
    autoFilterSourceCount = union.length;
    autoFilter = _filterStats.compute(union.values.toList());
  }

  /// Riprova il caricamento iniziale (generi, preferiti, filtri, da vedere).
  Future<void> reloadInit() async {
    await loadGenres();
    await loadFavorites();
    await loadSavedFilters();
    await loadWatchlist();
  }

  /// Generazione dell'ultima richiesta discover: se ne parte un'altra
  /// (doppio tap su "Scegli"), i risultati della richiesta più vecchia
  /// vengono scartati invece di sovrascrivere quelli nuovi.
  int _discoverGen = 0;

  /// Applica i filtri e recupera i candidati coerenti. Con una delle due
  /// checkbox "sorgente" attiva (_discoverDalleListe) estrae dalle liste
  /// salvate nel database; altrimenti interroga il servizio (TMDB/mock).
  /// Click ripetuti durante una richiesta in corso: ignorati.
  Future<void> discover() async {
    if (loading) return;
    final gen = ++_discoverGen;
    loading = true;
    error = null;
    listEmpty = false;
    notifyListeners();
    try {
      if (pickFromFavorites || pickFromWatchlist) {
        await _discoverDalleListe();
      } else {
        await _discoverDaServizio(gen);
      }
    } catch (e) {
      if (gen != _discoverGen) return;
      // Offline con pool locale: se ci sono già candidati in memoria si
      // continua a usarli invece di interrompere l'utente con un errore.
      final poolLocale = suggestions.isNotEmpty;
      if (e is MovieServiceException) {
        if (!poolLocale) error = e.message;
      } else {
        // Errore inatteso (es. decode/encoding): in UI solo un invito breve
        // al riprova; il dettaglio completo — che può contenere JSON o
        // stack trace — va nei log, non a schermo.
        debugPrint('RandomController.discover: errore inatteso: $e');
        if (!poolLocale) error = 'Impossibile recuperare i film, riprova.';
      }
      if (!poolLocale) {
        suggestions = [];
        _pool.clear();
        results = [];
        allCandidatesWatched = false;
      }
    }
    if (gen != _discoverGen) return;
    loading = false;
    notifyListeners();
  }

  /// Ricerca sul servizio remoto con i filtri correnti. Se l'esclusione dei
  /// film visti (P2-2) svuota i candidati, riprova con pagine diverse:
  /// massimo 5 tentativi complessivi (1 iniziale + 4 retry), pagina casuale
  /// tra 1 e 500 — il limite di pagine che TMDB espone per discover. Il
  /// client si ferma comunque a total_pages: una pagina oltre la fine
  /// risponde con risultati vuoti e il ciclo si chiude da solo.
  Future<void> _discoverDaServizio(int gen) async {
    var risultato = await _cerca(startPage: 1);
    if (gen != _discoverGen) return; // richiesta superata: scarta.
    var candidati = _escludiVisti(risultato);
    var tentativi = 0;
    while (candidati.isEmpty &&
        !includeWatched &&
        risultato.isNotEmpty &&
        tentativi < 4) {
      if (gen != _discoverGen) return;
      tentativi++;
      risultato = await _cerca(startPage: 1 + _rng.nextInt(500));
      if (gen != _discoverGen) return;
      candidati = _escludiVisti(risultato);
    }
    suggestions = candidati;
    allCandidatesWatched =
        suggestions.isEmpty && !includeWatched && risultato.isNotEmpty;
    _riempiPool(candidati);
    results = [];
    searched = true;
    await _fillQueue(record: true);
  }

  /// Estrazione dalle liste salvate: unione di preferiti e/o "da vedere"
  /// senza duplicati, filtri attivi applicati localmente sui dati già nel
  /// database e esclusione dei film visti se la checkbox omonima è OFF.
  /// Nessuna chiamata al servizio remoto.
  Future<void> _discoverDalleListe() async {
    final union = <String, Movie>{};
    if (pickFromFavorites) {
      for (final m in favorites) {
        union.putIfAbsent(m.title, () => m);
      }
    }
    if (pickFromWatchlist) {
      for (final m in watchlist) {
        union.putIfAbsent(m.title, () => m);
      }
    }
    // Completa i runtime mancanti PRIMA di filtrare: il filtro durata non
    // deve scartare in silenzio (o col valore sbagliato) i film senza durata
    // salvata. Richieste a gruppi di 4, con cache e salvataggio su SQLite.
    var candidati = await _arricchisciRuntimeBatch(union.values.toList());
    candidati = candidati.where(_rispettaFiltri).toList();
    if (!includeWatched) {
      candidati = candidati.where((m) => !app.isWatched(m)).toList();
    }
    allCandidatesWatched = false;
    listEmpty = candidati.isEmpty;
    suggestions = candidati;
    _riempiPool(candidati);
    results = [];
    searched = true;
    await _fillQueue(record: true);
  }

  /// Fix b: completa i runtime mancanti dei film delle liste locali prima di
  /// applicare i filtri. Le liste salvate non sempre hanno il runtime, quindi
  /// un film potrebbe essere scartato dal filtro durata solo perché il valore
  /// manca. Richieste a gruppi di 4 (per non bombardare TMDB), con cache
  /// snapshot e salvataggio su SQLite. Restituisce la lista con i runtime
  /// recuperati; i film che restano senza durata li tiene tali (il filtro
  /// durata li esclude, come prima — non li force con un valore sbagliato).
  Future<List<Movie>> _arricchisciRuntimeBatch(List<Movie> movies) async {
    final daArricchire = <Movie>[
      for (final m in movies)
        if (m.durationMinutes == null && !m.isMock && m.id != null) m
    ];
    if (daArricchire.isEmpty) return movies;
    final runtimePerId = <int, int>{};
    for (var i = 0; i < daArricchire.length; i += 4) {
      final batch = daArricchire.sublist(i, min(i + 4, daArricchire.length));
      final risultati =
          await Future.wait(batch.map((m) => app.ensureMovieSnapshot(m)));
      for (var j = 0; j < batch.length; j++) {
        final r = risultati[j];
        if (r != null) runtimePerId[batch[j].id!] = r;
      }
    }
    if (runtimePerId.isEmpty) return movies;
    return [
      for (final m in movies)
        runtimePerId[m.id] != null
            ? m.copyWith(durationMinutes: runtimePerId[m.id])
            : m
    ];
  }

  /// Riga il pool di pesca con i candidati (mescolati: l'ordine di estrazione
  /// è casuale e senza duplicati finché il pool dura).
  void _riempiPool(List<Movie> candidati) {
    _pool
      ..clear()
      ..addAll(candidati)
      ..shuffle(_rng);
  }

  /// Un film della lista rispetta i filtri correnti? Generi (OR), durata,
  /// anni e voto minimo, come nel discover remoto. Un film senza durata o
  /// senza anno non può soddisfare il relativo filtro attivo.
  bool _rispettaFiltri(Movie m) {
    if (genreIds.isNotEmpty && !genreIds.any((g) => m.genreIds.contains(g))) {
      return false;
    }
    // Locali: i campi pubblici int? non vengono promossi dopo il null-check
    // (field promotion solo per campi privati/locali), quindi il confronto
    // diretto darebbe "int? non assegnabile a num".
    final minDur = minRuntime;
    final maxDur = maxRuntime;
    final minAnno = minYear;
    final maxAnno = maxYear;
    if (minDur != null &&
        (m.durationMinutes == null || m.durationMinutes! < minDur)) {
      return false;
    }
    if (maxDur != null &&
        (m.durationMinutes == null || m.durationMinutes! > maxDur)) {
      return false;
    }
    if (minAnno != null && m.year < minAnno) return false;
    if (maxAnno != null && m.year > maxAnno) return false;
    if (minRating > 0 && m.rating < minRating) return false;
    return true;
  }

  /// Completa la vetrina fino a [displayCount] pescando dal pool (in testa:
  /// il mescolamento iniziale garantisce casualità e nessun duplicato).
  /// [record] = registra in cronologia i film appena mostrati (le estrazioni
  /// vere; il cambio di "Quanti film mostrare" non è un'estrazione). La
  /// registrazione è awaitata: dopo che discover()/nextSuggestion() finiscono
  /// la cronologia è già aggiornata (niente race per chi la legge subito).
  Future<void> _fillQueue({required bool record}) async {
    final added = <Movie>[];
    while (results.length < displayCount && _pool.isNotEmpty) {
      final m = _pool.removeAt(0);
      results.add(m);
      added.add(m);
    }
    if (record && added.isNotEmpty) {
      await _recordExtraction(added);
    }
    // Le card di discover non hanno il runtime: arricchiscile in background.
    _arricchisciVetrina();
  }

  /// Arricchisce il runtime dei film in vetrina in background: discover non
  /// lo include, quindi lo recuperiamo da /movie/{id} con cache (nessuna
  /// chiamata doppia, guard in AppController) e aggiorniamo il chip senza
  /// bloccare l'interfaccia. Best-effort: un errore lascia il film senza chip.
  void _arricchisciVetrina() {
    for (final m in List.of(results)) {
      if (m.durationMinutes == null && !m.isMock && m.id != null) {
        unawaited(_arricchisciFilmInVetrina(m));
      }
    }
  }

  Future<void> _arricchisciFilmInVetrina(Movie m) async {
    final runtime = await app.ensureMovieSnapshot(m);
    if (runtime == null) return;
    final idx =
        results.indexWhere((x) => x.id == m.id && x.durationMinutes == null);
    if (idx >= 0) {
      results[idx] = results[idx].copyWith(durationMinutes: runtime);
      notifyListeners();
    }
  }

  /// Cronologia (P5): ogni film estratto viene registrato in history con il
  /// suo tmdb_id; addHistory fa upsert (se il film c'è già aggiorna la data
  /// invece di duplicarlo) e la tabella viene ridotta agli ultimi
  /// [_historyKeep] film. Best-effort: la cronologia non deve mai rompere
  /// l'estrazione.
  Future<void> _recordExtraction(List<Movie> films) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      for (final m in films) {
        await app.db.addHistory(HistoryEntry(
          movieTitle: m.title,
          mode: 'random',
          detail:
              m.genreNames.isNotEmpty ? m.genreNames.join(', ') : 'Film random',
          pickedAt: now,
          tmdbId: m.id,
        ));
      }
      await app.db.trimHistory(keep: _historyKeep);
    } catch (e) {
      debugPrint('RandomController: errore nel registrare la cronologia: $e');
    }
  }

  /// Una chiamata discover con i filtri correnti.
  Future<List<Movie>> _cerca({int startPage = 1}) => app.service.discover(
        genreIds: genreIds.isEmpty ? null : genreIds,
        minYear: minYear,
        maxYear: maxYear,
        minRuntime: minRuntime,
        maxRuntime: maxRuntime,
        minRating: minRating > 0 ? minRating : null,
        limit: 20,
        startPage: startPage,
      );

  /// Applica l'esclusione dei film già visti (solo se la checkbox è OFF).
  List<Movie> _escludiVisti(List<Movie> movies) => includeWatched
      ? List.of(movies)
      : movies.where((m) => !app.isWatched(m)).toList();

  /// "Rigira": sostituisce i film in vetrina con i prossimi del pool, SENZA
  /// nuove chiamate TMDB quando il pool ha ancora candidati. Pool esaurito
  /// (ricerca sul servizio) → top-up da TMDB con pagine casuali; ancora
  /// vuoto → rimescolamento dei candidati già trovati, esclusi i film in
  /// vetrina (ciclo che riparte: meglio una ripetizione che il blocco).
  Future<void> nextSuggestion() async {
    if (loading) return;
    if (results.isEmpty && suggestions.isEmpty) return;
    final fromLists = pickFromFavorites || pickFromWatchlist;
    if (!fromLists && _pool.isEmpty && suggestions.isNotEmpty) {
      loading = true;
      notifyListeners();
      await _topUpPool();
      loading = false;
    }
    if (_pool.isEmpty && suggestions.isNotEmpty) {
      _pool
        ..clear()
        ..addAll(suggestions.where((m) => !results.contains(m)))
        ..shuffle(_rng);
      if (_pool.isEmpty) {
        // Nessun candidato diverso da quelli in vetrina: niente da rigirare.
        notifyListeners();
        return;
      }
    }
    results = [];
    await _fillQueue(record: true);
    notifyListeners();
  }

  /// Arricchisce il pool da TMDB quando è esaurito: massimo 3 tentativi con
  /// pagina casuale (1..500), dedup contro i candidati già trovati ed esclusi
  /// i film visti. Un errore (offline, rate-limit) ferma il top-up: il pool
  /// attuale resta e la UI può comunque rimescolare.
  Future<void> _topUpPool() async {
    final seen = <String>{for (final m in suggestions) _filmKey(m)};
    var tentativi = 0;
    while (_pool.isEmpty && tentativi < 3) {
      tentativi++;
      try {
        final pagina = await _cerca(startPage: 1 + _rng.nextInt(500));
        final nuovi =
            _escludiVisti(pagina).where((m) => seen.add(_filmKey(m))).toList();
        if (nuovi.isEmpty) continue;
        suggestions = [...suggestions, ...nuovi];
        nuovi.shuffle(_rng);
        _pool.addAll(nuovi);
      } catch (e) {
        debugPrint('RandomController: top-up del pool fallito: $e');
        return;
      }
    }
  }

  /// Chiave di dedup di un film: tmdb_id per i film reali, titolo come
  /// fallback (mock o righe senza id).
  static String _filmKey(Movie m) =>
      (m.id != null && m.id! >= 0) ? 'id:${m.id}' : 't:${m.title}';

  /// "Rigira" ha senso quando c'è qualcosa in vetrina e più di un candidato:
  /// con un solo candidato non c'è niente da rigirare.
  bool get canRigira =>
      !loading && results.isNotEmpty && suggestions.length > 1;

  /// "Quanti film mostrare" (1..10, default 1). Cambiarlo non fa nuove
  /// chiamate: la vetrina viene tagliata o completata dal pool in memoria.
  void setDisplayCount(int value) {
    final n = value.clamp(1, 10);
    if (n == displayCount) return;
    displayCount = n;
    if (results.length > n) {
      results = results.take(n).toList();
    } else {
      _fillQueue(record: false);
    }
    notifyListeners();
  }

  // --- Azioni sulle liste (toggle: ricliccare rimuove) ---
  //
  // La logica vive in [AppController] (liste preferiti/"da vedere" condivise
  // tra Modalità 1, Coppie e Serata tra amici). Qui solo delega + ricalcolo
  // del filtro automatico "Dalla mia lista" + notify per la UI della Modalità 1.

  /// Il film è nei preferiti?
  bool isFavorite(Movie movie) => app.isFavorite(movie);

  /// Il film è in "da vedere"?
  bool isInWatchlist(Movie movie) => app.isInWatchlist(movie);

  /// "Preferiti": aggiunge il film se manca, lo toglie se c'è già.
  Future<void> toggleFavorite(Movie movie) async {
    await app.toggleFavorite(movie);
    _ricalcolaAutoFilter();
    notifyListeners();
  }

  /// "Da vedere": aggiunge il film alla lista se manca, lo toglie se c'è già.
  /// Ricalcola il filtro automatico "Dalla mia lista".
  Future<void> toggleWatchlist(Movie movie) async {
    await app.toggleWatchlist(movie);
    _ricalcolaAutoFilter();
    notifyListeners();
  }

  // --- Filtri salvati ---

  /// Salva la combinazione di filtri corrente con il nome [name] (incluso
  /// "Quanti film mostrare"). Se esiste già un filtro con lo stesso nome,
  /// viene sostituito.
  Future<void> saveCurrentFilter(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    for (final f in savedFilters.where((f) => f.name == trimmed)) {
      final id = f.id;
      if (id != null) await app.db.deleteSavedFilter(id);
    }
    await app.db.addSavedFilter(SavedFilter(
      name: trimmed,
      genreIds: genreIds,
      runtimeMin: minRuntime,
      runtimeMax: maxRuntime,
      yearFrom: minYear,
      yearTo: maxYear,
      minRating: minRating,
      includeWatched: includeWatched,
      pickFromFavorites: pickFromFavorites,
      pickFromWatchlist: pickFromWatchlist,
      resultsCount: displayCount,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
    await loadSavedFilters();
  }

  Future<void> renameSavedFilter(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await app.db.renameSavedFilter(id, trimmed);
    await loadSavedFilters();
  }

  Future<void> deleteSavedFilter(int id) async {
    await app.db.deleteSavedFilter(id);
    await loadSavedFilters();
  }

  /// Applica un filtro salvato (manuale o automatico) allo stato corrente,
  /// incluso "Quanti film mostrare". La UI sincronizza i propri controller
  /// di testo dopo questa chiamata.
  void applySavedFilter(SavedFilter filter) {
    genreIds = filter.genreIds;
    minYear = filter.yearFrom;
    maxYear = filter.yearTo;
    minRuntime = filter.runtimeMin;
    maxRuntime = filter.runtimeMax;
    minRating = filter.minRating;
    includeWatched = filter.includeWatched;
    pickFromFavorites = filter.pickFromFavorites;
    pickFromWatchlist = filter.pickFromWatchlist;
    displayCount = filter.resultsCount.clamp(1, 10);
    notifyListeners();
  }

  /// Aggiorna la checkbox "Includi anche i film già visti".
  void setIncludeWatched(bool value) {
    if (includeWatched == value) return;
    includeWatched = value;
    notifyListeners();
  }

  /// Seleziona un singolo genere dal dropdown (null = tutti i generi):
  /// sostituisce l'intera selezione [genreIds].
  void setGenre(int? id) {
    genreIds = id == null ? const [] : [id];
    notifyListeners();
  }

  /// Checkbox "Scegli dai preferiti": attiva l'estrazione dalle liste.
  void setPickFromFavorites(bool value) {
    if (pickFromFavorites == value) return;
    pickFromFavorites = value;
    notifyListeners();
  }

  /// Checkbox "Scegli dai guarda più tardi": attiva l'estrazione dalle liste.
  void setPickFromWatchlist(bool value) {
    if (pickFromWatchlist == value) return;
    pickFromWatchlist = value;
    notifyListeners();
  }

  void reset() {
    genreIds = [];
    minYear = null;
    maxYear = null;
    minRuntime = null;
    maxRuntime = null;
    minRating = 0;
    includeWatched = false;
    pickFromFavorites = false;
    pickFromWatchlist = false;
    displayCount = 1;
    allCandidatesWatched = false;
    listEmpty = false;
    suggestions = [];
    _pool.clear();
    results = [];
    error = null;
    initError = null;
    searched = false;
    notifyListeners();
  }
}
