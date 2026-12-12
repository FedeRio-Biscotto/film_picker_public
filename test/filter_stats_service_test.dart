import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/saved_filter.dart';
import 'package:film_picker/services/filter_stats_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test del servizio puro del filtro automatico "Dalla mia lista":
/// mode di generi, fasce di durata, intervalli anni di 25 anni, parità,
/// liste vuote e ignorare i dati mancanti.

Movie film(String title,
        {int year = 2000, int? duration, List<int> genres = const []}) =>
    Movie(
      id: title.hashCode,
      title: title,
      year: year,
      durationMinutes: duration,
      genreIds: genres,
    );

void main() {
  const svc = FilterStatsService();
  const year = 2026; // anno di riferimento fisso per i test anni

  group('soglia minima', () {
    test('lista vuota → null', () {
      expect(svc.compute([], currentYear: year), isNull);
    });

    test('meno di 3 film → null', () {
      expect(
        svc.compute(
          [
            film('A', genres: [28]),
            film('B', genres: [28])
          ],
          currentYear: year,
        ),
        isNull,
      );
    });

    test('esattamente 3 film → filtro attivo con nome riservato', () {
      final f = svc.compute(
        [
          film('A', genres: [28]),
          film('B', genres: [28]),
          film('C', genres: [35]),
        ],
        currentYear: year,
      );
      expect(f, isNotNull);
      expect(f!.name, SavedFilter.autoFilterName);
    });
  });

  group('generi (mode, max 3, parità)', () {
    test('vince il genere più frequente', () {
      final f = svc.compute(
        [
          film('A', genres: [28]),
          film('B', genres: [28]),
          film('C', genres: [35]),
        ],
        currentYear: year,
      );
      expect(f!.genreIds, [28]);
    });

    test('un genere ripetuto nello stesso film conta una volta', () {
      final f = svc.compute(
        [
          film('A', genres: [28, 28, 28]),
          film('B', genres: [35]),
          film('C', genres: [35]),
        ],
        currentYear: year,
      );
      // 28 conta 1, 35 conta 2 → vince 35.
      expect(f!.genreIds, [35]);
    });

    test('pari merito: tutti inclusi, ordine per id crescente, max 3', () {
      final f = svc.compute(
        [
          film('A', genres: [878]), // Fantascienza
          film('B', genres: [18]), // Dramma
          film('C', genres: [35]), // Commedia
        ],
        currentYear: year,
      );
      expect(f!.genreIds, [18, 35, 878]); // sort per id crescente
    });

    test('pari merito oltre 3: si tagliano i primi 3 per id', () {
      final f = svc.compute(
        [
          film('A', genres: [27]), // Horror
          film('B', genres: [16]), // Animazione
          film('C', genres: [9648]), // Mistero
          film('D', genres: [10749]), // Romance
        ],
        currentYear: year,
      );
      expect(f!.genreIds, [16, 27, 9648]);
    });

    test('film senza generi → lista generi vuota, filtro pur valido', () {
      final f = svc.compute(
        [film('A'), film('B'), film('C')],
        currentYear: year,
      );
      expect(f!.genreIds, isEmpty);
    });
  });

  group('durata: mode delle fasce (non media)', () {
    test('fasce e confini: 89→<90, 90/110→90–110, 111/130→111–130, 131→>130',
        () {
      void verifica(int runtime, int? minAttesa, int? maxAttesa) {
        final f = svc.compute(
          [
            film('A', duration: runtime),
            film('B', duration: runtime),
            film('C', duration: runtime),
          ],
          currentYear: year,
        );
        expect(f!.runtimeMin, minAttesa, reason: 'runtime $runtime');
        expect(f.runtimeMax, maxAttesa, reason: 'runtime $runtime');
      }

      verifica(89, null, 89);
      verifica(90, 90, 110);
      verifica(110, 90, 110);
      verifica(111, 111, 130);
      verifica(130, 111, 130);
      verifica(131, 131, null);
    });

    test('vince la fascia più frequente, non la media', () {
      // Media delle durate ≈ 123 (fascia 111–130), ma la moda è 90–110.
      final f = svc.compute(
        [
          film('A', duration: 100),
          film('B', duration: 105),
          film('C', duration: 165),
        ],
        currentYear: year,
      );
      expect(f!.runtimeMin, 90);
      expect(f.runtimeMax, 110);
    });

    test('parità di fascia: vince la fascia più recente', () {
      // 100→90–110, 120→111–130, 200→>130: tutte a 1 → vince >130.
      final f = svc.compute(
        [
          film('A', duration: 100),
          film('B', duration: 120),
          film('C', duration: 200),
        ],
        currentYear: year,
      );
      expect(f!.runtimeMin, 131);
      expect(f.runtimeMax, isNull);
    });

    test('film senza durata ignorati nel calcolo', () {
      final f = svc.compute(
        [
          film('A'), // duration null
          film('B'), // duration null
          film('C', duration: 100),
        ],
        currentYear: year,
      );
      expect(f!.runtimeMin, 90);
      expect(f.runtimeMax, 110);
    });

    test('tutti senza durata → range durata null', () {
      final f = svc.compute(
        [film('A'), film('B'), film('C')],
        currentYear: year,
      );
      expect(f!.runtimeMin, isNull);
      expect(f.runtimeMax, isNull);
    });
  });

  group('anni: intervalli fissi di 25 ancorati all\'anno corrente', () {
    test('currentYear 2026: intervallo più recente 2002–2026', () {
      final f = svc.compute(
        [
          film('A', year: 2010), // età 16 → intervallo 0
          film('B', year: 2015),
          film('C', year: 2020),
        ],
        currentYear: year,
      );
      expect(f!.yearFrom, 2002);
      expect(f.yearTo, 2026);
    });

    test('currentYear 2026: intervallo precedente 1977–2001', () {
      final f = svc.compute(
        [
          film('A', year: 1990), // età 36 → intervallo 1
          film('B', year: 1985),
          film('C', year: 1980),
        ],
        currentYear: year,
      );
      expect(f!.yearFrom, 1977);
      expect(f.yearTo, 2001);
    });

    test('parità di intervallo: vince il più recente', () {
      // 2010→intervallo 0, 1990→1, 1965→2: tutte a 1 → vince 2002–2026.
      final f = svc.compute(
        [
          film('A', year: 2010),
          film('B', year: 1990),
          film('C', year: 1965),
        ],
        currentYear: year,
      );
      expect(f!.yearFrom, 2002);
      expect(f.yearTo, 2026);
    });

    test('boundary: 2002 dentro l\'intervallo 0, 2001 dentro l\'intervallo 1',
        () {
      final dentroZero = svc.compute(
        [
          film('A', year: 2002),
          film('B', year: 2010),
          film('C', year: 2020),
        ],
        currentYear: year,
      );
      expect(dentroZero!.yearFrom, 2002);

      final dentroUno = svc.compute(
        [
          film('A', year: 2001),
          film('B', year: 1990),
          film('C', year: 1980),
        ],
        currentYear: year,
      );
      expect(dentroUno!.yearFrom, 1977);
      expect(dentroUno.yearTo, 2001);
    });

    test('anno 0 (sconosciuto) ignorato', () {
      final f = svc.compute(
        [
          film('A', year: 0),
          film('B', year: 0),
          film('C', year: 0),
        ],
        currentYear: year,
      );
      expect(f!.yearFrom, isNull);
      expect(f.yearTo, isNull);
    });

    test('anno futuro ignorato', () {
      final f = svc.compute(
        [
          film('A', year: 2030),
          film('B', year: 2031),
          film('C', year: 2032),
        ],
        currentYear: year,
      );
      expect(f!.yearFrom, isNull);
      expect(f.yearTo, isNull);
    });

    test('anno troppo antico (intervallo prima del 1888) ignorato', () {
      final f = svc.compute(
        [
          film('A', year: 1800),
          film('B', year: 1810),
          film('C', year: 1820),
        ],
        currentYear: year,
      );
      expect(f!.yearFrom, isNull);
      expect(f.yearTo, isNull);
    });
  });

  group('valori fissi del filtro automatico', () {
    test('minRating 0 e includeWatched false sempre', () {
      final f = svc.compute(
        [
          film('A', genres: [28], duration: 120, year: 2000),
          film('B', genres: [28], duration: 120, year: 2000),
          film('C', genres: [28], duration: 120, year: 2000),
        ],
        currentYear: year,
      );
      expect(f!.minRating, 0);
      expect(f.includeWatched, isFalse);
    });
  });
}
