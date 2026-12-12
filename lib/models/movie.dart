/// Film/movie normalizzato.
///
/// [id] è l'id di TMDB (null o negativo per i mock).
/// [rowId] è l'id della riga nel database locale (null se non salvato).
class Movie {
  final int? id;
  final int? rowId;
  final String title;
  final int year;
  final int? durationMinutes;
  final double rating; // 0..10 (TMDB vote_average)
  final List<int> genreIds;
  final List<String> genreNames;
  final String? overview;
  final String? posterPath; // percorso relativo TMDB, null => placeholder

  /// Titolo originale TMDB e data di uscita completa (YYYY-MM-DD): servono
  /// allo snapshot `movies` (P7). Non entrano in [toMap] perché le tabelle
  /// delle liste (preferiti/da vedere/visti) non hanno quelle colonne; lo
  /// snapshot le salva a parte.
  final String? originalTitle;
  final String? releaseDate;

  const Movie({
    this.id,
    this.rowId,
    required this.title,
    required this.year,
    this.durationMinutes,
    this.rating = 0,
    this.genreIds = const [],
    this.genreNames = const [],
    this.overview,
    this.posterPath,
    this.originalTitle,
    this.releaseDate,
  });

  /// True quando il film viene dai dati demo invece che dall'API TMDB.
  bool get isMock => id == null || id! < 0;

  /// TMDB restituisce `runtime: 0` (o lo omette) quando la durata non è
  /// nota: normalizziamo a null, così il filtro sulla durata e la "durata
  /// più frequente" non trattano mai 0 come un valore valido.
  static int? normalizeRuntime(int? runtime) =>
      (runtime != null && runtime > 0) ? runtime : null;

  String get durationLabel => durationMinutes == null
      ? '—'
      : '${durationMinutes! ~/ 60}h ${durationMinutes! % 60}m';

  String get ratingLabel => rating <= 0 ? '—' : rating.toStringAsFixed(1);

  /// Copia il film sovrascrivendo solo i campi passati. Serve ad aggiornare il
  /// runtime arricchito da `/movie/{id}` senza ricreare l'oggetto da zero.
  /// Nota: passando `durationMinutes: null` NON si azzera (il `??` tiene il
  /// valore attuale); per questo si passa sempre il runtime recuperato.
  Movie copyWith({
    int? id,
    int? rowId,
    String? title,
    int? year,
    int? durationMinutes,
    double? rating,
    List<int>? genreIds,
    List<String>? genreNames,
    String? overview,
    String? posterPath,
    String? originalTitle,
    String? releaseDate,
  }) =>
      Movie(
        id: id ?? this.id,
        rowId: rowId ?? this.rowId,
        title: title ?? this.title,
        year: year ?? this.year,
        durationMinutes: durationMinutes ?? this.durationMinutes,
        rating: rating ?? this.rating,
        genreIds: genreIds ?? this.genreIds,
        genreNames: genreNames ?? this.genreNames,
        overview: overview ?? this.overview,
        posterPath: posterPath ?? this.posterPath,
        originalTitle: originalTitle ?? this.originalTitle,
        releaseDate: releaseDate ?? this.releaseDate,
      );

  Map<String, dynamic> toMap() => {
        'tmdb_id': id,
        'title': title,
        'year': year,
        'duration_minutes': durationMinutes,
        'rating': rating,
        'genre_ids': genreIds.join(','),
        'genre_names': genreNames.join('|'),
        'overview': overview,
        'poster_path': posterPath,
      };

  /// Crea un Movie dal map della riga del database locale (con id riga).
  factory Movie.fromMap(Map<String, dynamic> map) => Movie(
        id: map['tmdb_id'] as int?,
        rowId: map['id'] as int?,
        title: map['title'] as String,
        year: (map['year'] as int?) ?? 0,
        durationMinutes: normalizeRuntime(map['duration_minutes'] as int?),
        rating: (map['rating'] as num?)?.toDouble() ?? 0,
        genreIds: (map['genre_ids'] as String?)
                ?.split(',')
                .where((s) => s.isNotEmpty)
                .map(int.parse)
                .toList() ??
            const [],
        genreNames: (map['genre_names'] as String?)
                ?.split('|')
                .where((s) => s.isNotEmpty)
                .toList() ??
            const [],
        overview: map['overview'] as String?,
        posterPath: map['poster_path'] as String?,
        // Presenti solo nelle righe dello snapshot `movies`: assenti nelle
        // tabelle liste, da cui valgono null.
        originalTitle: map['original_title'] as String?,
        releaseDate: map['release_date'] as String?,
      );

  /// Crea un Movie dal JSON di TMDB (discover/search/details).
  ///
  /// [genreMap] (id -> nome) serve a riempire i nomi dei generi: discover non
  /// restituisce i nomi, quindi mappiamo lato client.
  factory Movie.fromJson(Map<String, dynamic> json,
      {Map<int, String>? genreMap}) {
    final releaseDate = json['release_date'] as String?;
    final year = releaseDate != null && releaseDate.length >= 4
        ? int.tryParse(releaseDate.substring(0, 4)) ?? 0
        : 0;
    final rawGenreIds =
        (json['genre_ids'] as List?)?.map((e) => e as int).toList() ??
            const <int>[];
    final rawGenreNames =
        (json['genre_names'] as List?)?.map((e) => e.toString()).toList() ??
            const <String>[];
    final genreNames = rawGenreNames.isNotEmpty
        ? rawGenreNames
        : rawGenreIds
            .map((id) => genreMap?[id] ?? '')
            .where((s) => s.isNotEmpty)
            .toList();

    return Movie(
      id: json['id'] as int?,
      title:
          (json['title'] ?? json['original_title'] ?? 'Senza titolo') as String,
      year: year,
      durationMinutes: normalizeRuntime(json['runtime'] as int?),
      rating: (json['vote_average'] as num?)?.toDouble() ?? 0,
      genreIds: rawGenreIds,
      genreNames: genreNames,
      overview: json['overview'] as String?,
      posterPath: json['poster_path'] as String?,
      originalTitle: json['original_title'] as String?,
      releaseDate: releaseDate,
    );
  }

  @override
  String toString() => title;
}
