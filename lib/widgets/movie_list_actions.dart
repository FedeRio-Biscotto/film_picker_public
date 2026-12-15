import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../models/movie.dart';
import 'movie_actions.dart';
import 'watched_toggle.dart';

/// Azioni sulle liste dei film (preferiti / "da vedere" / "già visto"),
/// riusate nella schermata di ricerca TMDB: gli stessi pulsanti presentazionali
/// del resto dell'app ([FavoriteActionButton], [WatchlistActionButton],
/// [WatchedActionButton]), con lo stato letto da [AppController] e le callback
/// di toggle del controller (fonte unica: nessun duplicato in database).
///
/// Feedback: lo stato delle icone è il feedback per tutte e tre le liste
/// (nessuno SnackBar sulle azioni, scelta P3); la segnatura "visto" rimuove
/// anche il film da "Da vedere" (vedi [toggleWatched]).
class MovieListActions extends StatelessWidget {
  final Movie movie;

  /// Suffisso per rendere univoca la key delle action quando più film sono
  /// a schermo (es. indice nella lista risultati).
  final String keySuffix;

  const MovieListActions({
    super.key,
    required this.movie,
    this.keySuffix = '',
  });

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FavoriteActionButton(
          key: Key('actions-preferiti$keySuffix'),
          isFav: app.isFavorite(movie),
          onToggle: () => app.toggleFavorite(movie),
        ),
        WatchlistActionButton(
          key: Key('actions-da-vedere$keySuffix'),
          inList: app.isInWatchlist(movie),
          onToggle: () => app.toggleWatchlist(movie),
        ),
        WatchedActionButton(
          key: Key('actions-visto$keySuffix'),
          isWatched: app.isWatched(movie),
          onToggle: () => toggleWatched(app, movie),
        ),
      ],
    );
  }
}
