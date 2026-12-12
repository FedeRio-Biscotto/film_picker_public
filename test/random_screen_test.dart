import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/controllers/random_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/screens/random_screen.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';
import 'package:film_picker/widgets/state_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Servizio finto che registra i parametri di discover: così i test verificano
/// sia gli effetti UI sia cosa arriva davvero al servizio.
class _FakeService implements MovieService {
  List<Movie> films = [];

  /// Una voce per ogni chiamata a discover, con i filtri ricevuti.
  final List<
      ({
        int? minYear,
        int? maxYear,
        int? minRuntime,
        int? maxRuntime,
        double? minRating
      })> discoverChiamate = [];

  @override
  String get name => 'Fake';

  @override
  void clearCache() {}

  @override
  Future<List<Genre>> genres() async => const [Genre(id: 28, name: 'Azione')];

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
    discoverChiamate.add((
      minYear: minYear,
      maxYear: maxYear,
      minRuntime: minRuntime,
      maxRuntime: maxRuntime,
      minRating: minRating,
    ));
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

/// Pumpa la RandomScreen con AppController su MemoryDatabase e un servizio
/// finto (stessa struttura di test/random_controller_test.dart). Ritorna
/// controller e servizio per le asserzioni.
Future<({RandomController random, _FakeService service})> _pumpScreen(
  WidgetTester tester, {
  _FakeService? service,
}) async {
  final svc = service ?? _FakeService();
  final app = AppController(MemoryDatabase(), service: svc);
  final random = RandomController(app);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: random),
      ],
      child: const MaterialApp(home: RandomScreen()),
    ),
  );
  // Far completare le future di initState (loadGenres / loadFavorites).
  await tester.pumpAndSettle();
  return (random: random, service: svc);
}

/// Apre il pannello "Filtri" (chiuso di default). Lo porta in vista prima di
/// toccarlo: la schermata potrebbe essere già scrollata.
Future<void> _apriPannelloFiltri(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Filtri'));
  await tester.tap(find.text('Filtri'));
  await tester.pumpAndSettle();
}

/// Scrive in un TextField del pannello portandolo prima in vista.
/// Il pump finale committa il frame del testo digitato: senza, il frame
/// resta pendente e l'ensureVisible successivo calcola la geometria sul
/// layout vecchio — i tap sui bottoni in fondo al pannello mancavano il
/// bersaglio (offset fuori dalla finestra 800x600).
Future<void> _enter(WidgetTester tester, String key, String testo) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, testo);
  await tester.pump();
}

/// Tappa un testo portandolo in vista. Il pump dopo ensureVisible è
/// necessario: ensureVisible fa jumpTo (istantaneo) ma la transform del
/// render tree si aggiorna solo al frame successivo — senza, il tap
/// calcola le coordinate sul layout vecchio e manca il bersaglio.
Future<void> _tapTesto(WidgetTester tester, String testo) async {
  final finder = find.text(testo);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'Applica scrive i filtri nel controller senza riscoprire se non cercata',
      (tester) async {
    final (:random, :service) = await _pumpScreen(tester);
    expect(random.searched, isFalse);

    await _apriPannelloFiltri(tester);
    await _enter(tester, 'anno-min', '2000');
    await _enter(tester, 'anno-max', '2010');
    await _tapTesto(tester, 'Applica');

    expect(random.minYear, 2000);
    expect(random.maxYear, 2010);
    expect(random.minRuntime, isNull);
    expect(random.maxRuntime, isNull);
    // Nessuna ricerca era stata fatta: Applica non deve chiamare discover.
    expect(service.discoverChiamate, isEmpty);
  });

  testWidgets(
      'Applica richiama discover solo se era già stata fatta una ricerca',
      (tester) async {
    final (:random, :service) = await _pumpScreen(tester);

    // Prima ricerca tramite "Scegli un film" (campi vuoti → filtri null).
    await _tapTesto(tester, 'Scegli un film');
    expect(random.searched, isTrue);
    expect(service.discoverChiamate, hasLength(1));
    expect(service.discoverChiamate.first.minYear, isNull);

    // Ora cambia i filtri e Applica: deve riscoprire con i nuovi parametri.
    await _apriPannelloFiltri(tester);
    await _enter(tester, 'anno-min', '2001');
    await _tapTesto(tester, 'Applica');

    expect(service.discoverChiamate, hasLength(2));
    expect(service.discoverChiamate.last.minYear, 2001);
    expect(random.minYear, 2001);
  });

  testWidgets("min>max mostra l'errore inline e non applica nulla",
      (tester) async {
    final (:random, :service) = await _pumpScreen(tester);

    await _apriPannelloFiltri(tester);
    await _enter(tester, 'anno-min', '2010');
    await _enter(tester, 'anno-max', '2000');
    await _tapTesto(tester, 'Applica');

    expect(find.textContaining('anno minimo è maggiore'), findsOneWidget);
    expect(find.byKey(const Key('filtri-error')), findsOneWidget);
    // Nulla è stato scritto nel controller e non è partita nessuna ricerca.
    expect(random.minYear, isNull);
    expect(random.maxYear, isNull);
    expect(service.discoverChiamate, isEmpty);
  });

  testWidgets("testo non numerico mostra l'errore inline", (tester) async {
    final random = (await _pumpScreen(tester)).random;

    await _apriPannelloFiltri(tester);
    await _enter(tester, 'durata-min', 'abc');
    await _tapTesto(tester, 'Applica');

    expect(find.textContaining('numero intero valido'), findsOneWidget);
    expect(random.minRuntime, isNull);
  });

  testWidgets('Azzera filtri resetta i campi del controller e i TextField',
      (tester) async {
    final random = (await _pumpScreen(tester)).random;

    await _apriPannelloFiltri(tester);
    await _enter(tester, 'anno-min', '1999');
    await _enter(tester, 'durata-max', '120');
    // Tasto del pannello: ha una Key dedicata, quindi non si confonde con
    // l'omonimo pulsante dell'empty state (qui comunque non visibile).
    final azzera = find.byKey(const Key('filtri-azzera'));
    await tester.ensureVisible(azzera);
    await tester.pump(); // committa il jumpTo di ensureVisible
    await tester.tap(azzera);
    await tester.pumpAndSettle();

    expect(random.minYear, isNull);
    expect(random.maxYear, isNull);
    expect(random.minRuntime, isNull);
    expect(random.maxRuntime, isNull);
    expect(random.minRating, 0);
    // I TextField risultano svuotati.
    final annoMin = tester.widget<TextField>(find.byKey(const Key('anno-min')));
    final durMax =
        tester.widget<TextField>(find.byKey(const Key('durata-max')));
    expect(annoMin.controller!.text, isEmpty);
    expect(durMax.controller!.text, isEmpty);
  });

  testWidgets('empty state menziona i filtri attivi e offre il reset',
      (tester) async {
    final service = _FakeService();
    service.films = []; // la ricerca non trova niente
    final random = (await _pumpScreen(tester, service: service)).random;

    // Imposta un filtro e cercaci dentro.
    await _apriPannelloFiltri(tester);
    await _enter(tester, 'anno-min', '2000');
    await _tapTesto(tester, 'Applica');
    await _tapTesto(tester, 'Scegli un film');

    expect(random.searched, isTrue);
    expect(find.text('Nessun candidato trovato'), findsOneWidget);
    expect(find.textContaining('Nessun candidato con questi filtri'),
        findsOneWidget);

    // Il reset dall'empty state azzera i filtri e toglie il riferimento ad
    // essi dal messaggio.
    final azzeraVuoto = find.descendant(
      of: find.byType(EmptyState),
      matching: find.text('Azzera filtri'),
    );
    await tester.ensureVisible(azzeraVuoto);
    await tester.tap(azzeraVuoto);
    await tester.pumpAndSettle();

    expect(random.minYear, isNull);
    expect(find.textContaining('allentarli'), findsOneWidget);
  });

  testWidgets(
      'Salvare il filtro include anno e durata digitati ma non applicati',
      (tester) async {
    final random = (await _pumpScreen(tester)).random;

    await _apriPannelloFiltri(tester);
    await _enter(tester, 'anno-min', '2000');
    await _enter(tester, 'anno-max', '2010');
    await _enter(tester, 'durata-min', '100');
    await _enter(tester, 'durata-max', '120');
    // Salva SENZA aver premuto "Applica": il pannello deve validare e
    // commitare i campi prima del dialog (altrimenti salvavano solo
    // voto e checkbox "visti", che sono immediati).
    final salva = find.byKey(const Key('filtri-salva'));
    await tester.ensureVisible(salva);
    await tester.tap(salva);
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('salva-filtro-nome')), 'Weekend');
    final conferma = find.descendant(
      of: find.byKey(const Key('dialog-salva-filtro')),
      matching: find.text('Salva'),
    );
    await tester.tap(conferma);
    await tester.pumpAndSettle();

    final f = random.savedFilters.single;
    expect(f.name, 'Weekend');
    expect(f.yearFrom, 2000);
    expect(f.yearTo, 2010);
    expect(f.runtimeMin, 100);
    expect(f.runtimeMax, 120);
  });

  testWidgets('"Scegli dai preferiti" estrae dalla lista salvata, senza TMDB',
      (tester) async {
    final (:random, :service) = await _pumpScreen(tester);
    await random.app.db.addFavorite(film(1, 'Preferito Salvato'));
    await random.loadFavorites();

    await _apriPannelloFiltri(tester);
    final checkbox = find.byKey(const Key('filtri-pick-favorites'));
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();

    await _tapTesto(tester, 'Scegli un film');

    expect(random.pickFromFavorites, isTrue);
    expect(random.current?.title, 'Preferito Salvato');
    // Estrazione dalle liste: il servizio TMDB non deve essere chiamato.
    expect(service.discoverChiamate, isEmpty);
  });
}
