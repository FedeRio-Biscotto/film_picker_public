import 'dart:async';
import 'dart:convert';

import '../models/genre.dart';
import '../models/movie.dart';
import '../models/movie_detail.dart';
import 'database.dart';
import 'movie_service.dart';

/// Servizio con cache-aside (P4-1, P7): consulta prima il database locale e
/// chiama il servizio interno (TMDB o mock) solo in caso di cache miss,
/// salvando poi il risultato. Riduce le chiamate API (quota/rate-limit)
/// e rende istantanei ripetersi di ricerche e dettagli già visti.
///
/// Regole di cache (P7):
/// - `genres`: chiave `genres:v1`, TTL 7 giorni (i generi cambiano raramente).
/// - `search`: chiave `search:$query`, TTL 24 ore. Anche la lista vuota viene
///   salvata: "nessun risultato" è un'informazione valida quanto una lista.
/// - `discover`: chiave per COMBINAZIONE di filtri (genere/i, anni, durata,
///   voto, limite, pagina iniziale), TTL 24 ore: "Rigira" e le ricerche
///   ripetute con gli stessi filtri non rimandano a TMDB.
/// - `getDetails`: chiave `details:$id`, senza scadenza (servono al runtime
///   dello snapshot `movies`: recuperato una volta, poi resta). Salviamo
///   solo risultati non null; il [MovieDetail] viaggia come JSON opaco.
/// - In cache teniamo SOLO dati già decodificati o bytes/JSON: mai String
///   reincapsulate in risposte http (vedi il fix dei caratteri fuori latin1
///   in [TmdbClient]).
/// - Gli errori (es. [MovieServiceException]) NON vengono mai cacheati:
///   si propagano al chiamante senza toccare la cache.
class CachedMovieService implements MovieService {
  static const Duration _ttlFiltri = Duration(hours: 24);
  static const Duration _ttlGeneri = Duration(days: 7);
  static const String _genresKey = 'genres:v1';

  final AppDatabase _db;
  final MovieService _inner;

  CachedMovieService(this._db, this._inner);

  @override
  String get name => _inner.name;

  @override
  Future<List<Genre>> genres() async {
    final cached = await _db.getCachedRaw(_genresKey, maxAge: _ttlGeneri);
    if (cached != null) {
      final genres = _decodeGenres(cached);
      if (genres != null) return genres;
      // Payload corrotto: come un miss, si riscrive sotto.
    }
    final genres = await _inner.genres();
    await _db.cacheRaw(
      _genresKey,
      jsonEncode([
        for (final g in genres) {'id': g.id, 'name': g.name}
      ]),
    );
    return genres;
  }

  @override
  Future<List<Movie>> search(String query) async {
    final key = 'search:$query';
    final cached = await _db.getCachedMovies(key, maxAge: _ttlFiltri);
    if (cached != null) return cached;

    // Se il servizio interno lancia, l'errore qui si propaga senza
    // toccare la cache: non cacheiamo mai errori.
    final results = await _inner.search(query);
    await _db.cacheMovies(key, results);
    return results;
  }

  @override
  Future<List<Movie>> discover({
    int? genreId,
    List<int>? genreIds,
    int? minYear,
    int? maxYear,
    int? minRuntime,
    int? maxRuntime,
    double? minRating,
    int limit = 40,
    int startPage = 1,
  }) async {
    final key = _discoverKey(
      genreId: genreId,
      genreIds: genreIds,
      minYear: minYear,
      maxYear: maxYear,
      minRuntime: minRuntime,
      maxRuntime: maxRuntime,
      minRating: minRating,
      limit: limit,
      startPage: startPage,
    );
    final cached = await _db.getCachedMovies(key, maxAge: _ttlFiltri);
    if (cached != null) return cached;

    final results = await _inner.discover(
      genreId: genreId,
      genreIds: genreIds,
      minYear: minYear,
      maxYear: maxYear,
      minRuntime: minRuntime,
      maxRuntime: maxRuntime,
      minRating: minRating,
      limit: limit,
      startPage: startPage,
    );
    await _db.cacheMovies(key, results);
    return results;
  }

  /// Chiave di cache per una combinazione di filtri discover: tutti i
  /// parametri che cambiano la risposta, separati da `:`.
  static String _discoverKey({
    int? genreId,
    List<int>? genreIds,
    int? minYear,
    int? maxYear,
    int? minRuntime,
    int? maxRuntime,
    double? minRating,
    int limit = 40,
    int startPage = 1,
  }) {
    final generi = (genreIds != null && genreIds.isNotEmpty)
        ? genreIds.join(',')
        : (genreId?.toString() ?? '');
    return 'discover:$generi:$minYear:$maxYear:$minRuntime:$maxRuntime:'
        '$minRating:$limit:$startPage';
  }

  @override
  Future<MovieDetail?> getDetails(int? id) async {
    // Id null: il servizio interno risponde null senza chiamare nulla;
    // non ha senso cacheare.
    if (id == null) return _inner.getDetails(null);

    final key = 'details:$id';
    final raw = await _db.getCachedRaw(key);
    if (raw != null) {
      final cached = _decodeDetail(raw);
      if (cached != null) return cached;
      // Payload corrotto in cache: come un miss, si riscrive sotto.
    }

    final detail = await _inner.getDetails(id);
    if (detail != null) {
      await _db.cacheRaw(key, _encodeDetail(detail));
    }
    return detail;
  }

  @override
  void clearCache() {
    _inner.clearCache();
    // La purge su DB è asincrona ma l'interfaccia [MovieService.clearCache]
    // è sincrona: fire-and-forget. Su MemoryDatabase il corpo è di fatto
    // sincrono; su SQLite la pulizia non blocca chi chiama (la finestra di
    // race con una lettura immediata è minima e auto-risolvibile).
    unawaited(_db.clearMovieCache());
  }

  /// Serializzazione privata del [MovieDetail] per la cache: il [Movie]
  /// sottostante usa toMap/fromMap (nessuna serializzazione duplicata),
  /// più i campi extra (cast, trailer, sito) che non hanno un formato
  /// persistito altrove nel progetto.
  static String _encodeDetail(MovieDetail detail) => jsonEncode({
        ...detail.movie.toMap(),
        'cast': detail.cast,
        'trailer_key': detail.trailerYouTubeKey,
        'website': detail.websiteUrl,
      });

  /// Decodifica la lista generi dalla cache (payload: lista di {id, name}).
  /// Restituisce null su dati corrotti: il chiamante tratta il caso come
  /// cache miss e riscrive l'entry.
  static List<Genre>? _decodeGenres(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List) return null;
      return list
          .whereType<Map<String, dynamic>>()
          .where((g) => g['id'] is int && g['name'] is String)
          .map((g) => Genre(id: g['id'] as int, name: g['name'] as String))
          .toList();
    } catch (_) {
      return null;
    }
  }

  /// Decodifica un payload [MovieDetail] dalla cache. Restituisce null su
  /// dati corrotti: il chiamante tratta il caso come cache miss e
  /// riscrive l'entry con una risposta fresca dal servizio interno.
  static MovieDetail? _decodeDetail(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      return MovieDetail(
        movie: Movie.fromMap(map),
        cast: (map['cast'] as List?)?.whereType<String>().toList() ??
            const <String>[],
        trailerYouTubeKey: map['trailer_key'] as String?,
        websiteUrl: map['website'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
