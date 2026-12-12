import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/services/cached_movie_service.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';

/// Fake di MovieService che conta le chiamate al "servizio interno" e
/// permette di simulare errori o risposte vuote.
class _FakeInnerService implements MovieService {
  int detailsCalls = 0;
  int searchCalls = 0;
  int discoverCalls = 0;
  int genresCalls = 0;
  int clearCacheCalls = 0;

  /// Se true, search/getDetails lanciano [MovieServiceException] (errore
  /// di rete simulato).
  bool fail = false;

  /// Risposte configurabili dai test.
  MovieDetail? detailsToReturn;
  List<Movie> searchResults = const [];

  @override
  String get name => 'Fake';

  @override
  Future<List<Genre>> genres() async {
    genresCalls++;
    return const [Genre(id: 28, name: 'Azione')];
  }

  @override
  Future<List<Movie>> search(String query) async {
    searchCalls++;
    if (fail) throw const MovieServiceException('Errore simulato');
    return searchResults;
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
    discoverCalls++;
    if (fail) throw const MovieServiceException('Errore simulato');
    return searchResults;
  }

  @override
  Future<MovieDetail?> getDetails(int? id) async {
    detailsCalls++;
    if (fail) throw const MovieServiceException('Errore simulato');
    return detailsToReturn;
  }

  @override
  void clearCache() {
    clearCacheCalls++;
  }
}

MovieDetail _detail(int id,
        {String title = 'Film', List<String> cast = const ['Attore A']}) =>
    MovieDetail(
      movie: Movie(
        id: id,
        title: title,
        year: 2020,
        durationMinutes: 120,
        rating: 7.5,
        genreIds: const [28, 35],
        genreNames: const ['Azione', 'Commedia'],
        overview: 'Trama di prova',
        posterPath: '/poster.jpg',
      ),
      cast: cast,
      trailerYouTubeKey: 'abc123',
      websiteUrl: 'https://film.example',
    );

void main() {
  group('CachedMovieService', () {
    late MemoryDatabase db;
    late _FakeInnerService inner;
    late CachedMovieService service;

    setUp(() async {
      db = MemoryDatabase();
      await db.init();
      inner = _FakeInnerService();
      service = CachedMovieService(db, inner);
    });

    test('getDetails: la seconda chiamata con stesso id usa la cache',
        () async {
      inner.detailsToReturn = _detail(550, title: 'Fight Club');

      final first = await service.getDetails(550);
      final second = await service.getDetails(550);

      expect(inner.detailsCalls, 1,
          reason: 'la cache deve evitare la seconda chiamata al servizio');
      expect(second!.movie.title, 'Fight Club');
      // Round-trip completo: i campi extra sopravvivono alla serializzazione.
      expect(second.cast, ['Attore A']);
      expect(second.trailerYouTubeKey, 'abc123');
      expect(second.websiteUrl, 'https://film.example');
      expect(second.movie.id, first!.movie.id);
      expect(second.movie.genreIds, [28, 35]);
      expect(second.movie.rating, 7.5);
      expect(second.movie.posterPath, '/poster.jpg');
    });

    test('getDetails: id null è passthrough e non viene cacheato', () async {
      inner.detailsToReturn = null;
      await service.getDetails(null);
      await service.getDetails(null);
      expect(inner.detailsCalls, 2);
    });

    test('getDetails: risposta null non viene cacheata', () async {
      inner.detailsToReturn = null;
      expect(await service.getDetails(999), isNull);
      expect(await service.getDetails(999), isNull);
      expect(inner.detailsCalls, 2,
          reason: 'un "non trovato" non deve bloccare tentativi futuri');
    });

    test('getDetails: errore interno non cacheato, la chiamata ritenta',
        () async {
      inner.fail = true;
      await expectLater(
        service.getDetails(1),
        throwsA(isA<MovieServiceException>()),
      );
      expect(await db.getCachedRaw('details:1'), isNull,
          reason: 'gli errori non devono finire in cache');

      inner.fail = false;
      inner.detailsToReturn = _detail(1, title: 'Recuperato');
      final detail = await service.getDetails(1);
      expect(inner.detailsCalls, 2, reason: 'dopo un errore si ritenta');
      expect(detail!.movie.title, 'Recuperato');

      // Ora il risultato buono è cacheato.
      await service.getDetails(1);
      expect(inner.detailsCalls, 2);
    });

    test('search: cacheata per query, anche la lista vuota', () async {
      inner.searchResults = const [Movie(id: 1, title: 'Alien', year: 1979)];

      final first = await service.search('alien');
      final second = await service.search('alien');
      expect(inner.searchCalls, 1);
      expect(second.single.title, 'Alien');
      expect(first.length, second.length);

      // Lista vuota: informazione valida, va cacheata come la piena.
      inner.searchResults = const [];
      await service.search('inesistente');
      await service.search('inesistente');
      expect(inner.searchCalls, 2, reason: 'anche [] deve essere cacheata');
      expect(await service.search('inesistente'), isEmpty);
      expect(inner.searchCalls, 2);
    });

    test('search: query diverse usano chiavi diverse', () async {
      inner.searchResults = const [Movie(id: 1, title: 'A', year: 2000)];

      await service.search('aaa');
      await service.search('bbb');
      expect(inner.searchCalls, 2);

      // Entrambe in cache: nessun nuovo hit sul servizio interno.
      await service.search('aaa');
      await service.search('bbb');
      expect(inner.searchCalls, 2);
    });

    test('search: errore interno non cacheato', () async {
      inner.fail = true;
      await expectLater(
        service.search('x'),
        throwsA(isA<MovieServiceException>()),
      );
      expect(await db.getCachedMovies('search:x'), isNull);

      inner.fail = false;
      inner.searchResults = const [Movie(id: 2, title: 'Y', year: 2001)];
      final results = await service.search('x');
      expect(inner.searchCalls, 2);
      expect(results.single.title, 'Y');
    });

    test('clearCache svuota anche la cache DB e si propaga al servizio interno',
        () async {
      inner.detailsToReturn = _detail(7, title: 'Sette');
      inner.searchResults = const [Movie(id: 8, title: 'Otto', year: 2002)];
      await service.getDetails(7);
      await service.search('otto');
      expect(inner.detailsCalls, 1);
      expect(inner.searchCalls, 1);

      service.clearCache();
      expect(inner.clearCacheCalls, 1,
          reason: 'clearCache deve propagarsi al servizio interno');
      expect(await db.getCachedRaw('details:7'), isNull,
          reason: 'la cache DB deve essere svuotata');
      expect(await db.getCachedMovies('search:otto'), isNull);

      // Dopo il clear il servizio interno viene interpellato di nuovo.
      await service.getDetails(7);
      await service.search('otto');
      expect(inner.detailsCalls, 2);
      expect(inner.searchCalls, 2);
    });

    test(
        'genres è cacheata su DB (TTL 7gg): la 2a chiamata non tocca il servizio',
        () async {
      await service.genres();
      await service.genres();
      expect(inner.genresCalls, 1);

      // Anche dopo una nuova istanza di servizio (stesso DB): la cache regge.
      final service2 = CachedMovieService(db, _FakeInnerService());
      final genres = await service2.genres();
      expect(genres.single.id, 28);
    });

    test('discover è cacheata per combinazione di filtri (TTL 24h)', () async {
      inner.searchResults = const [Movie(id: 1, title: 'A', year: 2000)];

      // Stessa combinazione: la seconda chiama il servizio una volta sola.
      await service.discover(genreId: 28, limit: 10);
      await service.discover(genreId: 28, limit: 10);
      expect(inner.discoverCalls, 1);

      // Genere diverso: chiave diversa, nuova chiamata.
      await service.discover(genreId: 35, limit: 10);
      expect(inner.discoverCalls, 2);

      // Gli anni cambiano la chiave anche a parità di genere.
      await service.discover(genreId: 28, minYear: 2000, limit: 10);
      expect(inner.discoverCalls, 3);

      // La pagina iniziale fa parte della chiave: il top-up di "Rigira"
      // (pagina casuale) non deve colpire la cache della pagina 1.
      await service.discover(genreId: 28, limit: 10, startPage: 2);
      expect(inner.discoverCalls, 4);
    });

    test('discover: errore interno non cacheato', () async {
      inner.fail = true;
      await expectLater(
        service.discover(genreId: 28),
        throwsA(isA<MovieServiceException>()),
      );
      expect(
        await db.getCachedMovies('discover:28:null:null:null:null:null:40:1'),
        isNull,
      );

      inner.fail = false;
      inner.searchResults = const [Movie(id: 3, title: 'Z', year: 2003)];
      final results = await service.discover(genreId: 28);
      expect(inner.discoverCalls, 2);
      expect(results.single.title, 'Z');
    });

    test('la cache sopravvive a una nuova istanza di servizio (stesso DB)',
        () async {
      inner.detailsToReturn = _detail(42, title: 'Cacheato');
      await service.getDetails(42);

      // Nuovo servizio (come dopo un cambio di chiave API) sullo stesso DB.
      final inner2 = _FakeInnerService()
        ..detailsToReturn = _detail(42, title: 'Sbagliato');
      final service2 = CachedMovieService(db, inner2);
      final detail = await service2.getDetails(42);

      expect(inner2.detailsCalls, 0, reason: 'hit di cache su DB persistente');
      expect(detail!.movie.title, 'Cacheato');
    });
  });
}
