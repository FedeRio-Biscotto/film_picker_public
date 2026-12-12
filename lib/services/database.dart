import '../models/history_entry.dart';
import '../models/movie.dart';
import '../models/saved_filter.dart';
import '../models/watched_item.dart';

/// Astrazione di persistenza. Su piattaforme native usa SQLite;
/// su web usa una memoria volatile (l'app resta comunque usabile).
abstract class AppDatabase {
  String get name;

  Future<void> init();

  /// Chiude eventuali risorse (SQLite). Su memoria è un no-op.
  Future<void> close();

  // --- Impostazioni key/value (API key TMDB, flag demo, ecc.) ---
  Future<String?> getSetting(String key);
  Future<void> setSetting(String key, String value);

  // --- Profili Couples (id 0 e 1, nomi configurabili) ---
  Future<List<Map<String, dynamic>>> getCoupleProfiles();
  Future<void> saveCoupleProfile(int id, String name);

  // --- Film delle liste Couples ---
  Future<List<Movie>> getCoupleFilms(int profileId);
  Future<void> addCoupleFilm(int profileId, Movie movie);
  Future<void> removeCoupleFilm(int profileId, int rowId);
  Future<void> clearCoupleFilms(int profileId);

  /// Aggiunge il film a ENTRAMBE le liste couple in un'unica operazione
  /// atomica (transazione su SQLite): una sola azione per l'utente, il film
  /// compare in entrambe le liste. Dedup per profilo: una lista che contiene
  /// già il film (stesso tmdb_id, o stesso titolo se il tmdb_id manca) viene
  /// saltata — nessun duplicato.
  Future<void> addCoupleMovieToBoth(Movie movie);

  /// Rimuove il film da ENTRAMBE le liste couple in un'unica operazione
  /// atomica: togliendolo dalla couple list sparisce per entrambi i profili.
  /// Corrisponde per tmdb_id (o per titolo se il tmdb_id manca).
  Future<void> removeCoupleMovieFromBoth({int? tmdbId, required String title});

  /// Svuota ENTRAMBE le liste couple (operazione unica).
  Future<void> clearCoupleFilmsAll();

  // --- Film preferiti (Modalità 1) ---
  Future<List<Movie>> getFavorites();
  Future<void> addFavorite(Movie movie);
  Future<void> removeFavorite(int rowId);
  Future<void> clearFavorites();

  // --- Lista "da vedere" (sorgente del filtro automatico "Dalla mia lista") ---
  Future<List<Movie>> getWatchlist();
  Future<void> addWatchlistMovie(Movie movie);
  Future<void> removeWatchlistMovie(int rowId);

  // --- Filtri salvati (Modalità 1) ---
  Future<List<SavedFilter>> getSavedFilters();
  Future<void> addSavedFilter(SavedFilter filter);
  Future<void> renameSavedFilter(int id, String name);
  Future<void> deleteSavedFilter(int id);

  // --- Film già visti (esclusi dai suggerimenti random) ---
  Future<List<WatchedItem>> getWatched();
  Future<void> addWatched(WatchedItem item);
  Future<void> removeWatched(int rowId);
  Future<void> clearWatched();

  // --- Cronologia delle scelte ---
  Future<List<HistoryEntry>> getHistory({int limit = 60});

  /// Registra una scelta. Se [HistoryEntry.tmdbId] è presente e il film è
  /// già in cronologia, aggiorna la data della riga esistente invece di
  /// duplicarla (upsert).
  Future<void> addHistory(HistoryEntry entry);

  /// Mantiene solo le [keep] scelte più recenti (la cronologia mostra gli
  /// ultimi 5 film estratti).
  Future<void> trimHistory({int keep = 5});
  Future<void> clearHistory();

  // --- Snapshot dei dati TMDB (tabella `movies`) ---
  // Preferiti, da vedere, visti e cronologia puntano ai film per tmdb_id;
  // lo snapshot è la fonte locale senza chiamate a TMDB. Il runtime (che i
  // risultati di discover non includono) viene recuperato una volta sola
  // via /movie/{id} quando il film entra in una lista.

  /// Salva (o completa) lo snapshot del film. I campi nulli non
  /// sovrascrivono quelli già presenti; [runtimeMinutes] ha priorità.
  Future<void> saveMovieSnapshot(Movie movie, {int? runtimeMinutes});

  /// Snapshot del film con id TMDB [tmdbId], o null se assente.
  Future<Movie?> getMovieSnapshot(int tmdbId);

  /// Allinea duration_minutes di preferiti/da vedere al runtime appena
  /// recuperato (così il filtro automatico lo usa davvero).
  Future<void> updateMovieRuntime(int tmdbId, int runtimeMinutes);

  // --- Cache film (cache-aside delle risposte dei servizi, P4-1) ---
  // La cache è persistente; la scadenza (TTL) è facoltativa e la decide il
  // chiamante: discover/search 24h, generi 7 giorni (P7).

  /// Lista di film in cache per [key], o null se assente, scaduta
  /// (oltre [maxAge]) o corrotta (in caso di dati corrotti la voce viene
  /// rimossa: il successivo caricamento la riscrive con dati freschi).
  Future<List<Movie>?> getCachedMovies(String key, {Duration? maxAge});

  /// Salva la lista di film in cache per [key], sovrascrivendo eventuali
  /// valori precedenti. Anche la lista vuota è un valore valido.
  Future<void> cacheMovies(String key, List<Movie> movies);

  /// Payload JSON grezzo in cache per [key], o null se assente o scaduto.
  /// Usato per i dettagli film (non sono una lista di [Movie]: aggiungono
  /// cast, trailer e sito, quindi viaggiano come JSON opaco) e per i
  /// generi.
  Future<String?> getCachedRaw(String key, {Duration? maxAge});

  /// Salva un payload JSON grezzo in cache per [key].
  Future<void> cacheRaw(String key, String value);

  /// Svuota completamente la cache film (tutte le chiavi).
  Future<void> clearMovieCache();
}
