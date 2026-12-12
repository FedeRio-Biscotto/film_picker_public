import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/models/movie.dart';

void main() {
  group('Movie.fromJson', () {
    test('mappa genre_ids → genreNames via genreMap', () {
      final movie = Movie.fromJson(
        {
          'id': 550,
          'title': 'Fight Club',
          'release_date': '1999-10-15',
          'runtime': 139,
          'vote_average': 8.4,
          'genre_ids': [18, 53],
          'overview': 'Un uomo si sveglia…',
          'poster_path': '/poster.jpg',
        },
        genreMap: {18: 'Dramma', 53: 'Thriller'},
      );

      expect(movie.id, 550);
      expect(movie.title, 'Fight Club');
      expect(movie.year, 1999);
      expect(movie.durationMinutes, 139);
      expect(movie.rating, 8.4);
      expect(movie.genreIds, [18, 53]);
      expect(movie.genreNames, ['Dramma', 'Thriller']);
      expect(movie.overview, 'Un uomo si sveglia…');
      expect(movie.posterPath, '/poster.jpg');
      expect(movie.isMock, false);
    });

    test('usa genre_names espliciti quando presenti (non li mappa)', () {
      final movie = Movie.fromJson({
        'id': 1,
        'title': 'X',
        'release_date': '2020-01-01',
        'genre_ids': [18],
        'genre_names': ['Drama'],
      });

      expect(movie.genreNames, ['Drama']);
    });

    test('anno 0 se release_date mancante o non valido', () {
      expect(Movie.fromJson({'title': 'A'}).year, 0);
      expect(Movie.fromJson({'title': 'A', 'release_date': 'abc'}).year, 0);
    });

    test('fallback su original_title e titolo di default', () {
      expect(Movie.fromJson({'original_title': 'Orig'}).title, 'Orig');
      expect(Movie.fromJson({}).title, 'Senza titolo');
    });

    test('id negativo/nullo → isMock', () {
      expect(Movie.fromJson({'id': -1, 'title': 'Demo'}).isMock, true);
      expect(Movie.fromJson({'title': 'Demo'}).isMock, true);
    });

    test('durationLabel e ratingLabel', () {
      final m = Movie.fromJson({
        'id': 1,
        'title': 'A',
        'runtime': 95,
        'vote_average': 7.26,
      });
      expect(m.durationLabel, '1h 35m');
      expect(m.ratingLabel, '7.3');
      expect(Movie(title: 'X', year: 2020).durationLabel, '—');
      expect(Movie(title: 'X', year: 2020, rating: 0).ratingLabel, '—');
    });

    test('runtime 0 o mancante o negativo → durationMinutes null', () {
      expect(
          Movie.fromJson({'id': 1, 'title': 'A', 'runtime': 0}).durationMinutes,
          isNull);
      expect(Movie.fromJson({'id': 1, 'title': 'A'}).durationMinutes, isNull);
      expect(
          Movie.fromJson({'id': 1, 'title': 'A', 'runtime': -5})
              .durationMinutes,
          isNull);
    });
  });

  group('Movie.fromMap', () {
    test('ricostruisce tutti i campi dalla riga del database', () {
      final movie = Movie.fromMap({
        'id': 42,
        'tmdb_id': 550,
        'title': 'Fight Club',
        'year': 1999,
        'duration_minutes': 139,
        'rating': 8.4,
        'genre_ids': '18,53',
        'genre_names': 'Dramma|Thriller',
        'overview': 'Overview',
        'poster_path': '/p.jpg',
      });

      expect(movie.rowId, 42);
      expect(movie.id, 550);
      expect(movie.title, 'Fight Club');
      expect(movie.year, 1999);
      expect(movie.durationMinutes, 139);
      expect(movie.rating, 8.4);
      expect(movie.genreIds, [18, 53]);
      expect(movie.genreNames, ['Dramma', 'Thriller']);
      expect(movie.overview, 'Overview');
      expect(movie.posterPath, '/p.jpg');
    });

    test('campi opzionali mancanti → default', () {
      final movie = Movie.fromMap({'title': 'A'});

      expect(movie.id, isNull);
      expect(movie.rowId, isNull);
      expect(movie.year, 0);
      expect(movie.durationMinutes, isNull);
      expect(movie.rating, 0);
      expect(movie.genreIds, isEmpty);
      expect(movie.genreNames, isEmpty);
      expect(movie.overview, isNull);
      expect(movie.posterPath, isNull);
    });

    test('duration_minutes 0 o negativo → null', () {
      expect(
          Movie.fromMap({'title': 'A', 'duration_minutes': 0}).durationMinutes,
          isNull);
      expect(
          Movie.fromMap({'title': 'A', 'duration_minutes': -5}).durationMinutes,
          isNull);
    });

    test('genre_ids vuoti/spazi → lista vuota', () {
      final movie = Movie.fromMap({
        'title': 'A',
        'genre_ids': '28,,18,',
        'genre_names': '',
      });
      expect(movie.genreIds, [28, 18]);
      expect(movie.genreNames, isEmpty);
    });

    test('round-trip toMap/fromMap', () {
      final original = Movie(
        id: 550,
        rowId: 7,
        title: 'Fight Club',
        year: 1999,
        durationMinutes: 139,
        rating: 8.4,
        genreIds: [18, 53],
        genreNames: ['Dramma', 'Thriller'],
        overview: 'O',
        posterPath: '/p.jpg',
      );

      final restored = Movie.fromMap({...original.toMap(), 'id': 7});
      expect(restored.id, 550);
      expect(restored.rowId, 7);
      expect(restored.title, 'Fight Club');
      expect(restored.year, 1999);
      expect(restored.durationMinutes, 139);
      expect(restored.rating, 8.4);
      expect(restored.genreIds, [18, 53]);
      expect(restored.genreNames, ['Dramma', 'Thriller']);
      expect(restored.overview, 'O');
      expect(restored.posterPath, '/p.jpg');
    });
  });
}
