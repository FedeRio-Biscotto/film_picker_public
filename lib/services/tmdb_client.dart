import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/genre.dart';
import '../models/movie.dart';
import '../models/movie_detail.dart';
import 'movie_service.dart';

/// Client REST per The Movie Database (TMDB).
///
/// API key via query param `api_key` (chiave gratuita, vedi README).
/// Endpoint usati:
///   GET /genre/movie/list       — generi
///   GET /search/movie           — ricerca per titolo
///   GET /discover/movie         — scoperta con filtri
///   GET /movie/{id}             — dettagli (runtime, overview)
///
/// Robustezza: timeout per richiesta, retry con backoff su errori di rete,
/// 429 (rate-limit) e 5xx (guasti del servizio); cache in memoria con TTL
/// per le risposte (generi, discover, search, dettagli).
class TmdbClient implements MovieService {
  static const String _baseUrl = 'https://api.themoviedb.org/3';

  /// Numero massimo di tentativi per richiesta (il primo + i retry).
  static const int _maxAttempts = 3;

  /// Indirizzamento dei tentativi in millisecondi (prima pausa 400 ms,
  /// poi 1200 ms): backoff esponenziale semplice, sufficiente a placare
  /// un rate-limit breve senza appesantire l'UX.
  static const List<Duration> _backoff = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1200),
  ];

  /// Le risposte TMDB cambiano raramente: 30 minuti sono un buon compromesso
  /// tra freschezza dei dati e minor consumo di quota API.
  static const Duration _cacheTtl = Duration(minutes: 30);

  /// Limite massimo di pagine discover di TMDB (500): le richieste oltre
  /// vengono clampate, non rifiutate.
  static const int _kMaxPages = 500;

  /// Header delle risposte ricostruite dalla cache: il charset esplicito
  /// impedisce a http di cadere in latin1 (il default senza content-type).
  static const Map<String, String> _jsonHeaders = {
    'content-type': 'application/json; charset=utf-8',
  };

  final String apiKey;
  final http.Client _http;

  List<Genre>? _genresCache;
  Map<int, String>? _genreMapCache;

  /// Cache in memoria: uri completa → (corpo JSON, scadenza).
  final Map<String, _CacheEntry> _cache = {};

  TmdbClient({required this.apiKey, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  @override
  String get name => 'TMDB';

  Future<http.Response> _get(String path, [Map<String, String>? params]) async {
    final uri = Uri.parse('$_baseUrl$path').replace(queryParameters: {
      'api_key': apiKey,
      ...?params,
    });

    // Cache: se la risposta è ancora valida, riutilizzala senza rete.
    // In cache teniamo i BYTES grezzi e ricostruiamo la Response con
    // http.Response.bytes + header charset esplicito: la factory
    // http.Response(String, ...) codifica il corpo con latin1 quando manca
    // l'header content-type, e i titoli TMDB con caratteri oltre U+00FF
    // (es. "ı") facevano esplodere la seconda ricerca con gli stessi
    // filtri ("Invalid argument (string): Contains invalid characters" —
    // era la cache-hit).
    final cached = _cache[uri.toString()];
    if (cached != null && !cached.isExpired) {
      return http.Response.bytes(cached.bodyBytes, 200, headers: _jsonHeaders);
    }

    Object? lastError;
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      if (attempt > 0) await Future<void>.delayed(_backoff[attempt - 1]);
      try {
        final res = await _http.get(uri).timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          // In cache i bytes grezzi, mai la String: niente ricodifiche.
          _cache[uri.toString()] =
              _CacheEntry(res.bodyBytes, DateTime.now().add(_cacheTtl));
          return res;
        }
        // Errori non ritentabili: chiave non valida, risorsa inesistente,
        // richiesta malformata. Ripetere la chiamata non cambierebbe nulla.
        if (res.statusCode == 401 ||
            res.statusCode == 404 ||
            res.statusCode == 422) {
          throw MovieServiceException(_messageForStatus(res));
        }
        // 429 (rate-limit) e 5xx (guasto lato TMDB): ritentabili.
        lastError = MovieServiceException(_messageForStatus(res));
        if (res.statusCode < 500 && res.statusCode != 429) {
          // Altro 4xx: non ritentabile.
          throw MovieServiceException(_messageForStatus(res));
        }
      } on MovieServiceException {
        rethrow;
      } on TimeoutException {
        lastError = const MovieServiceException(
            'TMDB non risponde: verifica la connessione e riprova.');
      } catch (e) {
        lastError = MovieServiceException(
            'Connessione TMDB fallita: controlla la rete e riprova. (${_sanitizeError(e)})');
      }
    }
    throw lastError is MovieServiceException
        ? lastError
        : const MovieServiceException('Connessione TMDB fallita: riprova.');
  }

  String _messageForStatus(http.Response res) {
    switch (res.statusCode) {
      case 401:
        return 'Chiave API TMDB non valida o revocata. Controlla la chiave nelle impostazioni.';
      case 404:
        return 'Risorsa TMDB non trovata.';
      case 422:
        return 'Richiesta TMDB non valida.';
      case 429:
        return 'Troppe richieste verso TMDB: attendi qualche secondo e riprova.';
      default:
        if (res.statusCode >= 500) {
          return 'Il servizio TMDB non è disponibile al momento. Riprova più tardi.';
        }
        return 'Errore TMDB (HTTP ${res.statusCode})${_errorDetail(res.body)}';
    }
  }

  /// Maschera la chiave API nei messaggi d'errore grezzi: le eccezioni di
  /// rete di Dart includono la query completa dell'URI (api_key=...), che
  /// NON deve finire nella UI né nei log condivisibili.
  String _sanitizeError(Object e) => e
      .toString()
      .replaceAllMapped(RegExp(r'api_key=[0-9a-zA-Z]+'), (_) => 'api_key=***');

  String _errorDetail(String body) {
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final status = data['status_message'];
      return status is String ? ' — $status' : '';
    } catch (_) {
      return '';
    }
  }

  /// Decodifica il corpo JSON di una risposta 200. Se il corpo non è un
  /// oggetto JSON valido (risposta corrotta/proxy che inceppa), errore
  /// leggibile invece di un'eccezione cruda.
  Map<String, dynamic> _decodeBody(http.Response res) {
    try {
      // Sempre utf8 esplicito sui bytes: il getter .body dipende dall'header
      // content-type e senza charset cadrebbe in latin1.
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      if (data is Map<String, dynamic>) return data;
      throw const FormatException('atteso oggetto JSON');
    } catch (_) {
      throw const MovieServiceException(
          'Risposta TMDB non valida: riprova o controlla la connessione.');
    }
  }

  Future<List<Genre>> _genres() async {
    if (_genresCache != null) return _genresCache!;
    final res = await _get('/genre/movie/list');
    final data = _decodeBody(res);
    final list = (data['genres'] as List?) ?? const [];
    _genresCache = list
        .whereType<Map<String, dynamic>>()
        .where((g) => g['id'] is int && g['name'] is String)
        .map((g) => Genre(id: g['id'] as int, name: g['name'] as String))
        .toList();
    _genreMapCache = {for (final g in _genresCache!) g.id: g.name};
    return _genresCache!;
  }

  Movie _mapResult(Map<String, dynamic> json) =>
      Movie.fromJson(json, genreMap: _genreMapCache);

  @override
  Future<List<Genre>> genres() => _genres();

  @override
  Future<List<Movie>> search(String query) async {
    await _genres();
    final res = await _get('/search/movie', {
      'query': query,
      'include_adult': 'false',
      'page': '1',
    });
    final data = _decodeBody(res);
    final results = (data['results'] as List?) ?? const [];
    return results
        .whereType<Map<String, dynamic>>()
        .map(_mapResult)
        .where((m) => m.title.isNotEmpty)
        .toList();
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
    await _genres();
    final params = <String, String>{
      'include_adult': 'false',
      'sort_by': 'popularity.desc',
    };
    // Generi: [genreIds] (più valori, OR lato TMDB) ha priorità su
    // [genreId]: serve al filtro automatico "Dalla mia lista", che ne
    // calcola fino a 3 e dev'essere usato davvero nella query.
    final generi = (genreIds != null && genreIds.isNotEmpty)
        ? genreIds
        : (genreId != null ? [genreId] : const <int>[]);
    if (generi.isNotEmpty) params['with_genres'] = generi.join(',');
    if (minYear != null) params['primary_release_date.gte'] = '$minYear-01-01';
    if (maxYear != null) params['primary_release_date.lte'] = '$maxYear-12-31';
    if (minRuntime != null) params['with_runtime.gte'] = '$minRuntime';
    if (maxRuntime != null) params['with_runtime.lte'] = '$maxRuntime';
    if (minRating != null && minRating > 0) {
      params['vote_average.gte'] = '$minRating';
    }

    // TMDB restituisce 20 risultati per pagina: se il limite richiesto è
    // maggiore, interroga pagine successive (max 3 per chiamata) per avere
    // più candidati. [startPage] permette di riprendere da una pagina
    // successiva (es. quando i film delle pagine precedenti sono tutti visti).
    final out = <Movie>[];
    // Pagina clampata a 1..500: è il massimo di pagine che TMDB espone per
    // discover; il loop si ferma comunque a total_pages (vedi sotto), quindi
    // l'intervallo effettivo è 1..min(total_pages, 500).
    var page = startPage.clamp(1, _kMaxPages);
    const maxPages = 3;
    var fetchedPages = 0;
    while (out.length < limit && fetchedPages < maxPages) {
      params['page'] = '$page';
      final res = await _get('/discover/movie', params);
      final data = _decodeBody(res);
      final results = (data['results'] as List?) ?? const [];
      if (results.isEmpty) {
        break;
      }
      for (final j in results.whereType<Map<String, dynamic>>()) {
        out.add(_mapResult(j));
        if (out.length >= limit) {
          break;
        }
      }
      final totalPages =
          data['total_pages'] is int ? data['total_pages'] as int : page;
      if (page >= totalPages) {
        break;
      }
      page++;
      fetchedPages++;
    }
    return out;
  }

  @override
  Future<MovieDetail?> getDetails(int? id) async {
    if (id == null) return null;
    await _genres();
    // Una sola chiamata: credits e videos vengono allegati alla risposta
    // details (append_to_response), evitando round-trip extra.
    final res = await _get('/movie/$id', {
      'append_to_response': 'credits,videos',
    });
    final data = _decodeBody(res);

    // L'endpoint details restituisce i generi come oggetti [{id, name}]
    // invece di genre_ids: li normalizziamo così _mapResult/genreMap
    // risolve i nomi come per discover/search.
    final genresList =
        (data['genres'] as List?)?.whereType<Map<String, dynamic>>().toList() ??
            const <Map<String, dynamic>>[];
    if (genresList.isNotEmpty && data['genre_ids'] == null) {
      data['genre_ids'] =
          genresList.map((g) => g['id']).whereType<int>().toList();
    }
    final movie = _mapResult(data);

    // Cast principale (ordine TMDB = rilevanza), max 10 nomi.
    final cast = ((data['credits'] as Map?)?['cast'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((c) => c['name'])
            .whereType<String>()
            .where((n) => n.trim().isNotEmpty)
            .take(10)
            .toList() ??
        const <String>[];

    // Trailer: preferenza Trailer YouTube in italiano, poi inglese, poi
    // qualsiasi Trailer YouTube, poi qualsiasi video YouTube.
    final videos = ((data['videos'] as Map?)?['results'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];
    bool isYouTubeVideo(Map<String, dynamic> v) =>
        v['site'] == 'YouTube' && v['key'] is String;
    final trailers = videos
        .where((v) => isYouTubeVideo(v) && v['type'] == 'Trailer')
        .toList();
    String? trailerKey;
    final itTrailers = trailers.where((v) => v['iso_639_1'] == 'it').toList();
    final enTrailers = trailers.where((v) => v['iso_639_1'] == 'en').toList();
    if (itTrailers.isNotEmpty) {
      trailerKey = itTrailers.first['key'] as String;
    } else if (enTrailers.isNotEmpty) {
      trailerKey = enTrailers.first['key'] as String;
    } else if (trailers.isNotEmpty) {
      trailerKey = trailers.first['key'] as String;
    } else {
      final anyYouTube = videos.where(isYouTubeVideo).toList();
      if (anyYouTube.isNotEmpty) trailerKey = anyYouTube.first['key'] as String;
    }

    final homepage = data['homepage'];
    final websiteUrl =
        homepage is String && homepage.trim().isNotEmpty ? homepage : null;

    return MovieDetail(
      movie: movie,
      cast: cast,
      trailerYouTubeKey: trailerKey,
      websiteUrl: websiteUrl,
    );
  }

  /// Svuota la cache in memoria (es. dopo un cambio di chiave API o su
  /// richiesta dall'utente).
  void clearCache() => _cache.clear();
}

class _CacheEntry {
  /// Byte del corpo JSON: fonte di verità per la cache-hit. Conservare la
  /// String e reincapsularla in una Response senza charset è il bug dei
  /// caratteri fuori latin1 (vedi [_get]).
  final List<int> bodyBytes;
  final DateTime expiresAt;

  _CacheEntry(this.bodyBytes, this.expiresAt);

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}
