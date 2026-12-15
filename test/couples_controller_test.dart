import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/controllers/couples_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';

class _FakeService implements MovieService {
  _FakeService({this.genresError, this.genresResult = const []});

  final String? genresError;
  final List<Genre> genresResult;

  @override
  String get name => 'Fake';

  @override
  void clearCache() {}

  @override
  Future<List<Genre>> genres() async {
    if (genresError != null) throw MovieServiceException(genresError!);
    return genresResult;
  }

  @override
  Future<List<Movie>> search(String query) async => const [];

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
  }) async =>
      const [];

  @override
  Future<MovieDetail?> getDetails(int? id) async => null;
}

CouplesController _controller(MovieService service) =>
    CouplesController(AppController(MemoryDatabase(), service: service));

void main() {
  group('CouplesController.loadGenres', () {
    test('errore dei generi NON contamina error (liste/profili)', () async {
      final c = _controller(_FakeService(genresError: 'Boom rete'));
      await c.loadGenres();
      expect(c.genresError, 'Boom rete');
      expect(c.error, isNull,
          reason: 'l\'errore generi non deve nascondere/sovrascrivere '
              'l\'errore delle liste');
      expect(c.genres, isEmpty);
    });

    test('successo azzera genresError', () async {
      final c0 = _controller(_FakeService(genresError: 'Boom'));
      await c0.loadGenres();
      expect(c0.genresError, isNotNull);

      final c = _controller(_FakeService(
        genresResult: [Genre(id: 28, name: 'Azione')],
      ));
      await c.loadGenres();
      expect(c.genresError, isNull);
      expect(c.genres.single.name, 'Azione');
    });
  });

  group('CouplesController estrazione', () {
    Future<CouplesController> withFilms(List<Movie> films) async {
      final c = _controller(_FakeService());
      for (final f in films) {
        await c.app.db.addCoupleFilm(0, f);
      }
      c.selectedProfileId = 0;
      await c.loadFilms();
      return c;
    }

    test('candidates filtra per genere', () async {
      final c = await withFilms([
        const Movie(id: 1, title: 'Azione 1', year: 2020, genreIds: [28]),
        const Movie(id: 2, title: 'Commedia 1', year: 2021, genreIds: [35]),
      ]);
      expect(c.candidates.length, 2);
      c.setGenreFilter(28);
      expect(c.candidates.map((m) => m.title), ['Azione 1']);
    });

    test('extractRandom sceglie sempre dalla lista', () async {
      final c = await withFilms([
        const Movie(id: 1, title: 'Solo', year: 2020),
      ]);
      for (var i = 0; i < 10; i++) {
        c.extractRandom();
        expect(c.current?.title, 'Solo');
      }
    });

    test(
        'nextExtraction non ripete il film corrente (contratto: diverso '
        'dall\'estratto precedente)', () async {
      final c = await withFilms([
        const Movie(id: 1, title: 'Uno', year: 2020),
        const Movie(id: 2, title: 'Due', year: 2021),
        const Movie(id: 3, title: 'Tre', year: 2022),
      ]);
      c.extractRandom();
      for (var i = 0; i < 20; i++) {
        final previous = c.current!.title;
        c.nextExtraction();
        expect(c.current!.title, isNot(previous));
      }
    });
  });

  group('turnText legato alla selezione (P1)', () {
    test('seguie il profilo scelto, non una rotazione nascosta', () async {
      final c = _controller(_FakeService());
      await c.loadProfiles(); // default Lei/Lui
      c.selectProfile(0);
      expect(c.turnText, 'Stasera tocca a Lei');
      c.selectProfile(1);
      expect(c.turnText, 'Stasera tocca a Lui');
      c.selectProfile(-1);
      expect(c.turnText, 'Stasera tocca a entrambi');
    });
  });

  group('liste couple sincronizzate (P3)', () {
    test('addFilm aggiunge a ENTRAMBI i profili, senza duplicati', () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      const film = Movie(id: 7, title: 'Condiviso', year: 2021);

      await c.addFilm(film);
      await c.addFilm(film); // seconda volta: già presente in entrambi

      final forHer = await db.getCoupleFilms(0);
      final forHim = await db.getCoupleFilms(1);
      expect(forHer.map((m) => m.title), ['Condiviso']);
      expect(forHim.map((m) => m.title), ['Condiviso']);
    });

    test('rimozione: sparisce per entrambi', () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      const film = Movie(id: 7, title: 'Condiviso', year: 2021);
      await c.addFilm(film);

      await c.removeFilm(film);
      expect(await db.getCoupleFilms(0), isEmpty);
      expect(await db.getCoupleFilms(1), isEmpty);
    });

    test('clearList svuota ENTRAMBI i profili', () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      await c.addFilm(const Movie(id: 1, title: 'A', year: 2020));
      await c.addFilm(const Movie(id: 2, title: 'B', year: 2021));

      await c.clearList();
      expect(await db.getCoupleFilms(0), isEmpty);
      expect(await db.getCoupleFilms(1), isEmpty);
    });

    test('vista "Entrambi": l\'unione non duplica i film sincronizzati',
        () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      await c.addFilm(const Movie(id: 1, title: 'A', year: 2020));

      c.selectProfile(-1);
      await c.loadFilms();
      // Lo stesso film sta in entrambe le liste: il pool di estrazione deve
      // contenerlo una volta sola, altrimenti "Rigira" ripropone lo stesso.
      expect(c.candidates.length, 1);
    });
  });

  group('Da vedere (al posto del vecchio "Conferma")', () {
    test('toggleWatchlistCurrent aggiunge il film corrente alla lista',
        () async {
      final db = MemoryDatabase();
      final app = AppController(db, service: _FakeService());
      final c = CouplesController(app);
      const film = Movie(id: 42, title: 'Il scelto', year: 2020);
      c.current = film;

      expect(c.isCurrentInWatchlist(), isFalse);
      await c.toggleWatchlistCurrent();
      expect(c.isCurrentInWatchlist(), isTrue);
      expect(app.isInWatchlist(film), isTrue);
      final wl = await db.getWatchlist();
      expect(wl, hasLength(1));
      expect(wl.single.title, 'Il scelto');
    });

    test('toggleWatchlistCurrent due volte rimuove (toggle, no duplicati)',
        () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      const film = Movie(id: 43, title: 'Alternato', year: 2021);
      c.current = film;

      await c.toggleWatchlistCurrent();
      await c.toggleWatchlistCurrent();
      expect(c.isCurrentInWatchlist(), isFalse);
      expect(await db.getWatchlist(), isEmpty);
    });

    test('toggleWatchlistCurrent senza scelta corrente è un no-op', () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      await c.toggleWatchlistCurrent();
      expect(await db.getWatchlist(), isEmpty);
    });

    test('la scelta couple NON scrive più in cronologia (rimossa)', () async {
      final db = MemoryDatabase();
      final c = CouplesController(AppController(db, service: _FakeService()));
      c.current = const Movie(id: 44, title: 'Sense', year: 2022);
      await c.toggleWatchlistCurrent();
      expect(await db.getHistory(), isEmpty);
    });
  });
}
