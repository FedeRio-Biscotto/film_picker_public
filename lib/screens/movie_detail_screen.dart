import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/app_controller.dart';
import '../models/movie.dart';
import '../models/movie_detail.dart';
import '../services/movie_service.dart';
import '../tutorial/tutorial_targets.dart';
import '../widgets/movie_list_actions.dart';
import '../widgets/state_views.dart';

/// Apre la schermata di dettaglio per [movie]. Helper condiviso dai punti
/// in cui si mostra una [MovieCard] (onTap).
///
/// [heroTag]: se non null, il poster del dettaglio vola da/verso il poster
/// della card con quel tag (transizione Hero, P3-2). Il tag deve essere
/// quello passato alla [MovieCard] di provenienza e univoco nella rotta.
void openMovieDetail(BuildContext context, Movie movie, {String? heroTag}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => MovieDetailScreen(movie: movie, heroTag: heroTag),
    ),
  );
}

/// Schermata di dettaglio film (P2-1): mostra i dati di base già disponibili
/// e, se il servizio li fornisce, arricchisce con cast, trailer e sito ufficiale.
///
/// Il film base è SEMPRE mostrabile (anche offline / con dati mock): il
/// arricchimento on-demand ha il proprio stato di caricamento/errore con
/// riprova, senza nascondere il resto.
class MovieDetailScreen extends StatefulWidget {
  final Movie movie;

  /// Tag [Hero] del poster in arrivo dalla card di elenco (P3-2). Null
  /// (default) = nessuna transizione Hero, comportamento invariato.
  final String? heroTag;

  const MovieDetailScreen({super.key, required this.movie, this.heroTag});

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  MovieDetail? _detail;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = context.read<AppController>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final id = widget.movie.id;
      final detail = id != null ? await app.service.getDetails(id) : null;
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
      // I dettagli TMDB includono il runtime (discover no): persistiamo lo
      // snapshot e allineiamo le liste in background. Best-effort: non deve
      // mai bloccare la UI.
      unawaited(app.ensureMovieSnapshot(_detail?.movie ?? widget.movie));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is MovieServiceException ? e.message : e.toString();
        _loading = false;
      });
    }
  }

  // Le azioni sulle liste (preferiti / da vedere / visto) passano ora dal
  // widget condiviso MovieListActions: stesso comportamento su tutte le
  // schermate, senza messaggi di conferma (lo stato si legge dalle icone).
  // Lo stato dei pulsanti è guidato da AppController (no stato locale stantio).

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossibile aprire il link: $url')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = widget.movie;
    final detail = _detail;
    // watch (non read): il pulsante "Già visto" deve riflettersi quando
    // AppController notifica un cambio di stato.
    final app = context.watch<AppController>();
    final isWatched = app.isWatched(m);

    return Scaffold(
      appBar: AppBar(title: Text(m.title, maxLines: 1)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            ),
          _Header(movie: m, heroTag: widget.heroTag),
          // Appartenenza alle liste, subito visibile sotto l'intestazione.
          if (app.isFavorite(m) || app.isInWatchlist(m) || isWatched) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (app.isFavorite(m)) const _InfoChip(label: 'Nei preferiti'),
                if (app.isInWatchlist(m))
                  const _InfoChip(label: 'In da vedere'),
                if (isWatched) const _InfoChip(label: 'Già visto'),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            _ErrorBanner(message: _error!, onRetry: _load),
          ],
          if (m.overview != null && m.overview!.isNotEmpty) ...[
            const SectionHeader(title: 'Trama'),
            Text(
              m.overview!,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
          ],
          if (detail != null && detail.cast.isNotEmpty) ...[
            const SectionHeader(title: 'Cast'),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: detail.cast
                  .map((name) => Chip(
                        label: Text(name),
                        visualDensity: VisualDensity.compact,
                      ))
                  .toList(),
            ),
          ],
          const SizedBox(height: 20),
          // Wrap invece di Row: con più pulsanti presenti la riga andrebbe
          // in overflow su schermi stretti.
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              if (detail?.trailerUrl != null)
                SizedBox(
                  width: 160,
                  child: FilledButton.icon(
                    onPressed: () => _openUrl(detail!.trailerUrl!),
                    icon: const Icon(Icons.play_circle_outline),
                    label: const Text('Trailer'),
                  ),
                ),
              if (detail?.websiteUrl != null)
                SizedBox(
                  width: 160,
                  child: OutlinedButton.icon(
                    onPressed: () => _openUrl(detail!.websiteUrl!),
                    icon: const Icon(Icons.public),
                    label: const Text('Sito'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // Azioni liste condivise (preferiti / da vedere / visto): lo stato
          // dei pulsanti mostra subito in quali liste è già il film. Il
          // KeyedSubtree è il bersaglio del passo 5 del tutorial.
          KeyedSubtree(
            key: tutorialMovieActionsKey,
            child: MovieListActions(movie: detail?.movie ?? m),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Intestazione: poster + dati di base (anno, durata, voto, generi).
class _Header extends StatelessWidget {
  final Movie movie;

  /// Tag Hero del poster (P3-2); null = nessuna transizione.
  final String? heroTag;

  const _Header({required this.movie, this.heroTag});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = movie;
    final hasPoster = m.posterPath != null && m.posterPath!.isNotEmpty;
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: hasPoster
          ? // Cache su disco (P7): stesso pattern della MovieCard.
          CachedNetworkImage(
              imageUrl: 'https://image.tmdb.org/t/p/w342${m.posterPath}',
              width: 120,
              height: 180,
              fit: BoxFit.cover,
              placeholder: (_, __) => _placeholder(theme),
              errorWidget: (_, __, ___) => _placeholder(theme),
            )
          : _placeholder(theme),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Hero attorno al solo poster: il tag deve combaciare con quello
        // della MovieCard di provenienza (P3-2).
        heroTag != null ? Hero(tag: heroTag!, child: poster) : poster,
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.title,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _InfoChip(label: m.year.toString()),
                  _InfoChip(label: m.durationLabel),
                  if (m.rating > 0) _InfoChip(label: '★ ${m.ratingLabel}'),
                  if (m.isMock) const _InfoChip(label: 'demo'),
                ],
              ),
              if (m.genreNames.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  m.genreNames.join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _placeholder(ThemeData theme) {
    return Container(
      width: 120,
      height: 180,
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.movie_outlined,
          size: 40, color: theme.colorScheme.primary),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final String label;

  const _InfoChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Banner errore non bloccante: i dati base restano visibili, l'arricchimento
/// è riprovabile.
class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined,
              color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Dettagli non disponibili: $message',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onErrorContainer),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: const Text('Riprova'),
          ),
        ],
      ),
    );
  }
}
