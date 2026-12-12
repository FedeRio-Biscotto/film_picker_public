/// Combinazione di filtri salvata (Modalità 1 — "Film random").
///
/// Memorizza lo stato completo dei filtri, inclusa la checkbox "Includi
/// anche i film già visti". [genreIds] è una lista: l'UI corrente usa un
/// solo genere, ma il modello supporta più generi per future evoluzioni.
/// Le chiavi di [toMap]/[fromMap] corrispondono alla tabella SQLite
/// `saved_filters`.
class SavedFilter {
  final int? id;
  final String name;
  final List<int> genreIds;
  final int? runtimeMin;
  final int? runtimeMax;
  final int? yearFrom;
  final int? yearTo;
  final double minRating;
  final bool includeWatched;

  /// Checkbox "sorgente" dell'estrazione: se una è attiva, "Scegli un film"
  /// estrae a caso dai film salvati nel database (preferiti e/o "da vedere")
  /// invece di interrogare il servizio remoto. Fanno parte dei filtri
  /// salvati e vengono ripristinate all'applicazione.
  final bool pickFromFavorites;
  final bool pickFromWatchlist;

  /// "Quanti film mostrare" al momento del salvataggio (1..10, default 1):
  /// ripristinato insieme agli altri filtri.
  final int resultsCount;
  final int createdAt;

  const SavedFilter({
    this.id,
    required this.name,
    this.genreIds = const [],
    this.runtimeMin,
    this.runtimeMax,
    this.yearFrom,
    this.yearTo,
    this.minRating = 0,
    this.includeWatched = false,
    this.pickFromFavorites = false,
    this.pickFromWatchlist = false,
    this.resultsCount = 1,
    this.createdAt = 0,
  });

  /// Nome riservato del filtro automatico "Dalla mia lista": sempre in cima
  /// ai filtri salvati, non eliminabile né rinominabile.
  static const String autoFilterName = 'Dalla mia lista';

  Map<String, dynamic> toMap() => {
        'name': name,
        'genre_ids': genreIds.join(','),
        'runtime_min': runtimeMin,
        'runtime_max': runtimeMax,
        'year_from': yearFrom,
        'year_to': yearTo,
        'min_rating': minRating,
        'include_watched': includeWatched ? 1 : 0,
        'pick_from_favorites': pickFromFavorites ? 1 : 0,
        'pick_from_watchlist': pickFromWatchlist ? 1 : 0,
        'results_count': resultsCount,
        'created_at': createdAt,
      };

  factory SavedFilter.fromMap(Map<String, dynamic> map) => SavedFilter(
        id: map['id'] as int?,
        name: map['name'] as String,
        genreIds: (map['genre_ids'] as String?)
                ?.split(',')
                .where((s) => s.isNotEmpty)
                .map(int.parse)
                .toList() ??
            const [],
        runtimeMin: map['runtime_min'] as int?,
        runtimeMax: map['runtime_max'] as int?,
        yearFrom: map['year_from'] as int?,
        yearTo: map['year_to'] as int?,
        minRating: (map['min_rating'] as num?)?.toDouble() ?? 0,
        includeWatched: (map['include_watched'] as int? ?? 0) == 1,
        pickFromFavorites: (map['pick_from_favorites'] as int? ?? 0) == 1,
        pickFromWatchlist: (map['pick_from_watchlist'] as int? ?? 0) == 1,
        resultsCount: (map['results_count'] as int?) ?? 1,
        createdAt: (map['created_at'] as int?) ?? 0,
      );
}
