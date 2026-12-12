/// Un film segnato come "già visto" dall'utente.
///
/// Serve per escludere automaticamente i film visti dai suggerimenti della
/// Modalità 1 e per mostrare il badge "visto" nelle liste. [tmdbId] è null
/// per i film mock o senza id TMDB: in quel caso l'identità è il titolo.
class WatchedItem {
  /// Id della riga nel database locale (null se non salvato).
  final int? id;

  /// Id TMDB del film (null per mock/film senza id).
  final int? tmdbId;
  final String title;

  /// Timestamp (millisecondi epoch) in cui è stato segnato come visto.
  final int watchedAt;

  const WatchedItem({
    this.id,
    this.tmdbId,
    required this.title,
    required this.watchedAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'tmdb_id': tmdbId,
        'title': title,
        'watched_at': watchedAt,
      };

  factory WatchedItem.fromMap(Map<String, dynamic> map) => WatchedItem(
        id: map['id'] as int?,
        tmdbId: map['tmdb_id'] as int?,
        title: map['title'] as String,
        watchedAt: (map['watched_at'] as int?) ?? 0,
      );
}
