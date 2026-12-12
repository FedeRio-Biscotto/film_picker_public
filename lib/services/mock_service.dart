import '../models/genre.dart';
import '../models/movie.dart';
import '../models/movie_detail.dart';
import 'movie_service.dart';

/// Dati demo di fallback (usati quando la chiave API TMDB non è inserita).
///
/// I film sono celebri e ben noti; anno, durata e voto sono APPROSSIMATIVI
/// e servono solo per testare l'UI in locale. Gli id sono negativi per
/// distinguerli dai film reali. I generi usano gli stessi id di TMDB.
class MockMovieService implements MovieService {
  static const List<Genre> _genres = [
    Genre(id: 28, name: 'Azione'),
    Genre(id: 16, name: 'Animazione'),
    Genre(id: 35, name: 'Commedia'),
    Genre(id: 80, name: 'Crimine'),
    Genre(id: 18, name: 'Dramma'),
    Genre(id: 14, name: 'Fantasy'),
    Genre(id: 27, name: 'Horror'),
    Genre(id: 9648, name: 'Mistero'),
    Genre(id: 10749, name: 'Romance'),
    Genre(id: 878, name: 'Fantascienza'),
    Genre(id: 53, name: 'Thriller'),
  ];

  static const List<Movie> _films = [
    Movie(
      id: -1,
      title: 'Pulp Fiction',
      year: 1994,
      durationMinutes: 154,
      rating: 8.5,
      genreIds: [80, 18, 53],
      genreNames: ['Crimine', 'Dramma', 'Thriller'],
      overview:
          'Due omicidi, un furto, una ragazza in fuga: una cronaca senza pietà della vita criminale di Los Angeles.',
    ),
    Movie(
      id: -2,
      title: 'The Dark Knight',
      year: 2008,
      durationMinutes: 152,
      rating: 9.0,
      genreIds: [28, 80, 18],
      genreNames: ['Azione', 'Crimine', 'Dramma'],
      overview:
          'Batman si confronta con il Joker, il villain che sfida l\'ordine di Gotham.',
    ),
    Movie(
      id: -3,
      title: 'Inception',
      year: 2010,
      durationMinutes: 148,
      rating: 8.8,
      genreIds: [28, 878],
      genreNames: ['Azione', 'Fantascienza'],
      overview:
          'Un ladro di sogni deve estrarre un segreto dai sogni di una vittima, infiltrandosi nel suo subconscio.',
    ),
    Movie(
      id: -4,
      title: 'Interstellar',
      year: 2014,
      durationMinutes: 169,
      rating: 8.6,
      genreIds: [878, 18],
      genreNames: ['Fantascienza', 'Dramma'],
      overview:
          'Un team di astronauti attraversa un buco di guscio per cercare un nuovo pianeta vivibile.',
    ),
    Movie(
      id: -5,
      title: 'The Matrix',
      year: 1999,
      durationMinutes: 136,
      rating: 8.7,
      genreIds: [28, 878],
      genreNames: ['Azione', 'Fantascienza'],
      overview:
          'Un informatico scopre che il mondo in cui vive è una simulazione e si unisce a una ribellione.',
    ),
    Movie(
      id: -6,
      title: 'Shawshank Redemption',
      year: 1994,
      durationMinutes: 142,
      rating: 9.3,
      genreIds: [18],
      genreNames: ['Dramma'],
      overview:
          'Un uomo in prigione trova la forza per sfidare la disperazione. Uno dei classici più amati.',
    ),
    Movie(
      id: -7,
      title: 'Forrest Gump',
      year: 1994,
      durationMinutes: 142,
      rating: 8.8,
      genreIds: [10749, 18, 35],
      genreNames: ['Romance', 'Dramma', 'Commedia'],
      overview:
          'Una vita semplice che attraversa decenni di storia americana. Dolce, ironico e profondamente umano.',
    ),
    Movie(
      id: -8,
      title: 'Cinema Paradiso',
      year: 1988,
      durationMinutes: 122,
      rating: 8.5,
      genreIds: [18],
      genreNames: ['Dramma'],
      overview:
          'Due uomini legati dal cinema e dal tempo: un racconto d\'amore e di memoria.',
    ),
    Movie(
      id: -9,
      title: 'La vita è bella',
      year: 1997,
      durationMinutes: 120,
      rating: 8.4,
      genreIds: [18, 35],
      genreNames: ['Dramma', 'Commedia'],
      overview:
          'Un padre invita il figlio a credere che i campi di concentramento siano un gioco. Un capolavoro di coraggio.',
    ),
    Movie(
      id: -10,
      title: 'Amélie',
      year: 2001,
      durationMinutes: 122,
      rating: 8.3,
      genreIds: [35, 10749],
      genreNames: ['Commedia', 'Romance'],
      overview:
          'Una giovane donna di Parigi tenta di migliorare la vita degli altri, anche a costo della propria.',
    ),
    Movie(
      id: -11,
      title: 'Parasite',
      year: 2019,
      durationMinutes: 132,
      rating: 8.6,
      genreIds: [53, 18],
      genreNames: ['Thriller', 'Dramma'],
      overview:
          'Due famiglie legate da un piano intricato: un thriller sociale che mette in discussione l\'uguaglianza.',
    ),
    Movie(
      id: -12,
      title: 'Spirited Away',
      year: 2001,
      durationMinutes: 125,
      rating: 8.6,
      genreIds: [16, 14],
      genreNames: ['Animazione', 'Fantasy'],
      overview:
          'Una giovane ragazza finisce in un mondo magico dei bagni dove deve salvare chi ama.',
    ),
    Movie(
      id: -13,
      title: 'Toy Story',
      year: 1995,
      durationMinutes: 81,
      rating: 8.3,
      genreIds: [16, 35],
      genreNames: ['Animazione', 'Commedia'],
      overview:
          'I giocattoli di un bambino scoprono di esistere al di fuori delle loro case. Commedia affettuosa.',
    ),
    Movie(
      id: -14,
      title: 'Blade Runner',
      year: 1982,
      durationMinutes: 117,
      rating: 8.1,
      genreIds: [878, 53],
      genreNames: ['Fantascienza', 'Thriller'],
      overview:
          'Un cacciatore di replicanti indaga su una fuga in una Los Angeles distopica.',
    ),
    Movie(
      id: -15,
      title: 'Alien',
      year: 1979,
      durationMinutes: 117,
      rating: 8.5,
      genreIds: [878, 27],
      genreNames: ['Fantascienza', 'Horror'],
      overview:
          'Un’equipaggio scopre un’entità aliena pericolosissima a bordo della nave. Horror classico.',
    ),
    Movie(
      id: -16,
      title: 'The Sixth Sense',
      year: 1999,
      durationMinutes: 99,
      rating: 8.5,
      genreIds: [27, 53],
      genreNames: ['Horror', 'Thriller'],
      overview:
          'Un psichiatra scopre un talento unico per i vivi e i morti. Un inquietante mistero psicologico.',
    ),
    Movie(
      id: -17,
      title: 'The Prestige',
      year: 2006,
      durationMinutes: 130,
      rating: 8.5,
      genreIds: [53, 9648],
      genreNames: ['Thriller', 'Mistero'],
      overview:
          'Due prestigiatori rivali si sfidano con trucchi e inganni in una guerra senza quartiere.',
    ),
    Movie(
      id: -18,
      title: 'City of God',
      year: 2002,
      durationMinutes: 120,
      rating: 8.6,
      genreIds: [80, 18],
      genreNames: ['Crimine', 'Dramma'],
      overview:
          'Storia di sopravvivenza e amore nella favela di Rio, tra gang, fede e sogno.',
    ),
    Movie(
      id: -19,
      title: 'Gladiator',
      year: 2000,
      durationMinutes: 155,
      rating: 8.5,
      genreIds: [28, 18],
      genreNames: ['Azione', 'Dramma'],
      overview:
          'Un guerriero prigioniero torna alla Roma imperiale per vendicare la propria famiglia.',
    ),
    Movie(
      id: -20,
      title: 'Fight Club',
      year: 1999,
      durationMinutes: 139,
      rating: 8.8,
      genreIds: [18, 53],
      genreNames: ['Dramma', 'Thriller'],
      overview:
          'Un uomo annoiato scopre un club dove la violenza libera. Un’indagine sul caos dell’identità.',
    ),
    Movie(
      id: -21,
      title: 'Eternal Sunshine of the Spotless Mind',
      year: 2004,
      durationMinutes: 108,
      rating: 8.3,
      genreIds: [10749, 18],
      genreNames: ['Romance', 'Dramma'],
      overview:
          'Una donna cerca di cancellare ricordi dolorosi di una relazione. Toccante e ambigua.',
    ),
    Movie(
      id: -22,
      title: 'The Grand Budapest Hotel',
      year: 2014,
      durationMinutes: 99,
      rating: 8.1,
      genreIds: [35, 18, 9648],
      genreNames: ['Commedia', 'Dramma', 'Mistero'],
      overview:
          'Un concierge in un hotel elegante indaga su un omicidio con umorismo e grazia.',
    ),
    Movie(
      id: -23,
      title: 'Spider-Man: Into the Spider-Verse',
      year: 2018,
      durationMinutes: 117,
      rating: 8.4,
      genreIds: [16, 28],
      genreNames: ['Animazione', 'Azione'],
      overview:
          'Un giovane Spider-Man attraversa dimensioni parallele in un’avventura vibrante.',
    ),
    Movie(
      id: -24,
      title: 'Coco',
      year: 2017,
      durationMinutes: 105,
      rating: 8.4,
      genreIds: [16],
      genreNames: ['Animazione'],
      overview:
          'Un giovane musicista attraversa il mondo dei morti alla ricerca dei propri ricordi familiari.',
    ),
    Movie(
      id: -25,
      title: 'The Artist',
      year: 2011,
      durationMinutes: 100,
      rating: 8.3,
      genreIds: [18],
      genreNames: ['Dramma'],
      overview:
          'Un regista muto perde il successo con l\'avvento del sonoro. Un commovente omaggio al cinema.',
    ),
    Movie(
      id: -26,
      title: 'Whiplash',
      year: 2014,
      durationMinutes: 106,
      rating: 8.5,
      genreIds: [18],
      genreNames: ['Dramma'],
      overview:
          'Un giovane batterista sfida un maestro implacabile. Intense tensioni e ambizione.',
    ),
    Movie(
      id: -27,
      title: 'Il Postino',
      year: 1994,
      durationMinutes: 115,
      rating: 8.4,
      genreIds: [18, 10749],
      genreNames: ['Dramma', 'Romance'],
      overview:
          'Un postino diventa il messaggero di una corrispondenza d\'amore. Il sogno in un piccolo paese.',
    ),
    Movie(
      id: -28,
      title: 'La vita in tempo di guerra',
      year: 2014,
      durationMinutes: 90,
      rating: 8.0,
      genreIds: [18, 35],
      genreNames: ['Dramma', 'Commedia'],
      overview:
          'Una famiglia italiana in un periodo difficile. Commedia malinconica e profondamente umana.',
    ),
  ];

  @override
  String get name => 'Dati demo';

  @override
  Future<List<Genre>> genres() async => _genres;

  @override
  Future<List<Movie>> search(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _films.where((m) => m.title.toLowerCase().contains(q)).toList();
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
    // startPage ignorato: i dati demo sono un unico pool senza paginazione,
    // ogni chiamata filtra l'intero elenco.
    // Generi: [genreIds] (OR) ha priorità su [genreId], come nel contratto.
    final generi = (genreIds != null && genreIds.isNotEmpty)
        ? genreIds
        : (genreId != null ? [genreId] : null);
    final filtered = _films.where((m) {
      if (generi != null && !generi.any(m.genreIds.contains)) return false;
      if (minYear != null && m.year < minYear) return false;
      if (maxYear != null && m.year > maxYear) return false;
      if (minRuntime != null &&
          (m.durationMinutes == null || m.durationMinutes! < minRuntime)) {
        return false;
      }
      if (maxRuntime != null &&
          (m.durationMinutes == null || m.durationMinutes! > maxRuntime)) {
        return false;
      }
      if (minRating != null && minRating > 0 && m.rating < minRating) {
        return false;
      }
      return true;
    }).toList();
    return filtered.take(limit).toList();
  }

  @override
  Future<MovieDetail?> getDetails(int? id) async {
    final match = _films.where((m) => m.id == id).toList();
    if (match.isEmpty) return null;
    // I dati demo non hanno cast/trailer reali: la schermata dettaglio
    // gestisce l'assenza gracefully (nessun pulsante, nessuna sezione).
    return MovieDetail(movie: match.first);
  }

  @override
  void clearCache() {
    // I dati demo non hanno cache: no-op per rispettare l'interfaccia.
  }
}
