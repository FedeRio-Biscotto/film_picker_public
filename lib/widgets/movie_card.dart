import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/movie.dart';

/// Card riutilizzabile per un film: titolo, anno, durata, voto, generi,
/// trama (troncata) e badge "demo" per i dati di fallback.
class MovieCard extends StatelessWidget {
  final Movie movie;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool compact;

  /// True se il film è segnato "già visto": mostra un badge dedicato.
  final bool watched;

  /// True se il film è nei preferiti / in "da vedere": mostra i badge
  /// dedicati, così si vede subito in quali liste è il film (es. risultati
  /// della ricerca TMDB). Default false = nessun badge (chiamate esistenti
  /// invariate).
  final bool favorite;
  final bool inWatchlist;

  /// Tag [Hero] per la transizione poster → dettaglio (P3-2). Null (default)
  /// = nessun Hero, comportamento invariato. Il tag DEVE essere univoco
  /// dentro ogni lista/rotta: lo stesso tag due volte fa crashare Hero.
  final String? heroTag;

  const MovieCard({
    super.key,
    required this.movie,
    this.onTap,
    this.trailing,
    this.compact = false,
    this.watched = false,
    this.favorite = false,
    this.inWatchlist = false,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = movie;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Poster: se presente (TMDB), lo mostriamo; altrimenti un
              // placeholder con l'icona del film. Con heroTag != null il
              // poster vola verso il dettaglio (Hero, P3-2).
              heroTag != null
                  ? Hero(tag: heroTag!, child: _poster(theme, m))
                  : _poster(theme, m),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (m.isMock)
                          const Padding(
                            padding: EdgeInsets.only(left: 8),
                            child: Icon(Icons.science_outlined, size: 14),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _chip(context, m.year.toString()),
                        // Durata: il chip compare solo se il runtime è noto.
                        // discover non lo include, quindi viene arricchito in
                        // background (ensureMovieSnapshot); finché non arriva
                        // non mostriamo un chip rotto "—".
                        if (m.durationMinutes != null)
                          _chip(context, m.durationLabel),
                        if (m.rating > 0) _chip(context, '★ ${m.ratingLabel}'),
                        if (watched)
                          _chip(
                            context,
                            'visto',
                            icon: Icons.check_circle_outline,
                          ),
                        if (favorite)
                          _chip(
                            context,
                            'preferiti',
                            icon: Icons.favorite,
                          ),
                        if (inWatchlist)
                          _chip(
                            context,
                            'da vedere',
                            icon: Icons.playlist_add_check,
                          ),
                      ],
                    ),
                    if (m.genreNames.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        m.genreNames.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (!compact &&
                        m.overview != null &&
                        m.overview!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        m.overview!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }

  Widget _poster(ThemeData theme, Movie m) {
    final hasPoster = m.posterPath != null && m.posterPath!.isNotEmpty;
    if (hasPoster) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        // Cache su disco (P7): il poster viene scaricato una volta sola e
        // riutilizzato anche offline; placeholder se manca o il load fallisce.
        child: CachedNetworkImage(
          imageUrl: 'https://image.tmdb.org/t/p/w154${m.posterPath}',
          width: 64,
          height: 96,
          fit: BoxFit.cover,
          placeholder: (_, __) => _placeholder(theme),
          errorWidget: (_, __, ___) => _placeholder(theme),
        ),
      );
    }
    return _placeholder(theme);
  }

  Widget _placeholder(ThemeData theme) {
    return Container(
      width: 64,
      height: 96,
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(Icons.movie_outlined,
          size: 28, color: theme.colorScheme.primary),
    );
  }

  Widget _chip(BuildContext context, String text, {IconData? icon}) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
