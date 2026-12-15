import 'dart:convert';

import '../models/history_entry.dart';
import '../models/movie.dart';
import '../models/saved_filter.dart';
import '../models/watched_item.dart';
import 'database.dart';

/// Implementazione in-memory (usata su web, dove SQLite non è disponibile).
/// I dati vanno persi al ricaricamento, ma l'app resta pienamente usabile.
class MemoryDatabase implements AppDatabase {
  final Map<String, String> _settings = {};
  final Map<int, String> _profiles = {0: 'Lei', 1: 'Lui'};
  final List<Map<String, dynamic>> _coupleFilms = [];
  final List<Map<String, dynamic>> _favorites = [];
  final List<Map<String, dynamic>> _history = [];
  final List<Map<String, dynamic>> _watched = [];
  final List<Map<String, dynamic>> _watchlist = [];
  final List<Map<String, dynamic>> _savedFilters = [];

  /// Snapshot dei dati TMDB (tabella `movies` in SQLite): tmdb_id → riga.
  final Map<int, Map<String, dynamic>> _movies = {};

  /// Cache film (cache-aside, P4-1): payload JSON per chiave. Il TTL è
  /// facoltativo (lo passa il chiamante: discover/search 24h, generi 7
  /// giorni); senza `maxAge` le voci non scadono. `fetchedAt` resta per
  /// osservabilità e per il controllo di scadenza.
  final Map<String, _MovieCacheEntry> _movieCache = {};

  // Contatori separati per tabella: un id unico condiviso poteva collidere
  // tra film e voci di cronologia, facendo rimuovere la riga sbagliata.
  int _nextCoupleId = 1;
  int _nextFavoriteId = 1;
  int _nextHistoryId = 1;
  int _nextWatchedId = 1;
  int _nextWatchlistId = 1;
  int _nextSavedFilterId = 1;

  @override
  String get name => 'Memoria';

  @override
  Future<void> init() async {}

  @override
  Future<void> close() async {}

  @override
  Future<String?> getSetting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<List<Map<String, dynamic>>> getCoupleProfiles() async {
    return _profiles.entries
        .map((e) => {'id': e.key, 'name': e.value})
        .toList();
  }

  @override
  Future<void> saveCoupleProfile(int id, String name) async {
    _profiles[id] = name;
  }

  Map<String, dynamic> _movieToMap(Movie movie, {required int id}) => {
        'id': id,
        'tmdb_id': movie.id,
        'title': movie.title,
        'year': movie.year,
        'duration_minutes': movie.durationMinutes,
        'rating': movie.rating,
        'genre_ids': movie.genreIds.join(','),
        'genre_names': movie.genreNames.join('|'),
        'overview': movie.overview,
        'poster_path': movie.posterPath,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      };

  Movie _rowToMovie(Map<String, dynamic> row) {
    final genreIdsRaw = (row['genre_ids'] as String?) ?? '';
    final genreNamesRaw = (row['genre_names'] as String?) ?? '';
    return Movie(
      id: row['tmdb_id'] as int?,
      rowId: row['id'] as int?,
      title: row['title'] as String,
      year: row['year'] as int? ?? 0,
      durationMinutes: row['duration_minutes'] as int?,
      rating: (row['rating'] as num?)?.toDouble() ?? 0.0,
      genreIds: genreIdsRaw.isEmpty
          ? const []
          : genreIdsRaw.split(',').map(int.tryParse).whereType<int>().toList(),
      genreNames: genreNamesRaw.isEmpty
          ? const []
          : genreNamesRaw.split('|').where((s) => s.isNotEmpty).toList(),
      overview: row['overview'] as String?,
      posterPath: row['poster_path'] as String?,
      // Colonne presenti solo nello snapshot `movies`; altrove null.
      originalTitle: row['original_title'] as String?,
      releaseDate: row['release_date'] as String?,
    );
  }

  @override
  Future<List<Movie>> getCoupleFilms(int profileId) async {
    return _coupleFilms
        .where((r) => r['profile_id'] == profileId)
        .toList()
        .reversed
        .map(_rowToMovie)
        .toList();
  }

  @override
  Future<void> addCoupleFilm(int profileId, Movie movie) async {
    final map = _movieToMap(movie, id: _nextCoupleId++);
    map['profile_id'] = profileId;
    _coupleFilms.add(map);
  }

  @override
  Future<void> removeCoupleFilm(int profileId, int rowId) async {
    _coupleFilms
        .removeWhere((r) => r['id'] == rowId && r['profile_id'] == profileId);
  }

  @override
  Future<void> clearCoupleFilms(int profileId) async {
    _coupleFilms.removeWhere((r) => r['profile_id'] == profileId);
  }

  static bool _sameMovieRow(Map<String, dynamic> row, Movie movie) {
    final rowTmdbId = row['tmdb_id'] as int?;
    if (movie.id != null && rowTmdbId != null) return rowTmdbId == movie.id;
    return (row['title'] as String?) == movie.title;
  }

  @override
  Future<void> addCoupleMovieToBoth(Movie movie) async {
    // Profili esistenti; se la tabella è vuota (default Lei/Lui non
    // persistiti) si usa la coppia 0/1, come nel controller.
    final profileIds =
        _profiles.isEmpty ? const [0, 1] : _profiles.keys.toList();
    for (final profileId in profileIds) {
      final exists = _coupleFilms
          .any((r) => r['profile_id'] == profileId && _sameMovieRow(r, movie));
      if (exists) continue; // dedup per profilo: niente duplicati.
      final map = _movieToMap(movie, id: _nextCoupleId++);
      map['profile_id'] = profileId;
      _coupleFilms.add(map);
    }
  }

  @override
  Future<void> removeCoupleMovieFromBoth(
      {int? tmdbId, required String title}) async {
    _coupleFilms.removeWhere((r) {
      if (tmdbId != null) {
        final rowTmdbId = r['tmdb_id'] as int?;
        if (rowTmdbId != null) return rowTmdbId == tmdbId;
        return (r['title'] as String?) == title;
      }
      return (r['title'] as String?) == title;
    });
  }

  @override
  Future<void> clearCoupleFilmsAll() async {
    _coupleFilms.clear();
  }

  @override
  Future<List<Movie>> getFavorites() async {
    return _favorites.reversed.map(_rowToMovie).toList();
  }

  @override
  Future<void> addFavorite(Movie movie) async {
    _favorites.add(_movieToMap(movie, id: _nextFavoriteId++));
  }

  @override
  Future<void> removeFavorite(int rowId) async {
    _favorites.removeWhere((r) => r['id'] == rowId);
  }

  @override
  Future<void> clearFavorites() async {
    _favorites.clear();
  }

  // --- Lista "da vedere" (sorgente del filtro automatico) ---

  @override
  Future<List<Movie>> getWatchlist() async {
    return _watchlist.reversed.map(_rowToMovie).toList();
  }

  @override
  Future<void> addWatchlistMovie(Movie movie) async {
    _watchlist.add(_movieToMap(movie, id: _nextWatchlistId++));
  }

  @override
  Future<void> removeWatchlistMovie(int rowId) async {
    _watchlist.removeWhere((r) => r['id'] == rowId);
  }

  // --- Filtri salvati (Modalità 1) ---

  @override
  Future<List<SavedFilter>> getSavedFilters() async {
    return _savedFilters.map(SavedFilter.fromMap).toList();
  }

  @override
  Future<void> addSavedFilter(SavedFilter filter) async {
    _savedFilters.add({...filter.toMap(), 'id': _nextSavedFilterId++});
  }

  @override
  Future<void> renameSavedFilter(int id, String name) async {
    for (final row in _savedFilters) {
      if (row['id'] == id) row['name'] = name;
    }
  }

  @override
  Future<void> deleteSavedFilter(int id) async {
    _savedFilters.removeWhere((r) => r['id'] == id);
  }

  @override
  Future<List<WatchedItem>> getWatched() async {
    return _watched.reversed.map(WatchedItem.fromMap).toList();
  }

  @override
  Future<void> addWatched(WatchedItem item) async {
    // Dedup: stessa semantica dell'implementazione SQLite (tmdb_id o titolo).
    final dup = _watched.any((r) => item.tmdbId != null
        ? r['tmdb_id'] == item.tmdbId || r['title'] == item.title
        : r['title'] == item.title);
    if (dup) return;
    final map = item.toMap();
    map['id'] = _nextWatchedId++;
    _watched.add(map);
  }

  @override
  Future<void> removeWatched(int rowId) async {
    _watched.removeWhere((r) => r['id'] == rowId);
  }

  @override
  Future<void> clearWatched() async {
    _watched.clear();
  }

  @override
  Future<List<HistoryEntry>> getHistory({int limit = 60}) async {
    return _history.reversed
        .take(limit)
        .map((r) => HistoryEntry.fromMap(r))
        .toList();
  }

  @override
  Future<void> addHistory(HistoryEntry entry) async {
    final tmdbId = entry.tmdbId;
    if (tmdbId != null) {
      // Upsert: aggiorna la data invece di duplicare il film.
      _history.removeWhere((r) => r['tmdb_id'] == tmdbId);
    }
    final map = entry.toMap();
    map['id'] = _nextHistoryId++;
    _history.add(map);
  }

  @override
  Future<void> trimHistory({int keep = 5}) async {
    // Mantiene solo le `keep` scelte più recenti (a parità di timestamp
    // vince l'inserimento più recente, id più alto).
    final sorted = _history.toList()
      ..sort((a, b) {
        final byDate = (b['picked_at'] as int).compareTo(a['picked_at'] as int);
        return byDate != 0
            ? byDate
            : (b['id'] as int).compareTo(a['id'] as int);
      });
    final keepers = sorted.take(keep).toSet();
    _history.removeWhere((r) => !keepers.contains(r));
  }

  @override
  Future<void> clearHistory() async {
    _history.clear();
  }

  // --- Snapshot dei dati TMDB (specchio della tabella `movies`) ---

  @override
  Future<void> saveMovieSnapshot(Movie movie, {int? runtimeMinutes}) async {
    final tmdbId = movie.id;
    if (tmdbId == null || tmdbId < 0) return; // mock: niente snapshot
    final prev = _movies[tmdbId];
    final map = {...movie.toMap(), 'tmdb_id': tmdbId};
    map['duration_minutes'] = runtimeMinutes ??
        (prev?['duration_minutes'] as int?) ??
        movie.durationMinutes;
    map['original_title'] = movie.originalTitle ?? prev?['original_title'];
    map['release_date'] = movie.releaseDate ?? prev?['release_date'];
    map['rating'] = movie.rating > 0
        ? movie.rating
        : ((prev?['rating'] as num?)?.toDouble() ?? 0);
    map['fetched_at'] = DateTime.now().millisecondsSinceEpoch;
    _movies[tmdbId] = map;
  }

  @override
  Future<Movie?> getMovieSnapshot(int tmdbId) async {
    final row = _movies[tmdbId];
    if (row == null) return null;
    return _rowToMovie(row);
  }

  @override
  Future<void> updateMovieRuntime(int tmdbId, int runtimeMinutes) async {
    for (final table in [_favorites, _watchlist, _coupleFilms]) {
      for (final row in table) {
        if (row['tmdb_id'] == tmdbId) row['duration_minutes'] = runtimeMinutes;
      }
    }
  }

  // --- Cache film (cache-aside, P4-1) ---

  @override
  Future<List<Movie>?> getCachedMovies(String key, {Duration? maxAge}) async {
    final entry = _movieCache[key];
    if (entry == null) return null;
    if (maxAge != null &&
        entry.fetchedAt <
            DateTime.now().subtract(maxAge).millisecondsSinceEpoch) {
      return null; // scaduta
    }
    try {
      final list = jsonDecode(entry.payload) as List;
      return list.whereType<Map<String, dynamic>>().map(Movie.fromMap).toList();
    } catch (_) {
      // Dati corrotti: consideriamo miss e rimuoviamo la voce.
      _movieCache.remove(key);
      return null;
    }
  }

  @override
  Future<void> cacheMovies(String key, List<Movie> movies) async {
    _movieCache[key] = _MovieCacheEntry(
      jsonEncode(movies.map((m) => m.toMap()).toList()),
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<String?> getCachedRaw(String key, {Duration? maxAge}) async {
    final entry = _movieCache[key];
    if (entry == null) return null;
    if (maxAge != null &&
        entry.fetchedAt <
            DateTime.now().subtract(maxAge).millisecondsSinceEpoch) {
      return null; // scaduta
    }
    return entry.payload;
  }

  @override
  Future<void> cacheRaw(String key, String value) async {
    _movieCache[key] =
        _MovieCacheEntry(value, DateTime.now().millisecondsSinceEpoch);
  }

  @override
  Future<void> clearMovieCache() async {
    _movieCache.clear();
  }
}

/// Voce della cache film: payload JSON + timestamp di acquisizione.
class _MovieCacheEntry {
  final String payload;
  final int fetchedAt;

  _MovieCacheEntry(this.payload, this.fetchedAt);
}

/// Crea l'implementazione in-memory. Usato da [database_factory.dart] su web.
AppDatabase createDatabase() => MemoryDatabase();
