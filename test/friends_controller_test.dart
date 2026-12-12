import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/controllers/friends_controller.dart';
import 'package:film_picker/models/genre.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:film_picker/services/movie_service.dart';

void main() {
  late AppController app;
  late FriendsController controller;

  setUp(() {
    app = AppController(MemoryDatabase());
    controller = FriendsController(app);
  });

  group('proposte', () {
    test('addParticipant crea proposta di default (genere) non completa', () {
      controller.addParticipant(name: 'Alice');
      expect(controller.participants, hasLength(1));
      expect(controller.participants.first.name, 'Alice');
      expect(controller.participants.first.proposal.type, 'genre');
      expect(controller.allProposalsComplete, false);
    });

    test('allProposalsComplete solo quando tutte le proposte sono complete',
        () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.setProposalGenre('p1', 28);
      controller.setProposalGenre('p2', 18);

      expect(controller.allProposalsComplete, true);
    });

    test('setProposalMovie completa la proposta con il film', () {
      controller.addParticipant(name: 'Alice');
      controller.setProposalMovie(
        'p1',
        Movie(id: -1, title: 'Pulp Fiction', year: 1994),
      );

      expect(controller.participants.first.proposal.isComplete, true);
      expect(
          controller.participants.first.proposal.movie?.title, 'Pulp Fiction');
      expect(controller.participants.first.proposal.label, 'Pulp Fiction');
    });

    test('setProposalType azzera i dati della proposta', () {
      controller.addParticipant(name: 'Alice');
      controller.setProposalGenre('p1', 28);
      controller.setProposalType('p1', 'movie');

      final p = controller.participants.first.proposal;
      expect(p.type, 'movie');
      expect(p.genreId, isNull);
      expect(p.movie, isNull);
      expect(p.isComplete, false);
    });

    test('renameParticipant rifiuta nomi vuoti', () {
      controller.addParticipant(name: 'Alice');
      controller.renameParticipant('p1', '   ');
      expect(controller.participants.first.name, 'Alice');

      controller.renameParticipant('p1', 'Alice M.');
      expect(controller.participants.first.name, 'Alice M.');
    });

    test('removeParticipant rimuove anche il voto', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.castVote('p1', 0);
      expect(controller.votes['p1'], 0);

      controller.removeParticipant('p1');
      expect(controller.votes['p1'], isNull);
      expect(controller.participants, hasLength(1));
    });
  });

  group('votazione e classifica', () {
    setUp(() {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.addParticipant(name: 'Cara');
      controller.setProposalGenre('p1', 28);
      controller.setProposalGenre('p2', 18);
      controller.setProposalGenre('p3', 35);
    });

    test('castVote ignora indici fuori range', () {
      controller.castVote('p1', 99);
      expect(controller.votes, isEmpty);
      controller.castVote('p1', -1);
      expect(controller.votes, isEmpty);
    });

    test('allVoted solo quando tutti hanno votato', () {
      controller.castVote('p1', 0);
      controller.castVote('p2', 1);
      expect(controller.allVoted, false);

      controller.castVote('p3', 0);
      expect(controller.allVoted, true);
    });

    test('voteCounts conta i voti per proposta', () {
      controller.castVote('p1', 2);
      controller.castVote('p2', 2);
      controller.castVote('p3', 0);

      expect(controller.voteCounts[2], 2);
      expect(controller.voteCounts[0], 1);
      expect(controller.voteCounts[1], isNull);
    });

    test('ranking ordinato per voti decrescente', () {
      controller.castVote('p1', 0);
      controller.castVote('p2', 0);
      controller.castVote('p3', 1);

      final ranking = controller.ranking;
      expect(ranking.first['index'], 0);
      expect(ranking.first['votes'], 2);
      expect(ranking.last['votes'], 0);
    });

    test('winnerIndex = proposta con più voti', () {
      controller.castVote('p1', 0);
      controller.castVote('p2', 0);
      controller.castVote('p3', 2);

      expect(controller.winnerIndex, 0);
    });

    test('winnerIndex null in caso di parità', () {
      controller.clearVotes();
      controller.reset(); // rimuove i partecipanti di default
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.setProposalGenre('p1', 28);
      controller.setProposalGenre('p2', 18);

      controller.castVote('p1', 0);
      controller.castVote('p2', 1);

      expect(controller.allVoted, true);
      expect(controller.winnerIndex, isNull);
    });

    test('winnerIndex null senza voti', () {
      expect(controller.winnerIndex, isNull);
    });

    test('clearVotes azzera i voti', () {
      controller.castVote('p1', 0);
      controller.castVote('p2', 1);
      controller.clearVotes();

      expect(controller.votes, isEmpty);
      expect(controller.allVoted, false);
      expect(controller.winnerIndex, isNull);
    });
  });

  group('rimappatura voti e nomi generi', () {
    test('removeParticipant rimappa i voti degli altri', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.addParticipant(name: 'Cara');
      controller.castVote('p1', 0);
      controller.castVote('p2', 1);
      controller.castVote('p3', 2);

      controller.removeParticipant('p2'); // era all'indice 1

      // Gli indici proposta degli ultimi slittano di uno: il voto a Cara
      // (ex proposta 2) deve ora puntare a 1, non più a 2 (fantasma).
      expect(controller.votes['p1'], 0);
      expect(controller.votes['p3'], 1);
      expect(controller.voteCounts[2], isNull);
      expect(controller.voteCounts[1], 1);
    });

    test('setProposalGenre risolve il nome genere dai generi caricati', () {
      controller.genres = const [Genre(id: 28, name: 'Azione')];
      controller.addParticipant(name: 'Alice');
      controller.setProposalGenre('p1', 28);

      final p = controller.participants.first.proposal;
      expect(p.genreNameAtChoice, 'Azione');
      expect(p.label, 'Azione');
    });

    test('setProposalType azzera anche genreNameAtChoice', () {
      controller.genres = const [Genre(id: 28, name: 'Azione')];
      controller.addParticipant(name: 'Alice');
      controller.setProposalGenre('p1', 28);
      controller.setProposalType('p1', 'movie');

      expect(controller.participants.first.proposal.genreNameAtChoice, isNull);
    });
  });

  group('loadGenres con servizio che fallisce', () {
    test('error contiene il messaggio leggibile e i generi restano vuoti',
        () async {
      final failingApp =
          AppController(MemoryDatabase(), service: _FailingService());
      final c = FriendsController(failingApp);

      await c.loadGenres();

      expect(c.error, contains('TMDB irraggiungibile'));
      expect(c.genres, isEmpty);
    });
  });

  group('spareggio a sorteggio (P2-7)', () {
    test('resolveTiebreak estrae una delle pari in caso di parità', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.castVote('p1', 0);
      controller.castVote('p2', 1); // 1-1: parità in testa

      expect(controller.winnerIndex, isNull);
      final drawn = controller.resolveTiebreak();
      expect(drawn, anyOf(0, 1));
      expect(controller.tieBreakUsed, true);
      expect(controller.effectiveWinnerIndex, drawn);
    });

    test('resolveTiebreak senza parità restituisce null', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.addParticipant(name: 'Cara');
      controller.castVote('p1', 0);
      controller.castVote('p2', 0);
      controller.castVote('p3', 1); // 2-1-0: testa unica

      expect(controller.resolveTiebreak(), isNull);
      expect(controller.tieBreakUsed, false);
      expect(controller.effectiveWinnerIndex, 0);
    });

    test('resolveTiebreak senza voto completo non fa nulla', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.castVote('p1', 0); // Bob non ha ancora votato

      expect(controller.resolveTiebreak(), isNull);
      expect(controller.tieBreakUsed, false);
    });

    test('un voto nuovo invalida il sorteggio precedente', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.castVote('p1', 0);
      controller.castVote('p2', 1);
      expect(controller.resolveTiebreak(), isNotNull);

      controller.castVote('p2', 0); // ora la proposta 0 ha 2 voti: testa unica
      expect(controller.tieBreakUsed, false);
      expect(controller.effectiveWinnerIndex, 0);
    });

    test('clearVotes e reset azzerano anche il sorteggio', () {
      controller.addParticipant(name: 'Alice');
      controller.addParticipant(name: 'Bob');
      controller.castVote('p1', 0);
      controller.castVote('p2', 1);
      controller.resolveTiebreak();
      expect(controller.tieBreakUsed, true);

      controller.clearVotes();
      expect(controller.tieBreakUsed, false);

      controller.castVote('p1', 0);
      controller.castVote('p2', 1);
      controller.resolveTiebreak();
      controller.reset();
      expect(controller.tieBreakUsed, false);
    });
  });
}

/// Servizio che fallisce su ogni chiamata: serve a testare la gestione errori.
class _FailingService implements MovieService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw MovieServiceException('TMDB irraggiungibile');
}
