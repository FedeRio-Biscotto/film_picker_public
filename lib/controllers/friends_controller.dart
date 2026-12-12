import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/genre.dart';
import '../models/movie.dart';
import '../services/movie_service.dart';
import 'app_controller.dart';

/// Proposta di una singola persona: un genere OPPURE un film specifico.
class Proposal {
  String type; // 'genre' | 'movie'
  int? genreId;
  String? movieTitle;
  Movie? movie; // riferimento al film selezionato (se movie)

  /// Nome del genere risolto al momento della scelta: il controller lo
  /// imposta quando conosce già la lista generi. È la fonte preferita per
  /// [genreName]; la mappa statica resta solo fallback (audit I.2: stato
  /// globale condiviso, da eliminare definitivamente quando i Proposal
  /// avranno un riferimento al controller).
  String? genreNameAtChoice;

  Proposal({required this.type, this.genreId, this.movieTitle, this.movie});

  bool get isComplete => type == 'genre' ? genreId != null : movie != null;

  String? get genreName {
    if (type != 'genre' || genreId == null) return null;
    return genreNameAtChoice ?? _genreNames[genreId];
  }

  String get label {
    if (type == 'genre') return genreName ?? 'Genere';
    return movie?.title ?? movieTitle ?? 'Film';
  }

  static final Map<int, String> _genreNames = {};

  static void setGenreNames(Map<int, String> names) {
    _genreNames.clear();
    _genreNames.addAll(names);
  }
}

/// Partecipante della serata con la sua proposta e il suo voto.
class FriendParticipant {
  final String id;
  String name;
  Proposal proposal;

  FriendParticipant(
      {required this.id, required this.name, required this.proposal});
}

/// Controller della Modalità 2 — "Serata tra amici".
///
/// Flusso: fase "proposte" (ogni persona sceglie genere o film) →
/// fase "votazione" (ogni persona vota per UNA proposta) →
/// classifica (vincitore = proposta con più voti, poi le altre).
class FriendsController extends ChangeNotifier {
  final AppController app;

  FriendsController(this.app, {Random? rng}) : _rng = rng ?? Random();

  /// Generatore casuale per lo spareggio (iniettabile nei test).
  final Random _rng;

  List<FriendParticipant> participants = [];
  final Map<String, int> votes = {}; // participantId → proposalIndex
  List<Genre> genres = [];
  bool loading = false;
  String? error;
  int _nextId = 1;

  Future<void> loadGenres() async {
    try {
      genres = await app.service.genres();
      Proposal.setGenreNames({for (final g in genres) g.id: g.name});
      // Risolte le etichette delle proposte genere già fatte (prima dei
      // generi caricati avrebbero mostrato il fallback 'Genere').
      for (final p in participants) {
        final gid = p.proposal.genreId;
        if (p.proposal.type == 'genre' && gid != null) {
          final match = genres.where((g) => g.id == gid).toList();
          if (match.isNotEmpty) p.proposal.genreNameAtChoice = match.first.name;
        }
      }
      error = null;
    } catch (e) {
      error = e is MovieServiceException
          ? e.message
          : 'Errore nel caricare i generi: $e';
    }
    notifyListeners();
  }

  String get nextName => 'Persona ${participants.length + 1}';

  void addParticipant({String? name}) {
    final id = 'p${_nextId++}';
    participants.add(FriendParticipant(
      id: id,
      name: (name == null || name.trim().isEmpty) ? nextName : name.trim(),
      proposal: Proposal(type: 'genre'),
    ));
    notifyListeners();
  }

  void removeParticipant(String id) {
    final idx = participants.indexWhere((p) => p.id == id);
    if (idx < 0) return;
    participants.removeAt(idx);
    votes.remove(id);
    // BUGFIX: gli indici delle proposte slittano dopo una rimozione, quindi
    // i voti degli altri devono essere rimappati o la classifica mente.
    if (votes.isNotEmpty) {
      final remapped = <String, int>{};
      votes.forEach((pid, v) {
        remapped[pid] = v > idx ? v - 1 : v;
      });
      votes
        ..clear()
        ..addAll(remapped);
    }
    _tieBreakWinner = null; // indici slittati: sorteggio non più valido
    notifyListeners();
  }

  void renameParticipant(String id, String name) {
    final p = participants.where((p) => p.id == id).toList();
    if (p.isEmpty) return;
    if (name.trim().isEmpty) return;
    p.first.name = name.trim();
    notifyListeners();
  }

  void setProposalType(String id, String type) {
    final p = participants.where((p) => p.id == id).toList();
    if (p.isEmpty) return;
    p.first.proposal.type = type;
    p.first.proposal.genreId = null;
    p.first.proposal.genreNameAtChoice = null;
    p.first.proposal.movie = null;
    p.first.proposal.movieTitle = null;
    notifyListeners();
  }

  void setProposalGenre(String id, int genreId) {
    final p = participants.where((p) => p.id == id).toList();
    if (p.isEmpty) return;
    p.first.proposal.type = 'genre';
    p.first.proposal.genreId = genreId;
    // Risolvi subito il nome (se i generi sono già caricati): non dipende
    // più dalla mappa statica globale.
    final match = genres.where((g) => g.id == genreId).toList();
    p.first.proposal.genreNameAtChoice =
        match.isNotEmpty ? match.first.name : null;
    notifyListeners();
  }

  void setProposalMovie(String id, Movie movie) {
    final p = participants.where((p) => p.id == id).toList();
    if (p.isEmpty) return;
    p.first.proposal.type = 'movie';
    p.first.proposal.movie = movie;
    p.first.proposal.movieTitle = movie.title;
    notifyListeners();
  }

  bool get allProposalsComplete =>
      participants.isNotEmpty &&
      participants.every((p) => p.proposal.isComplete);

  bool get allVoted =>
      participants.isNotEmpty && votes.length == participants.length;

  /// Voto: participantId → indice della proposta scelta.
  void castVote(String participantId, int proposalIndex) {
    if (proposalIndex < 0 || proposalIndex >= participants.length) return;
    votes[participantId] = proposalIndex;
    _tieBreakWinner = null; // un voto nuovo invalida un eventuale sorteggio
    notifyListeners();
  }

  void clearVotes() {
    votes.clear();
    _tieBreakWinner = null;
    notifyListeners();
  }

  /// Conta i voti per ogni proposta (indice).
  Map<int, int> get voteCounts {
    final counts = <int, int>{};
    for (final idx in votes.values) {
      counts[idx] = (counts[idx] ?? 0) + 1;
    }
    return counts;
  }

  /// Classifica ordinata per numero di voti (decrescente).
  List<Map<String, dynamic>> get ranking {
    final counts = voteCounts;
    final list = <Map<String, dynamic>>[];
    for (var i = 0; i < participants.length; i++) {
      list.add({
        'index': i,
        'votes': counts[i] ?? 0,
        'proposal': participants[i].proposal,
        'name': participants[i].name,
      });
    }
    list.sort((a, b) => (b['votes'] as int).compareTo(a['votes'] as int));
    return list;
  }

  int? get winnerIndex {
    if (!allVoted) return null;
    final ranking = this.ranking;
    if (ranking.isEmpty) return null;
    final top = ranking.first;
    final ties = ranking.where((r) => r['votes'] == top['votes']).length;
    if (ties > 1) return null; // parità → nessuna vincitrice unica
    return top['index'] as int;
  }

  int? _tieBreakWinner;

  /// true se il vincitore corrente è stato estratto a sorteggio tra le pari.
  bool get tieBreakUsed => _tieBreakWinner != null;

  /// Vincitore "operativo": quello dei voti, o quello estratto a sorteggio
  /// in caso di parità (P2-7).
  int? get effectiveWinnerIndex => tieBreakUsed ? _tieBreakWinner : winnerIndex;

  /// Spareggio: con più di una proposta in testa ne estrae una a sorte e la
  /// rende vincitrice. Ritorna l'indice estratto, o null se non c'era una
  /// parità da risolvere (o il voto non è completo).
  int? resolveTiebreak() {
    if (!allVoted) return null;
    final ranking = this.ranking;
    if (ranking.isEmpty) return null;
    final topVotes = ranking.first['votes'];
    final tied = ranking.where((r) => r['votes'] == topVotes).toList();
    if (tied.length < 2) return null;
    _tieBreakWinner = tied[_rng.nextInt(tied.length)]['index'] as int;
    notifyListeners();
    return _tieBreakWinner;
  }

  void reset() {
    participants = [];
    votes.clear();
    _tieBreakWinner = null;
    _nextId = 1;
    notifyListeners();
  }
}
