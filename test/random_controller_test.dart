import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/controllers/random_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/models/saved_filter.dart';
import 'package:film_picker/models/watched_item.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Servizio finto con esiti controllabili per testare i stati della UI.
class _FakeService implements MovieService {
  List<Movie> films = [];
  Object? genresError;
  Object? discoverError;

  /// Quante volte discover è stato chiamato: serve a verificare che "Rigira"
  /// peschi dal pool in memoria senza nuove richieste al servizio (P7).
  int discoverChiamate = 0;

  @override
  String get name => 'Fake';

  @override
  void clearCache() {}

  @override
  Future<List<Genre>> genres() async {
    if (genresError != null) throw genresError!;
    return const [Genre(id: 28, name: 'Azione')];
  }

  @override
  Future<List<Movie>> search(String query) async => films;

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
    discoverChiamate++;
    if (discoverError != null) throw discoverError!;
    return films;
  }

  @override
  Future<MovieDetail?> getDetails(int? id) async => null;
}

Movie film(int id, String title) => Movie(
      id: id,
      title: title,
      year: 2020,
      genreIds: const [],
      genreNames: const [],
    );

/// Seed di un film nella lista "da vedere" via database (il controller non
/// ha più un addToWatchlist: le azioni sono toggle su film già estratti).
Future<void> seedWatchlist(RandomController c, Movie m) async {
  await c.app.db.addWatchlistMovie(m);
  await c.loadWatchlist();
}

void main() {
  late _FakeService service;
  late RandomController controller;

  setUp(() {
    service = _FakeService();
    controller =
        RandomController(AppController(MemoryDatabase(), service: service));
  });

  group('stato searched / candidati', () {
    test('discover senza candidati: searched true, current null, error null',
        () async {
      service.films = [];
      await controller.discover();

      expect(controller.searched, isTrue);
      expect(controller.suggestions, isEmpty);
      expect(controller.current, isNull);
      expect(controller.error, isNull);
      expect(controller.loading, isFalse);
    });

    test('discover con candidati: sceglie un current', () async {
      service.films = [film(1, 'A'), film(2, 'B')];
      await controller.discover();

      expect(controller.searched, isTrue);
      expect(controller.suggestions, hasLength(2));
      expect(controller.current, isNotNull);
      expect(['A', 'B'], contains(controller.current!.title));
    });

    test('prima del discover searched è false', () {
      expect(controller.searched, isFalse);
    });

    test('reset azzera searched e initError', () async {
      service.genresError = Exception('boom');
      await controller.loadGenres();
      expect(controller.initError, isNotNull);

      controller.reset();

      expect(controller.searched, isFalse);
      expect(controller.initError, isNull);
    });
  });

  group('errori separati init / discover', () {
    test('errore generi finisce in initError, non in error', () async {
      service.genresError = const MovieServiceException('Generi non arrivati');
      await controller.loadGenres();

      expect(controller.initError, 'Generi non arrivati');
      expect(controller.error, isNull);
    });

    test('errore discover finisce in error, searched resta false', () async {
      service.discoverError =
          const MovieServiceException('TMDB irraggiungibile');
      await controller.discover();

      expect(controller.error, 'TMDB irraggiungibile');
      expect(controller.initError, isNull);
      expect(controller.searched, isFalse);
      expect(controller.loading, isFalse);
    });

    test('reloadInit riprova e azzera initError', () async {
      service.genresError = Exception('boom');
      await controller.loadGenres();
      expect(controller.initError, isNotNull);

      service.genresError = null;
      await controller.reloadInit();

      expect(controller.initError, isNull);
      expect(controller.genres, hasLength(1));
    });
  });

  group('esclusione film già visti (P2-2)', () {
    test('discover scarta i candidati segnati come visti', () async {
      final app = AppController(MemoryDatabase(), service: service);
      // In produzione lo stato arriva da init(); qui lo impostiamo direttamente.
      app.watched = [
        const WatchedItem(tmdbId: 1, title: 'A', watchedAt: 1),
      ];
      final rc = RandomController(app);
      service.films = [film(1, 'A'), film(2, 'B')];

      await rc.discover();

      expect(rc.suggestions.map((m) => m.title), ['B']);
      expect(rc.current?.title, 'B');
      expect(rc.searched, isTrue);
      expect(rc.error, isNull);
    });

    test('match per titolo anche senza tmdbId (film mock)', () async {
      final app = AppController(MemoryDatabase(), service: service);
      app.watched = [
        const WatchedItem(tmdbId: null, title: 'A', watchedAt: 1),
      ];
      final rc = RandomController(app);
      service.films = [
        film(-1, 'A'), // mock: id negativo
        film(2, 'B'),
      ];

      await rc.discover();

      expect(rc.suggestions.map((m) => m.title), ['B']);
    });

    test('se tutti i candidati sono visti: niente current, searched true',
        () async {
      final app = AppController(MemoryDatabase(), service: service);
      app.watched = [
        const WatchedItem(tmdbId: 1, title: 'A', watchedAt: 1),
        const WatchedItem(tmdbId: 2, title: 'B', watchedAt: 2),
      ];
      final rc = RandomController(app);
      service.films = [film(1, 'A'), film(2, 'B')];

      await rc.discover();

      expect(rc.suggestions, isEmpty);
      expect(rc.current, isNull);
      expect(rc.searched, isTrue);
      expect(rc.error, isNull);
    });
  });

  group('pool e "Rigira" senza nuove chiamate (P4/P7)', () {
    test('discover chiama il servizio una volta; rigira pesca dal pool',
        () async {
      service.films = [film(1, 'A'), film(2, 'B'), film(3, 'C')];
      await controller.discover();
      expect(service.discoverChiamate, 1);
      final primo = controller.current!.title;

      await controller.nextSuggestion();

      expect(service.discoverChiamate, 1); // pool, non rete
      expect(controller.current!.title, isNot(primo));
    });

    test('displayCount mostra più film senza duplicati', () async {
      service.films = [
        film(1, 'A'),
        film(2, 'B'),
        film(3, 'C'),
        film(4, 'D'),
        film(5, 'E'),
      ];
      controller.setDisplayCount(3);
      await controller.discover();

      expect(controller.results, hasLength(3));
      final titoli = controller.results.map((m) => m.title).toList();
      expect(titoli.toSet(), hasLength(3)); // nessun duplicato
    });

    test('candidati meno di displayCount: results più corti (trovati solo)',
        () async {
      service.films = [film(1, 'A'), film(2, 'B')];
      controller.setDisplayCount(3);
      await controller.discover();

      expect(controller.results, hasLength(2));
      expect(controller.searched, isTrue);
    });

    test('setDisplayCount clamp tra 1 e 10', () {
      controller.setDisplayCount(0);
      expect(controller.displayCount, 1);
      controller.setDisplayCount(50);
      expect(controller.displayCount, 10);
      controller.setDisplayCount(4);
      expect(controller.displayCount, 4);
    });

    test('cambiare displayCount completa la vetrina dal pool, senza rete',
        () async {
      service.films = [film(1, 'A'), film(2, 'B'), film(3, 'C')];
      await controller.discover();
      expect(controller.results, hasLength(1));

      controller.setDisplayCount(3);

      expect(controller.results, hasLength(3));
      expect(service.discoverChiamate, 1);
    });
  });

  group('cronologia automatica (P5)', () {
    test('ogni estrazione finisce in history con tmdb_id e mode random',
        () async {
      service.films = [film(1, 'A'), film(2, 'B')];
      await controller.discover();

      var history = await controller.app.db.getHistory();
      expect(history, isNotEmpty);
      expect(history.first.mode, 'random');
      expect(history.first.tmdbId, isNotNull);
      expect(history.first.movieTitle, controller.results.first.title);

      await controller.nextSuggestion();
      history = await controller.app.db.getHistory();
      expect(history, hasLength(2)); // entrambi i film estratti
    });

    test('la history si tiene agli ultimi 5 film', () async {
      service.films = [
        film(1, 'A'),
        film(2, 'B'),
        film(3, 'C'),
        film(4, 'D'),
        film(5, 'E'),
        film(6, 'F'),
      ];
      controller.setDisplayCount(6);
      await controller.discover();

      final history = await controller.app.db.getHistory();
      expect(history, hasLength(5)); // 6 estratti → tenuti gli ultimi 5
    });
  });

  group('checkbox "Includi anche i film già visti"', () {
    test('OFF (default): i visti sono esclusi', () {
      expect(controller.includeWatched, isFalse);
    });

    test('ON: i film visti restano candidati', () async {
      final app = AppController(MemoryDatabase(), service: service);
      app.watched = [
        const WatchedItem(tmdbId: 1, title: 'A', watchedAt: 1),
      ];
      final rc = RandomController(app);
      service.films = [film(1, 'A'), film(2, 'B')];

      rc.setIncludeWatched(true);
      await rc.discover();

      expect(rc.suggestions.map((m) => m.title), containsAll(['A', 'B']));
      expect(rc.allCandidatesWatched, isFalse);
    });

    test('tutti i candidati visti + checkbox OFF: allCandidatesWatched true',
        () async {
      final app = AppController(MemoryDatabase(), service: service);
      app.watched = [
        const WatchedItem(tmdbId: 1, title: 'A', watchedAt: 1),
        const WatchedItem(tmdbId: 2, title: 'B', watchedAt: 2),
      ];
      final rc = RandomController(app);
      service.films = [film(1, 'A'), film(2, 'B')];

      await rc.discover();

      expect(rc.suggestions, isEmpty);
      expect(rc.allCandidatesWatched, isTrue);
      // Il messaggio dedicato alla UI è disponibile, non il generico.
      expect(rc.current, isNull);
    });

    test('reset azzera anche includeWatched', () async {
      controller.setIncludeWatched(true);
      controller.reset();
      expect(controller.includeWatched, isFalse);
      expect(controller.allCandidatesWatched, isFalse);
    });
  });

  group('filtri salvati', () {
    test('saveCurrentFilter salva lo stato completo dei filtri', () async {
      controller.setGenre(28);
      controller.minYear = 2000;
      controller.maxYear = 2010;
      controller.minRuntime = 90;
      controller.maxRuntime = 130;
      controller.minRating = 7;
      controller.setIncludeWatched(true);
      controller.setPickFromFavorites(true);

      await controller.saveCurrentFilter('Serata azionosa');

      expect(controller.savedFilters, hasLength(1));
      final f = controller.savedFilters.first;
      expect(f.name, 'Serata azionosa');
      expect(f.genreIds, [28]);
      expect(f.yearFrom, 2000);
      expect(f.yearTo, 2010);
      expect(f.runtimeMin, 90);
      expect(f.runtimeMax, 130);
      expect(f.minRating, 7);
      expect(f.includeWatched, isTrue);
      expect(f.pickFromFavorites, isTrue);
      expect(f.pickFromWatchlist, isFalse);
    });

    test('il conteggio film fa parte dei filtri salvati (P4)', () async {
      controller.setDisplayCount(3);
      await controller.saveCurrentFilter('Serata tripla');

      expect(controller.savedFilters.single.resultsCount, 3);

      controller.reset();
      expect(controller.displayCount, 1);

      controller.applySavedFilter(controller.savedFilters.single);
      expect(controller.displayCount, 3);
    });

    test('nome vuoto non salva nulla', () async {
      await controller.saveCurrentFilter('   ');
      expect(controller.savedFilters, isEmpty);
    });

    test('applySavedFilter ripristina lo stato e sincronizza la UI', () async {
      controller.setGenre(28);
      controller.minYear = 2000;
      await controller.saveCurrentFilter('F');
      final f = controller.savedFilters.first;

      // Cambia tutto, poi riapplica il filtro salvato.
      controller.reset();
      controller.applySavedFilter(f);

      expect(controller.genreId, 28);
      expect(controller.minYear, 2000);
      expect(controller.minRating, 0);
      expect(controller.includeWatched, isFalse);
    });

    test('rinomina ed elimina funzionano', () async {
      await controller.saveCurrentFilter('Vecchio');
      final id = controller.savedFilters.first.id!;

      await controller.renameSavedFilter(id, 'Nuovo');
      expect(controller.savedFilters.single.name, 'Nuovo');

      await controller.deleteSavedFilter(id);
      expect(controller.savedFilters, isEmpty);
    });

    test('salvare con un nome esistente sostituisce il vecchio', () async {
      await controller.saveCurrentFilter('Dup');
      await controller.saveCurrentFilter('Dup');
      expect(controller.savedFilters, hasLength(1));
    });
  });

  group('lista "da vedere" e filtro automatico', () {
    test('autoFilter null con meno di 3 film', () async {
      await seedWatchlist(controller, film(1, 'A'));
      await seedWatchlist(controller, film(2, 'B'));
      expect(controller.watchlist, hasLength(2));
      expect(controller.autoFilter, isNull);
    });

    test('con 3 film l\'autoFilter si attiva e rispecchia la lista', () async {
      // Anni 2010–2020: con anno corrente cadono tutti nell'intervallo
      // più recente [anno-24, anno] (età ≤ 24).
      await seedWatchlist(controller,
          Movie(id: 1, title: 'A', year: 2010, genreIds: const [28]));
      await seedWatchlist(controller,
          Movie(id: 2, title: 'B', year: 2015, genreIds: const [28]));
      await seedWatchlist(controller,
          Movie(id: 3, title: 'C', year: 2020, genreIds: const [35]));

      expect(controller.autoFilter, isNotNull);
      expect(controller.autoFilter!.name, SavedFilter.autoFilterName);
      expect(controller.autoFilter!.genreIds, [28]);
      final annoCorrente = DateTime.now().year;
      expect(controller.autoFilter!.yearTo, annoCorrente);
      expect(controller.autoFilter!.yearFrom, annoCorrente - 24);
    });

    test('rimuovere un film ricalcola (sotto 3 → null)', () async {
      await seedWatchlist(controller, film(1, 'A'));
      await seedWatchlist(controller, film(2, 'B'));
      await seedWatchlist(controller, film(3, 'C'));
      expect(controller.autoFilter, isNotNull);

      await controller.app.db
          .removeWatchlistMovie(controller.watchlist.last.rowId!);
      await controller.loadWatchlist();
      expect(controller.watchlist, hasLength(2));
      expect(controller.autoFilter, isNull);
    });

    test('toggleWatchlist: toggle due volte non duplica (toggle)', () async {
      await controller.toggleWatchlist(film(1, 'A'));
      expect(controller.watchlist, hasLength(1));
      expect(controller.isInWatchlist(film(1, 'A')), isTrue);

      await controller.toggleWatchlist(film(1, 'A'));
      expect(controller.watchlist, isEmpty);
      expect(controller.isInWatchlist(film(1, 'A')), isFalse);
    });

    test('toggleFavorite: toggle due volte non duplica (toggle)', () async {
      await controller.toggleFavorite(film(1, 'A'));
      expect(controller.favorites, hasLength(1));
      expect(controller.isFavorite(film(1, 'A')), isTrue);

      await controller.toggleFavorite(film(1, 'A'));
      expect(controller.favorites, isEmpty);
    });
  });

  group('estrazione dalle liste salvate (checkbox sorgente)', () {
    test('con "Scegli dai preferiti" estrae dalle liste, senza servizio',
        () async {
      await controller.app.db.addFavorite(film(1, 'A'));
      await controller.loadFavorites();
      await seedWatchlist(controller, film(2, 'B'));
      controller.setPickFromFavorites(true);

      await controller.discover();

      // Solo i preferiti: il film "B" della watchlist non deve uscire.
      expect(controller.suggestions.map((m) => m.title), ['A']);
      expect(controller.current?.title, 'A');
      expect(controller.listEmpty, isFalse);
      expect(controller.searched, isTrue);
    });

    test('union di entrambe le liste senza duplicati', () async {
      await controller.app.db.addFavorite(film(1, 'A'));
      await controller.loadFavorites();
      await seedWatchlist(controller, film(1, 'A')); // stesso titolo
      await seedWatchlist(controller, film(2, 'B'));
      controller.setPickFromFavorites(true);
      controller.setPickFromWatchlist(true);

      await controller.discover();

      expect(controller.suggestions.map((m) => m.title), ['A', 'B']);
    });

    test('i filtri attivi si applicano ai film delle liste', () async {
      await seedWatchlist(controller,
          Movie(id: 1, title: 'Corto', year: 2000, durationMinutes: 80));
      await seedWatchlist(controller,
          Movie(id: 2, title: 'Lungo', year: 2005, durationMinutes: 150));
      await seedWatchlist(controller,
          Movie(id: 3, title: 'Vecchio', year: 2020, durationMinutes: 150));
      controller.setPickFromWatchlist(true);
      controller.minRuntime = 100;
      controller.maxYear = 2010;

      await controller.discover();

      // 'Corto' fuori per durata (80 < 100), 'Vecchio' fuori per anno
      // (2020 > 2010): resta solo 'Lungo'.
      expect(controller.suggestions.map((m) => m.title), ['Lungo']);
    });

    test('nessun film coerente: listEmpty true e nessun current', () async {
      await seedWatchlist(controller, film(1, 'A'));
      controller.setPickFromWatchlist(true);
      controller.minRating = 9.5; // nessuno lo supera

      await controller.discover();

      expect(controller.listEmpty, isTrue);
      expect(controller.suggestions, isEmpty);
      expect(controller.current, isNull);
      expect(controller.searched, isTrue);
    });

    test('il pool delle liste non ripropone lo stesso film di fila', () async {
      await seedWatchlist(controller, film(1, 'A'));
      await seedWatchlist(controller, film(2, 'B'));
      controller.setPickFromWatchlist(true);

      await controller.discover();
      final primo = controller.current!.title;
      await controller.nextSuggestion();

      expect(controller.current!.title, isNot(primo));
      expect(controller.results, hasLength(1));
    });

    test('i film visti sono esclusi se la checkbox è OFF', () async {
      final app = AppController(MemoryDatabase(), service: service);
      app.watched = [
        const WatchedItem(tmdbId: 1, title: 'A', watchedAt: 1),
      ];
      final rc = RandomController(app);
      await seedWatchlist(rc, film(1, 'A'));
      await seedWatchlist(rc, film(2, 'B'));
      rc.setPickFromWatchlist(true);

      await rc.discover();

      expect(rc.suggestions.map((m) => m.title), ['B']);
    });

    test('le checkbox sorgente fanno parte dei filtri salvati', () async {
      controller.setPickFromFavorites(true);
      await controller.saveCurrentFilter('Da preferiti');
      final f = controller.savedFilters.single;
      expect(f.pickFromFavorites, isTrue);
      expect(f.pickFromWatchlist, isFalse);

      controller.reset();
      controller.applySavedFilter(f);
      expect(controller.pickFromFavorites, isTrue);
      expect(controller.pickFromWatchlist, isFalse);
    });
  });

  group('filtro automatico "Dalla mia lista" (unione liste)', () {
    test('si calcola su preferiti + da vedere, non solo watchlist', () async {
      // 2 preferiti + 1 da vedere = 3 film: il filtro si attiva anche se
      // la sola watchlist avrebbe meno di 3 film.
      await controller.app.db.addFavorite(film(1, 'A'));
      await controller.app.db.addFavorite(film(2, 'B'));
      await controller.loadFavorites();
      await seedWatchlist(controller, film(3, 'C'));

      expect(controller.watchlist, hasLength(1));
      expect(controller.autoFilter, isNotNull);
      expect(controller.autoFilterSourceCount, 3);
    });

    test('rimuovere un preferito ricalcola il filtro automatico', () async {
      await controller.app.db.addFavorite(film(1, 'A'));
      await controller.app.db.addFavorite(film(2, 'B'));
      await controller.loadFavorites();
      await seedWatchlist(controller, film(3, 'C'));
      expect(controller.autoFilter, isNotNull);

      final rowId = controller.favorites.first.rowId!;
      await controller.app.db.removeFavorite(rowId);
      await controller.loadFavorites();

      expect(controller.autoFilterSourceCount, 2);
      expect(controller.autoFilter, isNull);
    });
  });

  group('badge filtri attivi (mod 4)', () {
    test('activeFiltersCount conta durata/anno/voto, non il genere', () {
      expect(controller.activeFiltersCount, 0);

      controller.minRuntime = 60;
      expect(controller.activeFiltersCount, 1); // durata

      controller.maxRuntime = 120;
      expect(controller.activeFiltersCount, 1); // durata = un solo conteggio

      controller.minYear = 2000;
      expect(controller.activeFiltersCount, 2); // + anno

      controller.minRating = 7;
      expect(controller.activeFiltersCount, 3); // + voto

      // il genere NON entra nel badge dei filtri attivi
      controller.setGenre(28);
      expect(controller.activeFiltersCount, 3);
    });
  });
}
