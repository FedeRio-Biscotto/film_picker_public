import 'dart:async';

import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/screens/movie_detail_screen.dart';
import 'package:film_picker/screens/search_screen.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Servizio finto per la ricerca: registra le query e permette di controllare
/// risultati, ritardi ed errori. Nessuna rete reale.
class _FakeSearchService implements MovieService {
  /// Una voce per ogni chiamata a search, con la query ricevuta.
  final List<String> searchChiamate = [];

  List<Movie> risultati = [];
  Duration ritardo = Duration.zero;
  Object? errore;

  /// Query la cui risposta va completata a mano dal test (per la prova dei
  /// "risultati vecchi"): search restituisce la loro future.
  final Map<String, Completer<List<Movie>>> risposteManuali = {};

  @override
  String get name => 'FakeSearch';

  @override
  void clearCache() {}

  @override
  Future<List<Genre>> genres() async => const [];

  @override
  Future<List<Movie>> search(String query) async {
    searchChiamate.add(query);
    if (errore != null) throw errore!;
    final manuale = risposteManuali[query];
    if (manuale != null) return manuale.future;
    if (ritardo > Duration.zero) await Future.delayed(ritardo);
    return risultati;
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
  }) async =>
      risultati;

  @override
  Future<MovieDetail?> getDetails(int? id) async => null;
}

Movie _film(int id, String title, [int year = 2020]) =>
    Movie(id: id, title: title, year: year);

/// Pumpa la SearchScreen con AppController su MemoryDatabase e un servizio
/// finto (stessa struttura di test/random_screen_test.dart).
Future<({AppController app, _FakeSearchService service})> _pump(
  WidgetTester tester, {
  _FakeSearchService? service,
}) async {
  final svc = service ?? _FakeSearchService();
  final app = AppController(MemoryDatabase(), service: svc);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
      ],
      child: const MaterialApp(home: SearchScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return (app: app, service: svc);
}

/// Tappa un widget per key portandolo in vista (pattern dei test esistenti).
Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Testo vuoto (o solo spazi) non provoca richieste',
      (tester) async {
    final service = (await _pump(tester)).service;
    final field = find.byKey(const Key('search-field'));

    await tester.enterText(field, '   ');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(service.searchChiamate, isEmpty);

    await tester.enterText(field, '');
    await tester.pump();
    expect(service.searchChiamate, isEmpty);
  });

  testWidgets(
      'Debounce 400 ms: una sola richiesta quando si smette di digitare',
      (tester) async {
    final service = (await _pump(tester)).service;
    final field = find.byKey(const Key('search-field'));

    await tester.enterText(field, 'm');
    await tester.pump();
    await tester.enterText(field, 'ma');
    await tester.pump();
    await tester.enterText(field, 'matrix');
    await tester.pump(); // il timer non è ancora scaduto
    expect(service.searchChiamate, isEmpty);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(service.searchChiamate, ['matrix']);
  });

  testWidgets('I risultati mostrano titolo e anno; il tap apre la scheda',
      (tester) async {
    final service = _FakeSearchService()
      ..risultati = [_film(900001, 'Film Alpha', 2015)];
    await _pump(tester, service: service);

    await tester.enterText(find.byKey(const Key('search-field')), 'alpha');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Film Alpha'), findsOneWidget);
    expect(find.text('2015'), findsOneWidget);

    await tester.tap(find.text('Film Alpha'));
    await tester.pumpAndSettle();
    expect(find.byType(MovieDetailScreen), findsOneWidget);
  });

  testWidgets('I risultati di una query precedente non sovrascrivono i nuovi',
      (tester) async {
    final service = _FakeSearchService()
      ..risposteManuali['lenta'] = Completer()
      ..risposteManuali['veloce'] = Completer();
    await _pump(tester, service: service);
    final field = find.byKey(const Key('search-field'));

    await tester.enterText(field, 'lenta');
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.searchChiamate, ['lenta']);

    await tester.enterText(field, 'veloce');
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.searchChiamate, ['lenta', 'veloce']);

    // La risposta più recente arriva prima; quella vecchia arriva dopo.
    service.risposteManuali['veloce']!.complete([_film(1, 'Film Veloce')]);
    await tester.pumpAndSettle();
    expect(find.text('Film Veloce'), findsOneWidget);

    service.risposteManuali['lenta']!.complete([_film(2, 'Film Lenta')]);
    await tester.pumpAndSettle();
    expect(find.text('Film Veloce'), findsOneWidget);
    expect(find.text('Film Lenta'), findsNothing);
  });

  testWidgets('Errore di rete: stato dedicato e riprova', (tester) async {
    final service = _FakeSearchService()
      ..errore = MovieServiceException('Connessione TMDB fallita.');
    await _pump(tester, service: service);

    await tester.enterText(find.byKey(const Key('search-field')), 'matrix');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Ricerca non riuscita'), findsOneWidget);
    expect(find.text('Connessione TMDB fallita.'), findsOneWidget);

    // Riprova: con il servizio sanato, la stessa query riporta risultati.
    service
      ..errore = null
      ..risultati = [_film(7, 'Film Riprovato', 2019)];
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();

    expect(service.searchChiamate, ['matrix', 'matrix']);
    expect(find.text('Film Riprovato'), findsOneWidget);
  });

  testWidgets('Nessun risultato: stato dedicato col titolo cercato',
      (tester) async {
    await _pump(tester); // risultati vuoti di default
    await tester.enterText(find.byKey(const Key('search-field')), 'xyzabc');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Nessun risultato'), findsOneWidget);
    // Il titolo cercato compare nel sottotitolo (il campo di ricerca lo
    // contiene anch'esso, per questo si matcha la frase completa).
    expect(find.textContaining('Nessun film trovato per "xyzabc"'),
        findsOneWidget);
  });

  testWidgets('Dai risultati: preferiti, da vedere e Visto con doppio clic',
      (tester) async {
    final service = _FakeSearchService()
      ..risultati = [_film(42, 'Film Azioni', 2018)];
    final app = (await _pump(tester, service: service)).app;

    await tester.enterText(find.byKey(const Key('search-field')), 'azioni');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    // Preferiti: lo stato va nel controller (fonte unica di tutte le liste).
    await _tapKey(tester, 'actions-preferiti-0');
    expect(app.favorites, hasLength(1));

    // Da vedere: stessa cosa.
    await _tapKey(tester, 'actions-da-vedere-0');
    expect(app.watchlist, hasLength(1));

    // Visto: primo clic = segna.
    await _tapKey(tester, 'actions-visto-0');
    expect(await app.db.getWatched(), hasLength(1));
    // Il film segnato come visto esce da "Da vedere" (era appena stato
    // aggiunto sopra): un film visto non resta nella lista.
    expect(app.watchlist, isEmpty);

    // Second clic = rimuove: nessun messaggio né "Annulla" (lo stato si
    // capisce dalle icone).
    await _tapKey(tester, 'actions-visto-0');
    expect(find.textContaining('rimosso dai visti'), findsNothing);
    expect(find.textContaining('aggiunto ai visti'), findsNothing);
    expect(await app.db.getWatched(), isEmpty);
  });
}
