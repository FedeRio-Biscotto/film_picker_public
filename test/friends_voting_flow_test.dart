import 'dart:math';

import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/controllers/friends_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/movie_detail.dart';
import 'package:film_picker/screens/friends_screen.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Servizio finto (stessa struttura di test/random_screen_test.dart):
/// generi fissi e ricerca per i Proposal "movie".
class _FakeService implements MovieService {
  @override
  String get name => 'Fake';

  @override
  void clearCache() {}

  @override
  Future<List<Genre>> genres() async => const [Genre(id: 28, name: 'Azione')];

  @override
  Future<List<Movie>> search(String query) async => [];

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
      [];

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

/// Pumpa la FriendsScreen con tre partecipanti (Alice, Bob, Clara) e le
/// proposte già complete: dispari = genere "Azione", dispari... no:
/// indice pari = genere, indice dispari = film. Ritorna il controller per
/// le asserzioni sullo stato dei voti.
Future<FriendsController> _pump(
  WidgetTester tester, {
  List<String> names = const ['Alice', 'Bob', 'Clara'],
  Random? rng,
}) async {
  final app = AppController(MemoryDatabase(), service: _FakeService());
  final friends = FriendsController(app, rng: rng);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: friends),
      ],
      child: const MaterialApp(home: FriendsScreen()),
    ),
  );
  // Far completare la future di initState (loadGenres).
  await tester.pumpAndSettle();
  for (final name in names) {
    friends.addParticipant(name: name);
  }
  for (var i = 0; i < friends.participants.length; i++) {
    final p = friends.participants[i];
    if (i.isEven) {
      friends.setProposalGenre(p.id, 28); // "Azione"
    } else {
      friends.setProposalMovie(p.id, film(100 + i, 'Film di ${p.name}'));
    }
  }
  await tester.pumpAndSettle();
  return friends;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  // In fase proposte la lista è un ListView pigro: con più partecipanti il
  // pulsante può non essere ancora costruito. Scorri finché appare.
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 20,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

FilledButton _filled(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

/// Un turno completo: Inizia → scelta → Continua (che porta alla schermata
/// di passaggio della persona successiva).
Future<void> _turno(WidgetTester tester, String proposta) async {
  await _tapText(tester, 'Inizia');
  await _tapText(tester, proposta);
  await _tapText(tester, 'Continua');
}

int? _groupValue(WidgetTester tester) =>
    tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue;

void main() {
  testWidgets('La votazione inizia con la schermata di passaggio del primo',
      (tester) async {
    await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');

    expect(find.text('Tocca a Alice'), findsOneWidget);
    expect(find.text('Passagli il telefono'), findsOneWidget);
    expect(find.text('Turno 1 di 3'), findsOneWidget);
    // Le scelte (lista proposte) non sono ancora visibili.
    expect(find.text('Alice: Azione'), findsNothing);
    // La fase proposte è nascosta.
    expect(find.text('Proposte'), findsNothing);
  });

  testWidgets('"Continua" si attiva solo quando la scelta è valida',
      (tester) async {
    await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');
    await _tapText(tester, 'Inizia');

    expect(_filled(tester, 'Continua').enabled, isFalse);
    await _tapText(tester, 'Bob: Film di Bob');
    expect(_filled(tester, 'Continua').enabled, isTrue);
  });

  testWidgets('Flusso completo a turni porta al riepilogo con vincitori',
      (tester) async {
    final friends = await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');

    await _turno(tester, 'Alice: Azione'); // Alice → idx 0
    expect(find.text('Tocca a Bob'), findsOneWidget);
    await _turno(tester, 'Bob: Film di Bob'); // Bob → idx 1
    expect(find.text('Tocca a Clara'), findsOneWidget);
    await _turno(tester, 'Alice: Azione'); // Clara → idx 0

    // Riepilogo in alto, risultati come prima sotto.
    expect(find.textContaining('Votazione completata'), findsOneWidget);
    expect(find.text('Risultati'), findsOneWidget);
    expect(find.text('Vincitore: Alice'), findsOneWidget);
    expect(find.textContaining('«Azione» — 2 voti'), findsOneWidget);
    expect(friends.voteCounts, {0: 2, 1: 1});
  });

  testWidgets('Chi vota dopo non vede i voti espressi dagli altri',
      (tester) async {
    await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');
    await _turno(tester, 'Alice: Azione'); // ora tocca a Bob

    // Alice ha votato ma nulla lo rivela: sulla schermata di passaggio non
    // c'è nessun conteggio in giro.
    expect(find.textContaining('voti'), findsNothing);

    // Solo dopo "Inizia" le opzioni: restano tutte e stesse e nessuna
    // traccia dei voti già espressi dagli altri.
    await _tapText(tester, 'Inizia');
    expect(find.text('Alice: Azione'), findsOneWidget);
    expect(find.text('Bob: Film di Bob'), findsOneWidget);
    expect(find.text('Clara: Azione'), findsOneWidget);
    expect(find.textContaining('voti'), findsNothing);
  });

  testWidgets('Indietro dal voto torna al passaggio e tiene il voto',
      (tester) async {
    final friends = await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');
    await _tapText(tester, 'Inizia');
    await _tapText(tester, 'Bob: Film di Bob'); // Alice vota idx 1
    await _tapText(tester, 'Indietro');

    // Si torna alla schermata di passaggio della stessa persona, voto salvo.
    expect(find.text('Tocca a Alice'), findsOneWidget);
    expect(friends.votes[friends.participants.first.id], 1);

    // Riaprendo il voto, la scelta precedente è pre-selezionata.
    await _tapText(tester, 'Inizia');
    expect(_groupValue(tester), 1);
    expect(_filled(tester, 'Continua').enabled, isTrue);
    await _tapText(tester, 'Continua');
    expect(find.text('Tocca a Bob'), findsOneWidget);
    // Un solo voto in lista: nessun doppione.
    expect(friends.votes.length, 1);
  });

  testWidgets('Il tasto di sistema back segue le stesse regole di Indietro',
      (tester) async {
    final friends = await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');
    await _tapText(tester, 'Inizia');
    await _tapText(tester, 'Bob: Film di Bob');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tocca a Alice'), findsOneWidget);
    expect(friends.votes[friends.participants.first.id], 1);
  });

  testWidgets('Dalla prima schermata il back chiede conferma per annullare',
      (tester) async {
    final friends = await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');

    // Prima persona: il back apre la conferma, non annulla subito.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Annullare la votazione?'), findsOneWidget);

    // "Mantieni la votazione": si resta alla handoff.
    await _tapText(tester, 'Mantieni la votazione');
    expect(find.text('Tocca a Alice'), findsOneWidget);

    // Di nuovo back e conferma: si torna alla fase proposte.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tapText(tester, 'Torna alle proposte');
    // Lista proposte nuova da zero: il pulsante è in fondo, va raggiunto.
    await tester.scrollUntilVisible(
      find.text('Passa alla votazione'),
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 20,
    );
    expect(find.text('Passa alla votazione'), findsOneWidget);
    expect(find.text('Tocca a Alice'), findsNothing);
    expect(friends.votes, isEmpty);
  });

  testWidgets('Tornando a chi ha già votato si mostra prima il passaggio',
      (tester) async {
    final friends = await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');
    await _turno(tester, 'Alice: Azione'); // Alice → 0
    await _turno(tester, 'Alice: Azione'); // Bob → 0; ora handoff di Clara

    // Back dall'handoff di Clara → handoff di Bob (già votato): niente
    // scelte visibili direttamente.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tocca a Bob'), findsOneWidget);
    expect(find.text('Bob vota per…'), findsNothing);

    // Solo dopo "Inizia" le sue scelte, col voto già espresso.
    await _tapText(tester, 'Inizia');
    expect(_groupValue(tester), 0);
    expect(friends.votes.length, 2);
  });

  testWidgets('Rivotare sovrascrive senza contare due volte', (tester) async {
    final friends = await _pump(tester);
    await _tapText(tester, 'Passa alla votazione');
    await _turno(tester, 'Bob: Film di Bob'); // Alice → 1
    await _turno(tester, 'Bob: Film di Bob'); // Bob → 1
    await _turno(tester, 'Bob: Film di Bob'); // Clara → 1; risultati

    expect(find.text('Vincitore: Bob'), findsOneWidget);

    // Torno indietro fino a Clara e cambio il suo voto.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tocca a Clara'), findsOneWidget);
    await _tapText(tester, 'Inizia');
    await _tapText(tester, 'Alice: Azione'); // sovrascrive 1 → 0
    await _tapText(tester, 'Continua');

    // Totale sempre 3: il voto precedente è stato sostituito, non sommato.
    expect(friends.votes.length, 3);
    expect(friends.voteCounts, {0: 1, 1: 2});
    expect(find.text('Vincitore: Bob'), findsOneWidget);
  });

  testWidgets('Parità: sorteggio disponibile come prima', (tester) async {
    final friends = await _pump(
      tester,
      names: const ['Alice', 'Bob', 'Clara', 'Dan'],
      rng: Random(7),
    );
    await _tapText(tester, 'Passa alla votazione');
    await _turno(tester, 'Alice: Azione'); // → 0
    await _turno(tester, 'Alice: Azione'); // → 0
    await _turno(tester, 'Bob: Film di Bob'); // → 1
    await _turno(tester, 'Bob: Film di Bob'); // → 1: parità 2 a 2

    expect(find.text('Parità!'), findsOneWidget);
    expect(find.text('Estrai il vincitore'), findsOneWidget);
    await _tapText(tester, 'Estrai il vincitore');

    expect(friends.tieBreakUsed, isTrue);
    expect(find.textContaining('Vincitore:'), findsOneWidget);
  });
}
