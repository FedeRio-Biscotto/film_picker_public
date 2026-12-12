import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/services/mock_service.dart';

void main() {
  group('MockMovieService.discover', () {
    final service = MockMovieService();

    test('senza filtri restituisce tutti i film (28)', () async {
      final results = await service.discover();
      expect(results.length, 28);
    });

    test('filtro genere: solo film con quel genere', () async {
      final results = await service.discover(genreId: 18);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.genreIds, contains(18));
      }
    });

    test('genreIds (OR): passa un qualunque genere della lista', () async {
      final results = await service.discover(genreIds: const [16, 27]);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(
          m.genreIds.any((g) => g == 16 || g == 27),
          isTrue,
        );
      }
    });

    test('filtro anno minimo', () async {
      final results = await service.discover(minYear: 2010);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.year, greaterThanOrEqualTo(2010));
      }
    });

    test('filtro anno massimo', () async {
      final results = await service.discover(maxYear: 2000);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.year, lessThanOrEqualTo(2000));
      }
    });

    test('filtro durata minima', () async {
      final results = await service.discover(minRuntime: 150);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.durationMinutes, greaterThanOrEqualTo(150));
      }
    });

    test('filtro durata massima', () async {
      final results = await service.discover(maxRuntime: 100);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.durationMinutes, lessThanOrEqualTo(100));
      }
    });

    test('filtro voto minimo', () async {
      final results = await service.discover(minRating: 8.5);
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.rating, greaterThanOrEqualTo(8.5));
      }
    });

    test('limit rispetta il massimo', () async {
      final results = await service.discover(limit: 5);
      expect(results.length, 5);
    });

    test('filtri combinati: genere + anno + limit', () async {
      final results = await service.discover(
        genreId: 18,
        minYear: 2010,
        limit: 3,
      );
      expect(results.length, lessThanOrEqualTo(3));
      expect(results, isNotEmpty);
      for (final m in results) {
        expect(m.genreIds, contains(18));
        expect(m.year, greaterThanOrEqualTo(2010));
      }
    });

    test('nessun risultato con filtro impossibile', () async {
      final results = await service.discover(minYear: 2100);
      expect(results, isEmpty);
    });
  });

  group('MockMovieService.search / genres / getDetails', () {
    final service = MockMovieService();

    test('search filtra per titolo (case-insensitive)', () async {
      final results = await service.search('pulp');
      expect(results, hasLength(1));
      expect(results.first.title, 'Pulp Fiction');
    });

    test('search vuoto → lista vuota', () async {
      expect(await service.search(''), isEmpty);
      expect(await service.search('   '), isEmpty);
    });

    test('genres restituisce 11 generi', () async {
      final genres = await service.genres();
      expect(genres.length, 11);
      expect(genres.first.id, 28); // Azione (TMDB id)
    });

    test('getDetails ritorna il film per id (senza cast/trailer nei mock)',
        () async {
      final detail = await service.getDetails(-1);
      expect(detail, isNotNull);
      expect(detail!.movie.title, 'Pulp Fiction');
      // I dati demo non hanno cast/trailer reali: la UI gestisce l'assenza.
      expect(detail.cast, isEmpty);
      expect(detail.trailerYouTubeKey, isNull);
      expect(detail.trailerUrl, isNull);
      expect(detail.websiteUrl, isNull);
    });

    test('getDetails con id inesistente → null', () async {
      expect(await service.getDetails(9999), isNull);
    });
  });
}
