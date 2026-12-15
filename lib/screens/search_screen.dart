import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../models/movie.dart';
import '../services/movie_service.dart';
import '../widgets/movie_card.dart';
import '../widgets/movie_list_actions.dart';
import '../widgets/state_views.dart';
import 'movie_detail_screen.dart';

/// Ricerca per titolo su TMDB (barra in alto, debounce 400 ms).
///
/// Regole: niente richieste per testo vuoto; i risultati di una query
/// precedente vengono ignorati (guard [ _gen ]); stati distinti per
/// caricamento, nessun risultato ed errore di rete (con riprova).
///
/// Ogni risultato mostra locandina, titolo e anno (via [MovieCard]) e si
/// apre in scheda film al tap; sotto la card le azioni sulle liste
/// ([MovieListActions]) + i badge di appartenenza (preferiti / da vedere /
/// visto), così si vede subito in quali liste è già il film.
///
/// Con chiave API assente (modalità demo) la ricerca usa i dati mock del
/// servizio: stesso flusso, stesso aspetto.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  Timer? _debounce;

  /// Guard per i risultati vecchi: ogni ricerca incrementa il contatore;
  /// una risposta arriva solo se il contatore è ancora quello della sua
  /// richiesta (es. digitando in fretta, la risposta lenta di una query
  /// precedente non sovrascrive i risultati della query più recente).
  int _gen = 0;

  bool _searching = false;

  /// True dopo la prima query completata (con risultati o errore): serve
  /// per distinguere lo stato iniziale ("digita per cercare") dal
  /// "nessun risultato".
  bool _searched = false;
  List<Movie> _results = [];
  String? _error;
  String _lastQuery = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  /// onChanged del campo: debounce 400 ms. Testo vuoto (o solo spazi):
  /// annulla il timer pendente, azzera lo stato e NON chiama il servizio.
  void _onQueryChanged(String query) {
    _debounce?.cancel();
    if (query.trim().isEmpty) {
      _gen++; // invalida eventuali richieste già in volo
      setState(() {
        _searching = false;
        _searched = false;
        _results = [];
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _search(query.trim());
    });
  }

  Future<void> _search(String query) async {
    final gen = ++_gen;
    final app = context.read<AppController>();
    setState(() {
      _searching = true;
      _error = null;
      _lastQuery = query;
    });
    try {
      final results = await app.service.search(query);
      if (!mounted || gen != _gen) return; // risposta vecchia: ignora
      setState(() {
        _results = results;
        _searching = false;
        _searched = true;
      });
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _error = e is MovieServiceException
            ? e.message
            : 'Ricerca non riuscita: controlla la connessione e riprova.';
        _searching = false;
        _searched = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Cerca un film')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                key: const Key('search-field'),
                controller: _ctrl,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Cerca un film per titolo…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _ctrl.text.isNotEmpty
                      ? IconButton(
                          key: const Key('search-cancella'),
                          tooltip: 'Svuota la ricerca',
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _ctrl.clear();
                            _onQueryChanged('');
                          },
                        )
                      : null,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: _onQueryChanged,
              ),
            ),
            Expanded(child: _corpo(app, theme)),
          ],
        ),
      ),
    );
  }

  Widget _corpo(AppController app, ThemeData theme) {
    if (_searching) {
      return const LoadingState(message: 'Cercando su TMDB…');
    }
    if (_error != null) {
      return ErrorState(
        message: _error!,
        title: 'Ricerca non riuscita',
        onRetry: () => _search(_lastQuery),
      );
    }
    if (!_searched) {
      return const EmptyState(
        icon: Icons.search,
        title: 'Trova il tuo film',
        subtitle: 'Digita un titolo: i risultati arrivano da TMDB (o dai '
            'dati demo, se la chiave API non è configurata). Tocca un film '
            'per aprire la scheda.',
      );
    }
    if (_results.isEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        title: 'Nessun risultato',
        subtitle: 'Nessun film trovato per "$_lastQuery". Controlla il '
            'titolo o prova con altre parole.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: _results.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final film = _results[i];
        final heroTag = 'search-${film.id ?? film.title}-$i';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MovieCard(
              movie: film,
              compact: true,
              favorite: app.isFavorite(film),
              inWatchlist: app.isInWatchlist(film),
              watched: app.isWatched(film),
              heroTag: heroTag,
              onTap: () => openMovieDetail(context, film, heroTag: heroTag),
            ),
            const SizedBox(height: 8),
            MovieListActions(movie: film, keySuffix: '-$i'),
          ],
        );
      },
    );
  }
}
