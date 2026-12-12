/// Una scelta registrata in cronologia (mode + film + dettaglio contestuale).
///
/// [tmdbId] è l'id TMDB del film: quando presente, [AppDatabase.addHistory]
/// fa upsert (aggiorna la data invece di duplicare la riga) e la cronologia
/// può puntare allo snapshot `movies` per mostrare i dettagli.
class HistoryEntry {
  final int? id;
  final String movieTitle;
  final String mode; // 'random' | 'couples' | 'friends'
  final String? detail;
  final int pickedAt; // epoch ms
  final int? tmdbId;

  const HistoryEntry({
    this.id,
    required this.movieTitle,
    required this.mode,
    this.detail,
    required this.pickedAt,
    this.tmdbId,
  });

  Map<String, dynamic> toMap() => {
        'movie_title': movieTitle,
        'mode': mode,
        'detail': detail,
        'picked_at': pickedAt,
        'tmdb_id': tmdbId,
      };

  factory HistoryEntry.fromMap(Map<String, dynamic> map) => HistoryEntry(
        id: map['id'] as int?,
        movieTitle: map['movie_title'] as String,
        mode: map['mode'] as String,
        detail: map['detail'] as String?,
        pickedAt: map['picked_at'] as int,
        tmdbId: map['tmdb_id'] as int?,
      );

  String get modeLabel {
    switch (mode) {
      case 'random':
        return 'Random';
      case 'couples':
        return 'Couples';
      case 'friends':
        return 'Amici';
      default:
        return mode;
    }
  }
}
