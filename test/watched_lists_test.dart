import 'dart:io';

import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/history_entry.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/models/watched_item.dart';
import 'package:film_picker/screens/lists_screen.dart';
import 'package:film_picker/screens/movie_detail_screen.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/database_sqlite.dart';
import 'package:film_picker/services/movie_service.dart';
import 'package:film_picker/widgets/movie_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Servizio minimo: ListsScreen NON chiama TMDB (legge solo la cache locale),
/// ma AppController usa il servizio per l'arricchimento snapshot best-effort.
class _FakeSvc implements MovieService {
  @override
  String get name => 'Fake';

  @override
  void clearCache() {}

  @override
  Future<List<Genre>> genres() async => const [];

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

/// Pumpa ListsScreen con AppController e attende il primo settle.
///
/// NON chiama [AppController.init]: sotto fake-async la lettura del secure
/// storage (channel di piattaforma) non completa e il test va in timeout.
/// I dati di partenza si seminano con [AppController.markWatched], che popola
/// sia il DB sia la cache in memoria `watched` (quella che legge `watchedFor`,
/// usata dal toggle per decidere "rimuovi" invece di "aggiungi").
Future<AppController> _pumpLists(
  WidgetTester tester,
  MemoryDatabase db, {
  List<Movie> seedWatched = const [],
}) async {
  final app = AppController(db, service: _FakeSvc());
  for (final m in seedWatched) {
    await app.markWatched(m);
  }
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
      ],
      child: const MaterialApp(home: ListsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('Scheda Visti: mostra i film e la rimozione è silenziosa',
      (tester) async {
    final db = MemoryDatabase();
    final app = await _pumpLists(
      tester,
      db,
      seedWatched: const [
        Movie(id: 500001, title: 'Film Visto A', year: 2000),
        Movie(id: 500002, title: 'Film Visto B', year: 2001),
      ],
    );

    // Va sulla scheda Visti.
    await tester.tap(find.textContaining('Visti ('));
    await tester.pumpAndSettle();
    expect(find.text('Film Visto A'), findsOneWidget);
    expect(find.text('Film Visto B'), findsOneWidget);

    // Rimuove "Film Visto A": nessun messaggio e nessun "Annulla" — lo stato
    // si capisce dalle icone e dai contatori delle schede. La scheda Visti
    // elenca i film dal più recente, quindi il pulsante si individua dentro
    // la card di A (non per indice).
    final cardA = find.ancestor(
      of: find.text('Film Visto A'),
      matching: find.byType(MovieCard),
    );
    await tester.tap(find.descendant(
      of: cardA,
      matching: find.byIcon(Icons.close),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('rimosso dai visti'), findsNothing);
    expect(app.watched, hasLength(1));
    expect(find.text('Film Visto A'), findsNothing);
    expect(find.text('Film Visto B'), findsOneWidget);
  });

  testWidgets(
      'Un film segnato visto da un\'altra schermata appare subito in Visti',
      (tester) async {
    final db = MemoryDatabase();
    final app = await _pumpLists(tester, db);

    await tester.tap(find.textContaining('Visti ('));
    await tester.pumpAndSettle();
    expect(find.text('Film Nuovo Visto'), findsNothing);

    // Simula la segnatura fatta dalla ricerca / scheda film: AppController
    // notifica e ListsScreen ricarica senza dover rientrare nella schermata.
    await app.markWatched(
        const Movie(id: 500003, title: 'Film Nuovo Visto', year: 2021));
    await tester.pumpAndSettle();
    expect(find.text('Film Nuovo Visto'), findsOneWidget);
  });

  testWidgets(
      'Segnando un film come visto esce da "Da vedere" ed entra in "Visti"',
      (tester) async {
    final db = MemoryDatabase();
    await db.init();
    await db.addWatchlistMovie(
        const Movie(id: 500010, title: 'In Da Vedere', year: 2020));
    final app = await _pumpLists(tester, db);

    // Contatori iniziali.
    expect(find.textContaining('Da vedere (1)'), findsOneWidget);
    expect(find.textContaining('Visti (0)'), findsOneWidget);

    // Dalla scheda "Da vedere" lo segna come visto.
    await tester.tap(find.textContaining('Da vedere ('));
    await tester.pumpAndSettle();
    expect(find.text('In Da Vedere'), findsOneWidget);
    await tester.tap(find.byKey(const Key('watchlist-toggle-0')));
    await tester.pumpAndSettle();

    // Uscito da "Da vedere", entrato in "Visti", contatori aggiornati e
    // nessun banner intermedio.
    expect(find.textContaining('Da vedere (0)'), findsOneWidget);
    expect(find.textContaining('Visti (1)'), findsOneWidget);
    expect(find.text('In Da Vedere'), findsNothing);
    expect(find.textContaining('aggiunto ai visti'), findsNothing);
    expect(find.textContaining('rimosso dai visti'), findsNothing);
    expect(
        app.isWatched(
            const Movie(id: 500010, title: 'In Da Vedere', year: 2020)),
        isTrue);

    // Conferma nella scheda Visti.
    await tester.tap(find.textContaining('Visti ('));
    await tester.pumpAndSettle();
    expect(find.text('In Da Vedere'), findsOneWidget);
  });

  test('markWatched rimuove il film da "Da vedere" (DB e cache)', () async {
    final db = MemoryDatabase();
    await db.init();
    const m = Movie(id: 500020, title: 'In Da Vedere', year: 2020);
    await db.addWatchlistMovie(m);
    final app = AppController(db, service: _FakeSvc());
    await app.init();
    expect(app.watchlist, hasLength(1));
    await app.markWatched(m);
    expect(app.watchlist, isEmpty);
    expect(await db.getWatchlist(), isEmpty);
    expect(app.isWatched(m), isTrue);
  });

  test('all\'avvio i film già visti non restano in "Da vedere"', () async {
    final db = MemoryDatabase();
    await db.init();
    const m = Movie(id: 500021, title: 'Già Visto In Lista', year: 2019);
    await db.addWatchlistMovie(m);
    await db.addWatched(
        WatchedItem(tmdbId: m.id, title: m.title, watchedAt: 1700000000000));
    final app = AppController(db, service: _FakeSvc());
    await app.init();
    expect(app.watchlist, isEmpty);
    expect(app.watched, hasLength(1));
    expect(await db.getWatchlist(), isEmpty);
  });

  testWidgets(
      'Cronologia: il tab risponde e toccando un film si apre la scheda',
      (tester) async {
    final db = MemoryDatabase();
    await db.init();
    await db.addHistory(const HistoryEntry(
      movieTitle: 'Film Cronistoria',
      mode: 'random',
      pickedAt: 1700000000000,
      tmdbId: 500030,
    ));
    await _pumpLists(tester, db);

    // Il tab Cronologia risponde.
    await tester.tap(find.textContaining('Cronologia'));
    await tester.pumpAndSettle();
    expect(find.text('Film Cronistoria'), findsOneWidget);

    // Toccando il film in cronologia si apre la sua scheda, come nelle
    // altre liste.
    await tester.tap(find.byKey(const Key('history-tile-0')));
    await tester.pumpAndSettle();
    expect(find.byType(MovieDetailScreen), findsOneWidget);
    expect(find.text('Film Cronistoria'), findsWidgets);
  });

  test('addWatched non crea duplicati (stesso tmdb_id o stesso titolo)',
      () async {
    final db = MemoryDatabase();
    const ora = 1700000000000;
    await db.addWatched(
        WatchedItem(tmdbId: 500001, title: 'Duplicato', watchedAt: ora));
    await db.addWatched(
        WatchedItem(tmdbId: 500001, title: 'Duplicato', watchedAt: ora));
    // Stesso titolo ma id diverso: l'identità nel DB è tmdb_id O titolo.
    await db.addWatched(
        WatchedItem(tmdbId: 500002, title: 'Duplicato', watchedAt: ora));
    expect(await db.getWatched(), hasLength(1));
  });

  test(
      'I dati (visti, preferiti, impostazioni) sopravvivono alla chiusura '
      '(SQLite reale, file temporaneo)', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('fp_watched_persist_');
    // Il file DB va in una directory temporanea: il channel path_provider è
    // intercettato (stesso pattern dell'audit di persistenza precedente).
    // path_provider usa StandardMethodCodec, non JSON.
    const channel = 'plugins.flutter.io/path_provider';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(channel),
            (MethodCall call) async {
      if (call.method == 'getApplicationSupportDirectory' ||
          call.method == 'getApplicationDocumentsDirectory') {
        return dir.path;
      }
      return null;
    });

    // Sessione 1: scrive dati e chiude (come alla chiusura dell'app).
    final db1 = SqliteDatabase();
    await db1.init();
    const ora = 1700000000000;
    await db1.addWatched(
        WatchedItem(tmdbId: 600001, title: 'Film Persistente', watchedAt: ora));
    // Doppio inserimento: il dedup non deve creare duplicati.
    await db1.addWatched(
        WatchedItem(tmdbId: 600001, title: 'Film Persistente', watchedAt: ora));
    await db1.addFavorite(
        const Movie(id: 600002, title: 'Preferito Persistente', year: 2001));
    await db1.setSetting('theme_mode', 'dark');
    await db1.close();

    // Sessione 2: riapre lo stesso file e verifica che tutto ci sia.
    final db2 = SqliteDatabase();
    await db2.init();
    final visti = await db2.getWatched();
    expect(visti, hasLength(1));
    expect(visti.first.title, 'Film Persistente');
    expect(await db2.getFavorites(), hasLength(1));
    expect(await db2.getSetting('theme_mode'), 'dark');

    final app = AppController(db2);
    await app.init();
    expect(app.watched, hasLength(1));
    expect(app.favorites, hasLength(1));
    expect(app.themeMode, ThemeMode.dark);

    await db2.close();
    await dir.delete(recursive: true);
  });
}
