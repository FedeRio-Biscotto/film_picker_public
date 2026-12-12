import '../models/movie.dart';
import '../models/saved_filter.dart';

/// Servizio puro per il filtro automatico "Dalla mia lista".
///
/// Dato l'elenco della lista "da vedere", calcola il filtro che meglio la
/// rappresenta: generi più frequenti (max [maxGenres], pari merito inclusi),
/// durata come MODA delle fasce (non media) e anno come intervallo di
/// [yearIntervalWidth] anni più frequente (non media), ancorato all'anno
/// corrente. Nessuna dipendenza da Flutter o database: testabile in isolamento.
class FilterStatsService {
  /// Numero minimo di film per attivare il filtro automatico.
  static const int minMovies = 3;

  /// Numero massimo di generi nel filtro automatico.
  static const int maxGenres = 3;

  /// Amplitude (in anni) degli intervalli fissi usati per il calcolo anni.
  static const int yearIntervalWidth = 25;

  /// Anno minimo storico dell'app: gli intervalli più vecchi non vengono
  /// generati e i film più antichi sono ignorati nel calcolo anni.
  static const int _minYear = 1888;

  /// Fasce di durata, in minuti: <90, 90–110, 111–130, >130.
  /// Confini dichiarati: la seconda fascia chiude a 110 incluso, la terza
  /// parte da 111 (nessuna sovrapposizione ambigua).
  static const List<({int? min, int? max})> _runtimeBands = [
    (min: null, max: 89),
    (min: 90, max: 110),
    (min: 111, max: 130),
    (min: 131, max: null),
  ];

  const FilterStatsService();

  /// Calcola il filtro automatico dall'elenco [movies] (lista "da vedere").
  ///
  /// Restituisce null se ci sono meno di [minMovies] film: la UI mostra
  /// "Aggiungi almeno 3 film per attivare il filtro automatico".
  /// [currentYear] ancorà gli intervalli anni (default: anno corrente;
  /// es. 2026 → intervallo più recente 2002–2026, precedente 1977–2001).
  SavedFilter? compute(List<Movie> movies, {int? currentYear}) {
    if (movies.length < minMovies) return null;
    final year = currentYear ?? DateTime.now().year;

    final runtime = _modeRuntimeBand(movies);
    final interval = _modeYearInterval(movies, year);

    return SavedFilter(
      name: SavedFilter.autoFilterName,
      genreIds: _modeGenres(movies),
      runtimeMin: runtime?.min,
      runtimeMax: runtime?.max,
      yearFrom: interval?.from,
      yearTo: interval?.to,
      // Il filtro automatico non tocca il voto e nasce con "includi visti" OFF.
      minRating: 0,
      includeWatched: false,
    );
  }

  /// Generi più frequenti: conta ogni genere una volta per film, prende i
  /// più comuni (pari merito inclusi), max [maxGenres]. A parità di frequenza
  /// l'ordine è per id crescente (deterministico).
  List<int> _modeGenres(List<Movie> movies) {
    final counts = <int, int>{};
    for (final m in movies) {
      for (final g in m.genreIds.toSet()) {
        counts[g] = (counts[g] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return const [];
    final maxCount = counts.values.reduce((a, b) => a > b ? a : b);
    final tied = counts.entries
        .where((e) => e.value == maxCount)
        .map((e) => e.key)
        .toList()
      ..sort();
    return tied.take(maxGenres).toList();
  }

  /// Moda delle fasce di durata. I film senza durata sono ignorati nel
  /// calcolo. In caso di parità vince la fascia più recente (limite inferiore
  /// più alto): scelta dichiarata, la spec non la definisce.
  ({int? min, int? max})? _modeRuntimeBand(List<Movie> movies) {
    final counts = List<int>.filled(_runtimeBands.length, 0);
    var counted = false;
    for (final m in movies) {
      final r = m.durationMinutes;
      if (r == null) continue;
      counts[_bandIndex(r)]++;
      counted = true;
    }
    if (!counted) return null;
    var best = 0;
    for (var i = 1; i < counts.length; i++) {
      if (counts[i] >= counts[best]) best = i;
    }
    return _runtimeBands[best];
  }

  /// Indice della fascia di durata [runtime] (vedi [_runtimeBands]).
  int _bandIndex(int runtime) {
    if (runtime < 90) return 0;
    if (runtime <= 110) return 1;
    if (runtime <= 130) return 2;
    return 3;
  }

  /// Intervallo di [yearIntervalWidth] anni più frequente, ancorato a
  /// [currentYear]: k=0 → [currentYear-24, currentYear], k=1 →
  /// [currentYear-49, currentYear-25], e così via. In caso di parità vince
  /// l'intervallo più recente. I film senza anno (0), con anno futuro o più
  /// antichi del più vecchio intervallo generabile sono ignorati.
  ({int from, int to})? _modeYearInterval(List<Movie> movies, int currentYear) {
    final counts = <int, int>{};
    for (final m in movies) {
      if (m.year <= 0) continue;
      final age = currentYear - m.year;
      if (age < 0) continue;
      final interval = age ~/ yearIntervalWidth;
      final to = currentYear - interval * yearIntervalWidth;
      final from = to - yearIntervalWidth + 1;
      if (from < _minYear) continue;
      counts[interval] = (counts[interval] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final maxCount = counts.values.reduce((a, b) => a > b ? a : b);
    final intervals = counts.keys.toList()..sort();
    // Iterando in ordine crescente, il primo con conteggio massimo è
    // l'intervallo più recente tra i pari merito.
    final best = intervals.firstWhere((i) => counts[i] == maxCount);
    final to = currentYear - best * yearIntervalWidth;
    return (from: to - yearIntervalWidth + 1, to: to);
  }
}
