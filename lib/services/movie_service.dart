import '../models/genre.dart';
import '../models/movie.dart';
import '../models/movie_detail.dart';
import 'mock_service.dart';
import 'tmdb_client.dart';

/// Errore di rete/API con messaggio leggibile.
class MovieServiceException implements Exception {
  final String message;
  const MovieServiceException(this.message);
  @override
  String toString() => message;
}

/// Servizio unificato di film. L'app funziona sempre: con una chiave API TMDB
/// interroga l'API reale, senza chiave (o con [forceMock]) usa i dati demo
/// locali. Stesso contratto per entrambe le implementazioni.
abstract class MovieService {
  /// Nome mostrato nell'UI ("TMDB" o "Dati demo").
  String get name;

  /// Lista dei generi disponibili (id TMDB).
  Future<List<Genre>> genres();

  /// Ricerca libera per titolo.
  Future<List<Movie>> search(String query);

  /// Scoperta con filtri. I filtri anno/durata/voto sono applicati
  /// lato server con TMDB e lato client con i mock.
  ///
  /// [startPage] è la pagina TMDB da cui cominciare: serve a continuare la
  /// ricerca quando tutti i candidati delle pagine precedenti sono stati
  /// esclusi (es. perché già visti). Le implementazioni senza paginazione
  /// (dati demo) lo ignorano.
  ///
  /// [genreIds] (più generi, OR) ha priorità su [genreId]: il filtro
  /// automatico "Dalla mia lista" ne calcola fino a 3 e tutti devono
  /// arrivare alla query.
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
  });

  /// Dettagli completi (runtime, overview, poster, cast, trailer) per un
  /// singolo film. Null se il film non esiste o non ha dettagli.
  Future<MovieDetail?> getDetails(int? id);

  /// Svuota la cache interna del servizio (es. su richiesta dall'utente
  /// nelle impostazioni). Default: no-op — TmdbClient lo sovrascrive con
  /// la sua cache in memoria; i servizi senza cache non devono sovrascriverlo.
  void clearCache() {}
}

/// Crea il servizio giusto: TMDB se c'è una chiave, altrimenti i dati demo.
MovieService createMovieService({String? apiKey, bool forceMock = false}) {
  if (forceMock || apiKey == null || apiKey.trim().isEmpty) {
    return MockMovieService();
  }
  return TmdbClient(apiKey: apiKey.trim());
}
