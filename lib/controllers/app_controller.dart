import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/movie.dart';
import '../models/watched_item.dart';
import '../services/cached_movie_service.dart';
import '../services/movie_service.dart';
import '../services/database_factory.dart';
import '../utils/api_key.dart';

/// Controller condiviso: stato dell'app (chiave API, mock) e istanza DB.
/// E' l'unico oggetto che tocca direttamente la persistenza e la creazione
/// del servizio film; i controller per-modalità leggono da qui.
///
/// La chiave API è persistita in secure storage (keychain/DPAPI), NON nel
/// database in chiaro. Il flag `force_mock` resta nel DB locale: non è
/// sensibile.
class AppController extends ChangeNotifier {
  final AppDatabase db;

  /// Servizio opzionale iniettabile (test): se presente ha la priorità sul
  /// servizio creato da chiave API / flag mock.
  final MovieService? _injectedService;

  AppController(this.db, {MovieService? service}) : _injectedService = service;

  final FlutterSecureStorage _secure = const FlutterSecureStorage();

  String apiKey = '';
  bool forceMock = false;
  bool initialized = false;

  /// Tema dell'app (chiaro/scuro/sistema). Persistito nel DB con la chiave
  /// 'theme_mode'; i valori sconosciuti o assenti cadono su [ThemeMode.system].
  ThemeMode themeMode = ThemeMode.system;

  /// Tutorial in-app attivo: al primo avvio post-installazione è ON (default).
  /// Va a OFF quando l'utente preme l'ultimo "Ok" o "Salta tutorial"; se
  /// l'app si chiude a metà resta ON e riparte dal primo passo. Persistito
  /// nel DB con la chiave 'tutorial_enabled'.
  bool tutorialEnabled = true;

  /// Film già visti (caricati in [init], aggiornati da [markWatched] /
  /// [removeWatchedItem]). shared tra modalità: la Modalità 1 li esclude dai
  /// candidati, il dettaglio film mostra lo stato.
  List<WatchedItem> watched = [];

  /// Impostato se la lettura del secure storage fallisce all'avvio: l'UI può
  /// mostrarlo per avvisare che la chiave potrebbe essere irraggiungibile.
  String? secureStorageError;

  /// Guard "in-flight" per il recupero runtime: evita chiamate doppie a
  /// /movie/{id} per lo stesso film quando più widget/controller lo richiedono
  /// concurrently (es. card mostrata + azione di salva insieme).
  final Map<int, Future<int?>> _runtimeInFlight = {};

  /// Istanza del servizio film, creata una sola volta e ricreata solo
  /// quando cambiano chiave API o flag mock (evita che la cache generi
  /// interna al client si perda ad ogni accesso e riduce il rischio di
  /// rate-limit TMDB).
  MovieService? _service;

  MovieService get service {
    final injected = _injectedService;
    if (injected != null) return injected;
    // Cache-aside (P4-1): il servizio creato da zero viene wrappato con la
    // cache su DB (prima si consulta il database, TMDB solo in caso di miss).
    // L'iniezione dai test resta invariata: niente cache su di essa.
    _service ??= CachedMovieService(
      db,
      createMovieService(apiKey: apiKey, forceMock: forceMock),
    );
    return _service!;
  }

  /// Nome del servizio attivo ("TMDB" o "Dati demo").
  String get serviceName => service.name;

  /// True se la chiave è presente (non vuota). La validità formale è
  /// controllata in [validateTmdbApiKey] prima del salvataggio.
  bool get hasApiKey => apiKey.trim().isNotEmpty;

  Future<void> init() async {
    // Lettura della chiave: su alcune piattaforme (es. Windows con DPAPI
    // compromesso) il secure storage può lanciare. In quel caso l'app non
    // deve morire all'avvio: si ripiega su modalità demo e si segnala.
    try {
      apiKey = await _secure.read(key: kSecureKeyName) ?? '';
    } catch (e) {
      apiKey = '';
      // Auto-riparazione: su Android la voce è cifrata con una chiave AES
      // avvolta dalla coppia RSA dell'AndroidKeyStore, che NON sopravvive a
      // disinstallazione/ripristino. Se i dati ripristinati da backup sono
      // incoerenti con la nuova chiave (BadPaddingException in decrypt) la
      // voce è illeggibile per sempre: la cancelliamo, così il salvataggio
      // successivo riparte pulito.
      var bonifica = false;
      try {
        await _secure.delete(key: kSecureKeyName);
        bonifica = true;
      } catch (_) {
        // Neppure la cancellazione è passata: l'errore resta grezzo.
      }
      secureStorageError = bonifica
          ? 'Impossibile leggere la chiave salvata (dati corrotti, ad es. '
              'ripristino da backup dopo una reinstallazione). La voce '
              'corrotta è stata rimossa: salva di nuovo la chiave API.'
          : 'Impossibile leggere la chiave salvata: $e';
    }
    if (apiKey.isEmpty && secureStorageError == null) {
      // Migrazione: chiave legacy salvata in chiaro nel DB (vecchia versione
      // dell'app) → spostala in secure storage e pulisci il DB.
      try {
        final legacy = (await db.getSetting('tmdb_api_key') ?? '').trim();
        if (legacy.isNotEmpty) {
          apiKey = legacy;
          await _secure.write(key: kSecureKeyName, value: legacy);
          await db.setSetting('tmdb_api_key', '');
        }
      } catch (_) {
        // DB legacy corrotto o non accessibile: si riparte senza chiave.
      }
    }
    try {
      forceMock = (await db.getSetting('force_mock') ?? 'false') == 'true';
    } catch (_) {
      forceMock = false;
    }
    try {
      themeMode = _parseThemeMode(await db.getSetting('theme_mode'));
    } catch (_) {
      themeMode = ThemeMode.system;
    }
    try {
      // Assente (primo avvio) → tutorial ON.
      tutorialEnabled =
          (await db.getSetting('tutorial_enabled') ?? 'true') == 'true';
    } catch (_) {
      tutorialEnabled = true;
    }
    try {
      watched = await db.getWatched();
    } catch (_) {
      watched = [];
    }
    try {
      favorites = await db.getFavorites();
    } catch (_) {
      favorites = [];
    }
    try {
      watchlist = await db.getWatchlist();
    } catch (_) {
      watchlist = [];
    }
    // Pulizia all'avvio: un film già visto non appartiene a "Da vedere"
    // (potrebbe esserci finito da una versione precedente, o essere stato
    // segnato visto da un'altra schermata). Si rimuove anche dal DB.
    try {
      final stale = watchlist.where(isWatched).toList();
      if (stale.isNotEmpty) {
        for (final m in stale) {
          final rowId = m.rowId;
          if (rowId != null) await db.removeWatchlistMovie(rowId);
        }
        watchlist = await db.getWatchlist();
      }
    } catch (_) {
      // DB non leggibile: si mantiene la lista caricata.
    }
    _service = null; // invalida eventuali cache stale
    initialized = true;
    notifyListeners();
  }

  /// Salva la chiave in secure storage. Passa [validateTmdbApiKey] come
  /// validazione base: se non valida, la chiave non viene salvata e viene
  /// lanciata una [FormatException] con il messaggio da mostrare in UI.
  Future<void> setApiKey(String key) async {
    final trimmed = key.trim();
    final error = validateTmdbApiKey(trimmed);
    if (error != null && trimmed.isNotEmpty) {
      throw FormatException(error);
    }
    apiKey = trimmed;
    if (apiKey.isEmpty) {
      await _secure.delete(key: kSecureKeyName);
    } else {
      await _secure.write(key: kSecureKeyName, value: apiKey);
    }
    // Il salvataggio è riuscito: l'eventuale errore di lettura iniziale
    // (voce corrotta bonificata in [init]) non è più rilevante.
    secureStorageError = null;
    _service = null; // invalida la cache del servizio
    notifyListeners();
  }

  /// Rimuove la chiave salvata.
  Future<void> clearApiKey() async {
    apiKey = '';
    await _secure.delete(key: kSecureKeyName);
    secureStorageError = null;
    _service = null;
    notifyListeners();
  }

  Future<void> setForceMock(bool value) async {
    forceMock = value;
    _service = null; // invalida la cache del servizio
    notifyListeners();
    try {
      await db.setSetting('force_mock', value ? 'true' : 'false');
    } catch (e) {
      // Persistenza non riuscita: ripristina il flag per coerenza UI/DB.
      forceMock = !value;
      _service = null;
      notifyListeners();
      throw Exception('Impostazione non salvata: $e');
    }
  }

  /// Parsing difensivo della chiave 'theme_mode': valore assente o
  /// sconosciuto → sistema (un'impostazione corrotta non deve far
  /// fallire l'avvio dell'app).
  static ThemeMode _parseThemeMode(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  /// Imposta il tema dell'app. Stesso pattern di [setForceMock]:
  /// aggiornamento ottimistico + notifyListeners, poi persistenza; se la
  /// persistenza fallisce il campo torna al valore precedente e viene
  /// lanciata un'eccezione da mostrare in UI.
  Future<void> setThemeMode(ThemeMode mode) async {
    final previous = themeMode;
    themeMode = mode;
    notifyListeners();
    try {
      await db.setSetting('theme_mode', mode.name);
    } catch (e) {
      // Persistenza non riuscita: ripristina il tema per coerenza UI/DB.
      themeMode = previous;
      notifyListeners();
      throw Exception('Impostazione non salvata: $e');
    }
  }

  /// Attiva/disattiva il tutorial in-app. Stesso pattern di [setForceMock]:
  /// aggiornamento ottimistico + notifyListeners, poi persistenza; se la
  /// persistenza fallisce il campo torna al valore precedente e viene
  /// lanciata un'eccezione da mostrare in UI.
  Future<void> setTutorialEnabled(bool value) async {
    final previous = tutorialEnabled;
    tutorialEnabled = value;
    notifyListeners();
    try {
      await db.setSetting('tutorial_enabled', value ? 'true' : 'false');
    } catch (e) {
      // Persistenza non riuscita: ripristina il flag per coerenza UI/DB.
      tutorialEnabled = previous;
      notifyListeners();
      throw Exception('Impostazione non salvata: $e');
    }
  }

  // --- Film "già visti" ---

  /// True se il film risulta già visto: match per tmdbId (film reali) o per
  /// titolo (fallback, anche per i film mock senza id TMDB).
  bool isWatched(Movie movie) {
    for (final w in watched) {
      if (movie.id != null && w.tmdbId == movie.id) return true;
      if (w.title == movie.title) return true;
    }
    return false;
  }

  /// La voce "già visto" corrispondente al film, se esiste (serve per
  /// rimuovere la riga giusta dal DB).
  WatchedItem? watchedFor(Movie movie) {
    for (final w in watched) {
      if (movie.id != null && w.tmdbId == movie.id) return w;
      if (w.title == movie.title) return w;
    }
    return null;
  }

  /// Segna il film come visto. No-op se già visto.
  ///
  /// Rimuove anche il film da "Da vedere": un film visto non resta nella
  /// lista (DB e cache in memoria), così i contatori delle schede si
  /// aggiornano subito.
  Future<void> markWatched(Movie movie) async {
    if (isWatched(movie)) return;
    await db.addWatched(WatchedItem(
      tmdbId: movie.id,
      title: movie.title,
      watchedAt: DateTime.now().millisecondsSinceEpoch,
    ));
    watched = await db.getWatched();
    await _rimuoviDaWatchlistSePresente(movie);
    notifyListeners();
    // Arricchimento snapshot in background (P7): il film appena salvato in
    // una lista entra in `movies` con il runtime recuperato una sola volta.
    unawaited(ensureMovieSnapshot(movie));
  }

  /// Rimuove il film da "Da vedere" (riga DB + cache) se presente.
  ///
  /// Legge dal DB invece di fidarsi solo della cache in memoria: la cache
  /// può essere vuota o stantia e la riga DB è la fonte di verità.
  Future<void> _rimuoviDaWatchlistSePresente(Movie movie) async {
    final List<Movie> righe;
    try {
      righe = await db.getWatchlist();
    } catch (_) {
      return;
    }
    final matches = righe.where((m) => _stessoFilm(m, movie)).toList();
    if (matches.isEmpty) return;
    for (final m in matches) {
      final rowId = m.rowId;
      if (rowId != null) await db.removeWatchlistMovie(rowId);
    }
    watchlist = await db.getWatchlist();
  }

  /// Toglie un film dai "già visti" (da riga DB).
  Future<void> removeWatchedItem(int rowId) async {
    await db.removeWatched(rowId);
    watched = await db.getWatched();
    notifyListeners();
  }

  // --- Liste condivise: preferiti e "da vedere" ---
  //
  // Fonte unica di verità per preferiti e "da vedere": usate da Random
  // (Modalità 1), Coppie e Serata tra amici. Vivevano prima solo in
  // RandomController; spostarle qui evita due cache in memoria che possono
  // divergere quando l'utente fa toggle da modalità diverse. Il DB resta la
  // persistenza; le liste sono solo la cache in memoria, letta/aggiornata qui.

  List<Movie> favorites = [];
  List<Movie> watchlist = [];

  Future<void> loadFavorites() async {
    try {
      favorites = await db.getFavorites();
    } catch (_) {
      favorites = [];
    }
    notifyListeners();
  }

  Future<void> loadWatchlist() async {
    try {
      watchlist = await db.getWatchlist();
    } catch (_) {
      watchlist = [];
    }
    notifyListeners();
  }

  /// Stesso film? tmdb_id per i reali, titolo come fallback (anche per i mock).
  static bool _stessoFilm(Movie a, Movie b) {
    if (a.id != null && b.id != null) return a.id == b.id;
    return a.title == b.title;
  }

  /// Il film è nei preferiti?
  bool isFavorite(Movie movie) => favorites.any((m) => _stessoFilm(m, movie));

  /// Il film è in "da vedere"?
  bool isInWatchlist(Movie movie) =>
      watchlist.any((m) => _stessoFilm(m, movie));

  /// "Preferiti": aggiunge il film se manca, lo toglie se c'è già. Mai due
  /// volte lo stesso film in lista.
  Future<void> toggleFavorite(Movie movie) async {
    if (isFavorite(movie)) {
      await _removeFromList(favorites, movie, isFavorites: true);
      return;
    }
    await db.addFavorite(movie);
    await loadFavorites();
    unawaited(_arricchisciERiccarica(movie, loadFavorites));
  }

  /// "Da vedere": aggiunge il film alla lista se manca, lo toglie se c'è già.
  Future<void> toggleWatchlist(Movie movie) async {
    if (isInWatchlist(movie)) {
      await _removeFromList(watchlist, movie, isFavorites: false);
      return;
    }
    await db.addWatchlistMovie(movie);
    await loadWatchlist();
    unawaited(_arricchisciERiccarica(movie, loadWatchlist));
  }

  Future<void> _removeFromList(List<Movie> list, Movie movie,
      {required bool isFavorites}) async {
    Movie? match;
    for (final m in list) {
      if (_stessoFilm(m, movie)) {
        match = m;
        break;
      }
    }
    final rowId = match?.rowId;
    if (rowId == null) return;
    if (isFavorites) {
      await db.removeFavorite(rowId);
      await loadFavorites();
    } else {
      await db.removeWatchlistMovie(rowId);
      await loadWatchlist();
    }
  }

  /// Arricchimento snapshot in background: al termine ricarica la lista così
  /// il runtime recuperato è visibile subito (filtro automatico + card).
  Future<void> _arricchisciERiccarica(
      Movie movie, Future<void> Function() reload) async {
    await ensureMovieSnapshot(movie);
    await reload();
  }

  /// Garantisce lo snapshot TMDB del film (tabella `movies`, P7): se manca
  /// il runtime — che i risultati di discover NON includono — lo recupera
  /// UNA volta via /movie/{id}, salva lo snapshot e allinea
  /// duration_minutes in preferiti/da vedere/coppie, così il filtro
  /// automatico dei filtri lo usa davvero. Se lo snapshot è già completo
  /// non richiama l'API: allinea comunque le liste (righe aggiunte dopo
  /// potrebbero avere il runtime mancante). Best-effort: un fallimento
  /// (offline, errore TMDB) non deve mai rompere l'azione utente che l'ha
  /// invocato.
  ///
  /// Restituisce il runtime in minuti (o `null` se mock / errore / durata
  /// sconosciuta) così chi mostra una card può aggiornare il chip. Le
  /// chiamate concorrenti sullo stesso film riutilizzano la stessa Future
  /// (guard [ `_runtimeInFlight` ]): nessuna chiamata doppia.
  Future<int?> ensureMovieSnapshot(Movie movie) {
    final tmdbId = movie.id;
    if (tmdbId == null || tmdbId < 0) return Future.value(null); // mock
    final inFlight = _runtimeInFlight[tmdbId];
    if (inFlight != null) return inFlight;
    final future = _ensureMovieSnapshot(movie, tmdbId);
    _runtimeInFlight[tmdbId] = future;
    future.whenComplete(() => _runtimeInFlight.remove(tmdbId));
    return future;
  }

  Future<int?> _ensureMovieSnapshot(Movie movie, int tmdbId) async {
    try {
      final existing = await db.getMovieSnapshot(tmdbId);
      final existingRuntime = existing?.durationMinutes;
      if (existingRuntime != null) {
        // Snapshot già completo: nessuna chiamata API, ma allinea le liste.
        await db.updateMovieRuntime(tmdbId, existingRuntime);
        return existingRuntime;
      }
      final detail = await service.getDetails(tmdbId);
      final runtime = detail?.movie.durationMinutes;
      await db.saveMovieSnapshot(
        detail?.movie ?? movie,
        runtimeMinutes: runtime,
      );
      if (runtime != null) {
        await db.updateMovieRuntime(tmdbId, runtime);
      }
      return runtime;
    } catch (_) {
      // Best-effort: lo snapshot si completerà alla prossima salva.
      return null;
    }
  }
}

/// Crea e inizializza il DB (SQLite nativo, memoria volatile su web).
/// Richiesta una sola volta in main().
Future<AppDatabase> createAppDatabase() async {
  final db = createDatabase();
  await db.init();
  return db;
}
