import 'movie.dart';

/// Dettaglio arricchito di un film: il [Movie] di base più il cast
/// principale e il trailer YouTube (se disponibile). Non viene persistito:
/// è dato "usa e getta" recuperato on-demand dal servizio.
class MovieDetail {
  final Movie movie;

  /// Nomi del cast principale (max ~10, ordine TMDB).
  final List<String> cast;

  /// Key del trailer YouTube (preferenza: Trailer in italiano, poi inglese,
  /// poi qualsiasi video YouTube). Null se non disponibile.
  final String? trailerYouTubeKey;

  /// Sito ufficiale del film (TMDB `homepage`), se presente.
  final String? websiteUrl;

  const MovieDetail({
    required this.movie,
    this.cast = const [],
    this.trailerYouTubeKey,
    this.websiteUrl,
  });

  /// URL completo del trailer su YouTube, o null se non disponibile.
  String? get trailerUrl => trailerYouTubeKey == null
      ? null
      : 'https://www.youtube.com/watch?v=$trailerYouTubeKey';
}
