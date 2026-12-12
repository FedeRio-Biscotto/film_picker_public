import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/genre.dart';
import '../models/movie.dart';
import '../services/movie_service.dart';
import 'app_controller.dart';

/// Controller della Modalità 3 — "Couples film".
///
/// Due liste (Lei/Lui, rinominabili) + vista "Entrambi". L'aggiunta di un
/// film vale per ENTRAMBE le liste (operazione unica e atomica lato database:
/// il film compare in tutte e due, saltando quelle che lo contengono già).
/// L'estrazione casuale prende i film della lista selezionata (o di entrambe),
/// filtrati per genere se richiesto.
class CouplesController extends ChangeNotifier {
  final AppController app;

  CouplesController(this.app);

  List<Map<String, dynamic>> profiles = [];
  int selectedProfileId = 0; // 0 = Lei, 1 = Lui; -1 = Entrambi
  int? genreFilterId;
  List<Movie> films = [];
  List<Genre> genres = [];
  Movie? current;
  bool loading = false;
  String? error;

  /// Errore dedicato al caricamento dei generi (il filtro genere non deve
  /// condividere [error] con liste/profili: sono fallimenti indipendenti).
  String? genresError;

  final _rng = Random();

  Future<void> loadProfiles() async {
    try {
      profiles = await app.db.getCoupleProfiles();
      if (profiles.isEmpty) {
        profiles = [
          {'id': 0, 'name': 'Lei'},
          {'id': 1, 'name': 'Lui'},
        ];
      }
      error = null;
    } catch (e) {
      error = 'Errore nel caricare i profili: $e';
    }
    notifyListeners();
  }

  Future<List<Movie>> filmsFor(int profileId) async {
    return app.db.getCoupleFilms(profileId);
  }

  /// Generazione dell'ultima richiesta loadFilms (scarta risposte vecchie
  /// se l'utente cambia profilo mentre il caricamento è in corso).
  int _loadGen = 0;

  Future<void> loadFilms() async {
    final gen = ++_loadGen;
    loading = true;
    error = null;
    notifyListeners();
    try {
      List<Movie> result;
      if (selectedProfileId == -1) {
        final a = await app.db.getCoupleFilms(0);
        final b = await app.db.getCoupleFilms(1);
        // Le due liste sono sincronizzate (aggiunta/rimozione valgono per
        // entrambi): unendo le due letture lo stesso film comparirebbe due
        // volte nel pool di estrazione — si deduplica per tmdb_id (o titolo).
        final seen = <String>{};
        result = [...a, ...b]
            .where(
                (m) => seen.add(m.id != null ? 'id:${m.id}' : 't:${m.title}'))
            .toList();
      } else {
        result = await app.db.getCoupleFilms(selectedProfileId);
      }
      if (gen != _loadGen) return; // profilo cambiato durante il caricamento.
      films = result;
    } catch (e) {
      if (gen != _loadGen) return;
      error = 'Errore nel caricare i film: $e';
      films = [];
    }
    if (gen != _loadGen) return;
    loading = false;
    notifyListeners();
  }

  Future<void> loadGenres() async {
    try {
      genres = await app.service.genres();
      genresError = null;
    } catch (e) {
      genresError = e is MovieServiceException
          ? e.message
          : 'Errore nel caricare i generi: $e';
    }
    notifyListeners();
  }

  Future<void> renameProfile(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await app.db.saveCoupleProfile(id, trimmed);
    await loadProfiles();
  }

  /// Imposta il filtro genere opzionale.
  void setGenreFilter(int? id) {
    genreFilterId = id;
    notifyListeners();
  }

  /// Seleziona la lista visualizzata (0/1, -1 = Entrambi). Setter dedicato
  /// con notifyListeners: il banner "Stasera tocca a..." e la UI si
  /// aggiornano subito al cambio selezione (P1), senza aspettare il
  /// termine del caricamento dei film.
  void selectProfile(int id) {
    if (selectedProfileId == id) return;
    selectedProfileId = id;
    notifyListeners();
    loadFilms();
  }

  /// Testo del banner "Stasera tocca a...": legato alla lista SELEZIONATA,
  /// non alla rotazione giornaliera (rimossa insieme al veto). In vista
  /// "Entrambi" la scelta è di entrambi.
  String get turnText {
    if (selectedProfileId == -1) return 'Stasera tocca a entrambi';
    return 'Stasera tocca a ${profileName(selectedProfileId)}';
  }

  /// Aggiunge un film alle liste DI ENTRAMBI i profili (operazione atomica
  /// lato database): una sola azione, il film compare in entrambe le liste.
  /// Le liste che lo contengono già (dedup per tmdb_id o titolo) sono
  /// saltate: nessun duplicato.
  Future<void> addFilm(Movie movie) async {
    await app.db.addCoupleMovieToBoth(movie);
    // Il runtime non arriva con discover: recuperiamolo in background e
    // salviamo lo snapshot + allineiamo le liste (best-effort, non blocca
    // l'azione utente).
    unawaited(app.ensureMovieSnapshot(movie));
    await loadFilms();
  }

  /// Rimuove un film da ENTRAMBE le liste: la rimozione è coerente per
  /// entrambi i profili (operazione atomica lato database).
  Future<void> removeFilm(Movie movie) async {
    await app.db
        .removeCoupleMovieFromBoth(tmdbId: movie.id, title: movie.title);
    await loadFilms();
  }

  /// Svuota ENTRAMBE le liste couple (operazione unica, coerente con la
  /// rimozione singola che vale per entrambi).
  Future<void> clearList() async {
    await app.db.clearCoupleFilmsAll();
    await loadFilms();
  }

  /// Il film corrente è in "da vedere"? (stato del pulsante, letto dalla
  /// fonte unica di verità in [AppController]).
  bool isCurrentInWatchlist() {
    final film = current;
    return film != null && app.isInWatchlist(film);
  }

  /// "Da vedere" sulla scelta corrente: stesso widget e stessa logica di
  /// Film random (toggle su [AppController], che è la fonte unica delle
  /// liste). Al posto del vecchio pulsante "Conferma", che registrava la
  /// scelta nella cronologia della serata: rimossa per scelta esplicita.
  Future<void> toggleWatchlistCurrent() async {
    final film = current;
    if (film == null) return;
    await app.toggleWatchlist(film);
    notifyListeners();
  }

  /// Film candidati per l'estrazione: lista selezionata (o entrambe),
  /// filtrata per genere se richiesto.
  List<Movie> get candidates {
    if (genreFilterId == null) return films;
    return films.where((m) => m.genreIds.contains(genreFilterId)).toList();
  }

  /// Estrazione casuale dalla lista corrente, con filtro opzionale.
  void extractRandom() {
    final pool = candidates;
    if (pool.isEmpty) {
      current = null;
      notifyListeners();
      return;
    }
    current = pool[_rng.nextInt(pool.length)];
    notifyListeners();
    _arricchisciCurrent();
  }

  /// "Rigira": estrae un film diverso da quello corrente.
  void nextExtraction() {
    final pool = candidates;
    if (pool.length <= 1) {
      current = pool.isNotEmpty ? pool.first : null;
      notifyListeners();
      _arricchisciCurrent();
      return;
    }
    final others = pool.where((m) => m.title != current?.title).toList();
    current = others.isEmpty
        ? pool[_rng.nextInt(pool.length)]
        : others[_rng.nextInt(others.length)];
    notifyListeners();
    _arricchisciCurrent();
  }

  /// Arricchisce il runtime del film corrente in background: le card di
  /// estrazione provengono dalle liste locali (che spesso non hanno il
  /// runtime), quindi lo recuperiamo da /movie/{id} con cache e aggiorniamo la
  /// card e la lista senza bloccare. Best-effort: un errore lascia il film
  /// senza chip.
  void _arricchisciCurrent() {
    final m = current;
    if (m == null || m.durationMinutes != null || m.isMock || m.id == null) {
      return;
    }
    unawaited(_arricchisciFilm(m));
  }

  Future<void> _arricchisciFilm(Movie m) async {
    final runtime = await app.ensureMovieSnapshot(m);
    if (runtime == null) return;
    if (current != null &&
        current!.id == m.id &&
        current!.durationMinutes == null) {
      current = current!.copyWith(durationMinutes: runtime);
    }
    final idx =
        films.indexWhere((x) => x.id == m.id && x.durationMinutes == null);
    if (idx >= 0) {
      films[idx] = films[idx].copyWith(durationMinutes: runtime);
    }
    notifyListeners();
  }

  String get profileLabel {
    if (selectedProfileId == -1) return 'Entrambi';
    final p = profiles.where((p) => p['id'] == selectedProfileId).toList();
    if (p.isEmpty) return 'Profilo';
    return p.first['name'] as String;
  }

  /// Nome del profilo con id (per etichette).
  String profileName(int id) {
    final p = profiles.where((p) => p['id'] == id).toList();
    return p.isEmpty ? 'Profilo $id' : p.first['name'] as String;
  }
}
