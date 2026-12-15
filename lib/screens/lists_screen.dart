import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../models/history_entry.dart';
import '../models/movie.dart';
import '../models/watched_item.dart';
import '../tutorial/tutorial_targets.dart';
import '../widgets/movie_card.dart';
import '../widgets/state_views.dart';
import '../widgets/watched_toggle.dart';
import 'movie_detail_screen.dart';
import 'search_screen.dart';

/// Sezione "Liste salvate": film preferiti (Modalità 1), lista "da vedere"
/// (sorgente del filtro automatico "Dalla mia lista"), film visti e
/// cronologia delle scelte.
///
/// P6: bottoni fissi in alto (Preferiti / Da vedere / Visti / Cronologia,
/// con conteggio), una lista alla volta: l'unica zona scrollabile è la
/// lista attiva. Default "Preferiti"; l'ultima scheda scelta resta in
/// memoria finché l'app è aperta.
///
/// P1/P2 (novembre 2026): barra di ricerca per titolo (case-insensitive,
/// parziali, solo dati locali) con pulsante "x" per svuotarla, e pulsante
/// filtri/ordinamento che apre un bottom sheet: ordinamento (una scelta:
/// A-Z / Z-A / voto alto-basso / voto basso-alto / predefinito), genere
/// (scelta multipla dai generi presenti nella lista) e visti/non visti.
/// Ricerca, filtri e ordinamento lavorano insieme sulla stessa lista;
/// "Reimposta" azzera filtri e ordinamento.
class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key});

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

/// Ordinamento della lista attiva (scelta unica). [none] = ordine naturale
/// del database (i più recenti prima).
enum _SortMode { none, az, za, voteDesc, voteAsc }

/// Filtro "visti / non visti / tutti" (usa lo stato "già visto" dei film).
enum _WatchFilter { all, watched, unwatched }

class _ListsScreenState extends State<ListsScreen> {
  /// Scheda attiva (0 = Preferiti, 1 = Da vedere, 2 = Visti, 3 = Cronologia).
  /// STATIC per ricordare l'ultima scheda anche quando la schermata viene
  /// richiusa e riaperta durante la stessa sessione dell'app (P6).
  static int _scheda = 0;

  /// Quanti film di cronologia mostrare (gli ultimi estratti, dal più
  /// recente). La tabella è comunque tagliata a 5 a ogni estrazione random.
  static const int _historyLimit = 5;

  List<Movie> _favorites = [];
  List<Movie> _watchlist = [];
  List<HistoryEntry> _history = [];
  List<WatchedItem> _watched = [];

  /// Snapshot dei film visti (tmdb_id → Movie) per mostrare la card completa
  /// nella scheda "Visti". I dati arrivano dalla cache locale del servizio
  /// (tabella movies): nessuna chiamata di rete. I tmdb_id già tentati senza
  /// snapshot restano in mappa con un Movie minimale, per non ritentare.
  final Map<int, Movie> _snapPerId = {};
  final Set<int> _snapInFlight = {};
  bool _loading = true;
  String? _error;

  /// Ricerca per titolo (tempo reale, case-insensitive, parziali). Solo
  /// dati locali: nessuna chiamata TMDB.
  String _query = '';
  _SortMode _sort = _SortMode.none;
  Set<int> _genreFilter = {};
  _WatchFilter _watch = _WatchFilter.all;

  /// Riferimento ad AppController per il listener dei cambi lista (initState).
  late final AppController _app;

  @override
  void initState() {
    super.initState();
    _app = context.read<AppController>();
    _load();
    // Ogni cambio di preferiti / da vedere / visti — anche fatto da altre
    // schermate (ricerca, scheda film) — ricarica i dati: tutte le schede
    // restano allineate senza dover rientrare nella schermata.
    _app.addListener(_onListeChanged);
  }

  @override
  void dispose() {
    _app.removeListener(_onListeChanged);
    super.dispose();
  }

  /// Refresh senza flash di caricamento: la lista resta visibile mentre si
  /// aggiornano i dati (usato dal listener dei cambi di AppController).
  void _onListeChanged() => _load(silenzioso: true);

  Future<void> _load({bool silenzioso = false}) async {
    if (!silenzioso) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final app = context.read<AppController>();
      final favs = await app.db.getFavorites();
      final watch = await app.db.getWatchlist();
      final hist = await app.db.getHistory(limit: _historyLimit);
      final watched = await app.db.getWatched();
      if (!mounted) return;
      setState(() {
        _favorites = favs;
        _watchlist = watch;
        _history = hist;
        _watched = watched;
        _loading = false;
      });
      // Snapshot per la scheda "Visti": solo lettura della cache locale,
      // best effort (al massimo si mostra la card minimale col titolo).
      unawaited(_ensureSnapshots());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _removeFavorite(int rowId) async {
    final app = context.read<AppController>();
    await app.db.removeFavorite(rowId);
    await _load();
  }

  Future<void> _removeWatchlist(int rowId) async {
    final app = context.read<AppController>();
    await app.db.removeWatchlistMovie(rowId);
    await _load();
  }

  /// Toggle "già visto" condiviso: segnare come visto rimuove automaticamente
  /// il film da "Da vedere" (vedi [AppController.markWatched]); dalla scheda
  /// "Visti" lo rimuove dai visti. Nessun messaggio di conferma: lo stato
  /// delle icone è il feedback.
  Future<void> _toggleWatched(Movie film) async {
    final app = context.read<AppController>();
    await toggleWatched(app, film);
    await _load();
  }

  /// Film visti come [Movie] per la scheda "Visti": i dati completi escono
  /// dalla cache locale (tabella movies); per i film senza snapshot si mostra
  /// una card minimale (titolo + chip "visto"). Nessun accesso di rete: la
  /// ricerca TMDB è nella schermata dedicata.
  List<Movie> get _watchedMovies {
    final out = <Movie>[];
    for (final w in _watched) {
      final id = w.tmdbId;
      if (id != null && _snapPerId.containsKey(id)) {
        out.add(_snapPerId[id]!);
      } else {
        out.add(Movie(id: id, title: w.title, year: 0));
      }
    }
    return out;
  }

  /// Prende gli snapshot dei film visti dalla cache locale del DB. Guard
  /// in-flight per tmdb_id; i tentativi falliti (o assenti) restano marcati
  /// con un Movie minimale per non ritentare a ogni reload.
  Future<void> _ensureSnapshots() async {
    final app = context.read<AppController>();
    for (final w in _watched) {
      final id = w.tmdbId;
      if (id == null ||
          _snapPerId.containsKey(id) ||
          _snapInFlight.contains(id)) {
        continue;
      }
      _snapInFlight.add(id);
      try {
        final snap = await app.db.getMovieSnapshot(id);
        if (!mounted) return;
        setState(() {
          _snapPerId[id] = snap ?? Movie(id: id, title: w.title, year: 0);
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _snapPerId[id] = Movie(id: id, title: w.title, year: 0);
        });
      } finally {
        _snapInFlight.remove(id);
      }
    }
  }

  Future<void> _confirmClear(
      String title, Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: const Text('Sei sicuro? L\'operazione non è reversibile.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await action();
      await _load();
    }
  }

  // --- Filtri / ordinamento (P1/P2) ---

  /// Lista-base della scheda attiva (i generi dei chip dipendono da questa).
  /// Visti e Cronologia non hanno una lista-base per i chip-genere.
  List<Movie> get _listaBaseAttiva {
    if (_scheda == 0) return _favorites;
    if (_scheda == 1) return _watchlist;
    return const [];
  }

  /// Mappa id→nome dei generi presenti in una lista (per i chip del pannello
  /// filtri: solo generi effettivamente usati, non l'elenco TMDB completo).
  Map<int, String> _generiLista(List<Movie> films) {
    final map = <int, String>{};
    for (final m in films) {
      for (var i = 0; i < m.genreIds.length; i++) {
        map.putIfAbsent(
          m.genreIds[i],
          () => i < m.genreNames.length
              ? m.genreNames[i]
              : 'Genere ${m.genreIds[i]}',
        );
      }
    }
    return map;
  }

  /// Filtri attivi nel pannello (genere/visti/ordinamento): l'indicatore sul
  /// pulsante mostra questo numero. La ricerca ha il suo stato visibile
  /// nella barra (e il suo "x").
  int get _filtriPannelloAttivi =>
      (_genreFilter.isNotEmpty ? 1 : 0) +
      (_watch != _WatchFilter.all ? 1 : 0) +
      (_sort != _SortMode.none ? 1 : 0);

  /// Applica ricerca + filtri + ordinamento a una lista di film. La ricerca
  /// è case-insensitive e finds parziali; il genere è OR (uno qualsiasi dei
  /// selezionati); il filtro visti usa lo stato "già visto" dei film.
  List<Movie> _filtrati(AppController app, List<Movie> base) {
    var out = base;
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      out = out.where((m) => m.title.toLowerCase().contains(q)).toList();
    }
    if (_genreFilter.isNotEmpty) {
      out = out.where((m) => m.genreIds.any(_genreFilter.contains)).toList();
    }
    if (_watch != _WatchFilter.all) {
      out = out
          .where((m) => _watch == _WatchFilter.watched
              ? app.isWatched(m)
              : !app.isWatched(m))
          .toList();
    }
    switch (_sort) {
      case _SortMode.az:
        out = [...out]..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _SortMode.za:
        out = [...out]..sort(
            (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
      case _SortMode.voteDesc:
        out = [...out]..sort((a, b) => b.rating.compareTo(a.rating));
      case _SortMode.voteAsc:
        out = [...out]..sort((a, b) => a.rating.compareTo(b.rating));
      case _SortMode.none:
        break;
    }
    return out;
  }

  /// Come [_filtrati] per la cronologia: ricerca sul titolo, filtro visti
  /// (match per tmdb_id o titolo), ordinamento alfabetico. La cronologia non
  /// ha generi né voto: quelle opzioni non le riguardano.
  List<HistoryEntry> _filtratiHistory(AppController app) {
    var out = _history;
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      out = out.where((h) => h.movieTitle.toLowerCase().contains(q)).toList();
    }
    if (_watch != _WatchFilter.all) {
      out = out.where((h) {
        final visto =
            app.isWatched(Movie(id: h.tmdbId, title: h.movieTitle, year: 0));
        return _watch == _WatchFilter.watched ? visto : !visto;
      }).toList();
    }
    switch (_sort) {
      case _SortMode.az:
        out = [...out]..sort((a, b) =>
            a.movieTitle.toLowerCase().compareTo(b.movieTitle.toLowerCase()));
      case _SortMode.za:
        out = [...out]..sort((a, b) =>
            b.movieTitle.toLowerCase().compareTo(a.movieTitle.toLowerCase()));
      default:
        break; // none / voto: la cronologia non ha voto → ordine naturale.
    }
    return out;
  }

  Future<void> _apriPannelloFiltri() async {
    // I chip-genere mostrano solo i generi presenti nella lista attiva; la
    // cronologia non ne ha. L'ordinamento per voto non riguarda la
    // cronologia (nessun voto nei dati).
    // Visti e Cronologia: niente chip-genere (la scheda "Visti" è costruita
    // dagli snapshot, senza generi garantiti; la cronologia non ne ha).
    final generi = _scheda >= 2
        ? <int, String>{}
        : _generiLista(_scheda == 0 ? _favorites : _watchlist);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _PannelloFiltri(
        generiDisponibili: generi,
        mostraVoti: _scheda < 2,
        sortIniziale: _sort,
        generiIniziali: Set<int>.of(_genreFilter),
        watchIniziale: _watch,
        onSort: (s) => setState(() => _sort = s),
        onGeneri: (g) => setState(() => _genreFilter = g),
        onWatch: (w) => setState(() => _watch = w),
        onReset: () => setState(() {
          _sort = _SortMode.none;
          _genreFilter = {};
          _watch = _WatchFilter.all;
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Liste salvate'),
        actions: [
          // Ricerca TMDB dedicata: la barra sotto cerca nei dati salvati,
          // qui si cerca su TMDB.
          IconButton(
            key: const Key('liste-cerca-tmdb'),
            tooltip: 'Cerca su TMDB',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SearchScreen()),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const LoadingState(message: 'Caricamento liste…')
            : _error != null
                ? ErrorState(
                    message: _error!,
                    onRetry: _load,
                  )
                : Column(
                    children: [
                      // Tre bottoni fissi in alto: una lista alla volta,
                      // scroll solo nella lista attiva (P6).
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: KeyedSubtree(
                          key: tutorialListsTabsKey,
                          child: SegmentedButton<int>(
                            key: const Key('liste-schede'),
                            segments: [
                              ButtonSegment<int>(
                                value: 0,
                                label: Text('Preferiti (${_favorites.length})'),
                              ),
                              ButtonSegment<int>(
                                value: 1,
                                label: Text('Da vedere (${_watchlist.length})'),
                              ),
                              ButtonSegment<int>(
                                value: 2,
                                label: Text('Visti (${_watched.length})'),
                              ),
                              ButtonSegment<int>(
                                value: 3,
                                label: Text('Cronologia (${_history.length})'),
                              ),
                            ],
                            selected: {_scheda},
                            onSelectionChanged: (set) {
                              setState(() {
                                _scheda = set.first;
                                // I generi selezionati che non esistono nella
                                // nuova lista vengono rimossi: altrimenti il
                                // filtro nasconderebbe tutto senza una causa
                                // visibile (i chip non vengono mostrati).
                                final disponibili =
                                    _generiLista(_listaBaseAttiva).keys.toSet();
                                _genreFilter = _genreFilter
                                    .where(disponibili.contains)
                                    .toSet();
                              });
                            },
                          ),
                        ),
                      ),
                      // Barra di ricerca + pulsante filtri/ordinamento (P1/P2):
                      // fissi in alto, agiscono sulla lista attiva.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('liste-ricerca'),
                                decoration: InputDecoration(
                                  hintText: _scheda == 3
                                      ? 'Cerca nella cronologia…'
                                      : _scheda == 2
                                          ? 'Cerca nei film visti…'
                                          : 'Cerca per titolo…',
                                  prefixIcon: const Icon(Icons.search),
                                  suffixIcon: _query.isNotEmpty
                                      ? IconButton(
                                          key: const Key(
                                              'liste-ricerca-cancella'),
                                          tooltip: 'Svuota la ricerca',
                                          icon: const Icon(Icons.clear),
                                          onPressed: () =>
                                              setState(() => _query = ''),
                                        )
                                      : null,
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onChanged: (v) => setState(() => _query = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Indicatore: il contatore compare solo quando
                            // ci sono filtri/ordinamento attivi (P2).
                            Badge.count(
                              count: _filtriPannelloAttivi,
                              backgroundColor:
                                  Theme.of(context).colorScheme.primary,
                              textStyle: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                              child: IconButton.filled(
                                key: const Key('liste-filtri'),
                                tooltip: 'Filtri e ordinamento',
                                onPressed: _apriPannelloFiltri,
                                icon: const Icon(Icons.tune),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          children: [
                            if (_scheda == 0) ..._preferiti(app, theme),
                            if (_scheda == 1) ..._daVedere(app, theme),
                            if (_scheda == 2) ..._visti(app, theme),
                            if (_scheda == 3) ..._cronologia(app, theme),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }

  /// Empty state "nessun risultato" condiviso: la lista-base ha film ma
  /// ricerca/filtri/ordinamento non ne lasciano nessuno.
  static const EmptyState _nessunRisultato = EmptyState(
    icon: Icons.search_off,
    title: 'Nessun film trovato',
    subtitle: 'Nessun risultato con la ricerca o i filtri attivi. Prova a '
        'modificarli o a svuotare la ricerca.',
  );

  List<Widget> _preferiti(AppController app, ThemeData theme) {
    final films = _filtrati(app, _favorites);
    return [
      SectionHeader(
        title: 'Film preferiti',
        action: _favorites.isEmpty
            ? null
            : TextButton.icon(
                onPressed: () => _confirmClear(
                  'Svuotare i preferiti?',
                  () => app.db.clearFavorites(),
                ),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Svuota'),
              ),
      ),
      if (_favorites.isEmpty)
        const EmptyState(
          icon: Icons.favorite_border,
          title: 'Nessun preferito',
          subtitle: 'Aggiungi un film ai preferiti dal risultato in '
              'Modalità 1: il cuore sul film lo mette in lista.',
        )
      else if (films.isEmpty)
        _nessunRisultato
      else
        // Indice nell'etichetta Hero: garantisce tag univoci anche se lo
        // stesso film fosse salvato due volte (righe db diverse) — P3-2.
        ...films.asMap().entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: MovieCard(
                  movie: e.value,
                  compact: true,
                  watched: app.isWatched(e.value),
                  heroTag: 'fav-${e.value.id ?? e.value.title}-${e.key}',
                  onTap: () => openMovieDetail(
                    context,
                    e.value,
                    heroTag: 'fav-${e.value.id ?? e.value.title}-${e.key}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Rimuovi',
                    icon: const Icon(Icons.close),
                    color: theme.colorScheme.error,
                    onPressed: e.value.rowId == null
                        ? null
                        : () => _removeFavorite(e.value.rowId!),
                  ),
                ),
              ),
            ),
    ];
  }

  List<Widget> _daVedere(AppController app, ThemeData theme) {
    final films = _filtrati(app, _watchlist);
    return [
      const SectionHeader(title: 'Da vedere'),
      if (_watchlist.isEmpty)
        const EmptyState(
          icon: Icons.playlist_add,
          title: 'Lista "da vedere" vuota',
          subtitle: 'Aggiungi film dalla scheda o dal risultato random: con '
              'almeno 3 film si attiva il filtro automatico "Dalla mia '
              'lista".',
        )
      else if (films.isEmpty)
        _nessunRisultato
      else
        // Segnare come visto toglie il film da questa lista (DB + cache):
        // qui le card mostrate non sono viste. Il flag `watched` su MovieCard
        // resta un indicatore difensivo per il caso limite in cui un film già
        // visto venga riaggiunto alla lista.
        ...films.asMap().entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MovieCard(
                      movie: e.value,
                      compact: true,
                      watched: app.isWatched(e.value),
                      heroTag: 'watch-${e.value.id ?? e.value.title}-${e.key}',
                      onTap: () => openMovieDetail(
                        context,
                        e.value,
                        heroTag:
                            'watch-${e.value.id ?? e.value.title}-${e.key}',
                      ),
                      trailing: IconButton(
                        tooltip: 'Rimuovi',
                        icon: const Icon(Icons.close),
                        color: theme.colorScheme.error,
                        onPressed: e.value.rowId == null
                            ? null
                            : () => _removeWatchlist(e.value.rowId!),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: Key('watchlist-toggle-${e.key}'),
                        onPressed: app.isWatched(e.value)
                            // Difensivo: il marking "visto" toglie il film
                            // dalla lista; se comunque ci fosse, il pulsante
                            // lo rimuove da "Da vedere".
                            ? (e.value.rowId == null
                                ? null
                                : () => _removeWatchlist(e.value.rowId!))
                            : () => _toggleWatched(e.value),
                        icon: Icon(
                          app.isWatched(e.value)
                              ? Icons.check_circle
                              : Icons.check_circle_outline,
                          size: 16,
                        ),
                        label: Text(
                          app.isWatched(e.value)
                              ? 'Già visto — rimuovi dalla lista'
                              : 'Segna come visto',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    ];
  }

  List<Widget> _visti(AppController app, ThemeData theme) {
    final films = _filtrati(app, _watchedMovies);
    return [
      SectionHeader(title: 'Film visti'),
      if (_watched.isEmpty)
        const EmptyState(
          icon: Icons.check_circle_outline,
          title: 'Nessun film visto',
          subtitle: 'Segna un film come visto dalla scheda, dai risultati '
              'della ricerca o dalle liste: finisce qui e resta salvato.',
        )
      else if (films.isEmpty)
        _nessunRisultato
      else
        ...films.asMap().entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: MovieCard(
                  movie: e.value,
                  compact: true,
                  watched: true,
                  favorite: app.isFavorite(e.value),
                  inWatchlist: app.isInWatchlist(e.value),
                  heroTag: 'visti-${e.value.id ?? e.value.title}-${e.key}',
                  onTap: () => openMovieDetail(
                    context,
                    e.value,
                    heroTag: 'visti-${e.value.id ?? e.value.title}-${e.key}',
                  ),
                  // Rimozione via helper condiviso (nessun messaggio: lo stato
                  // delle icone è il feedback).
                  trailing: IconButton(
                    key: Key('visti-rimuovi-${e.key}'),
                    tooltip: 'Rimuovi dai visti',
                    icon: const Icon(Icons.close),
                    color: theme.colorScheme.error,
                    onPressed: () => _toggleWatched(e.value),
                  ),
                ),
              ),
            ),
    ];
  }

  List<Widget> _cronologia(AppController app, ThemeData theme) {
    final entries = _filtratiHistory(app);
    return [
      SectionHeader(
        title: 'Cronologia (ultimi $_historyLimit)',
        action: _history.isEmpty
            ? null
            : TextButton.icon(
                onPressed: () => _confirmClear(
                  'Svuotare la cronologia?',
                  () => app.db.clearHistory(),
                ),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Svuota'),
              ),
      ),
      if (_history.isEmpty)
        const EmptyState(
          icon: Icons.history,
          title: 'Nessuna cronologia',
          subtitle: 'I film estratti in Modalità 1 compaiono qui, gli ultimi '
              '5 dal più recente.',
        )
      else if (entries.isEmpty)
        _nessunRisultato
      else
        ...entries.asMap().entries.map(
              (e) => _HistoryTile(
                key: Key('history-tile-${e.key}'),
                entry: e.value,
              ),
            ),
    ];
  }
}

/// Bottom sheet "Filtri e ordinamento" (P2). Mantiene copie locali delle
/// scelte (per il feedback dei chip) e le notifica al genitore a ogni
/// modifica, che le applica alla lista attiva in tempo reale.
class _PannelloFiltri extends StatefulWidget {
  final Map<int, String> generiDisponibili;
  final bool mostraVoti;
  final _SortMode sortIniziale;
  final Set<int> generiIniziali;
  final _WatchFilter watchIniziale;
  final ValueChanged<_SortMode> onSort;
  final ValueChanged<Set<int>> onGeneri;
  final ValueChanged<_WatchFilter> onWatch;
  final VoidCallback onReset;

  const _PannelloFiltri({
    required this.generiDisponibili,
    required this.mostraVoti,
    required this.sortIniziale,
    required this.generiIniziali,
    required this.watchIniziale,
    required this.onSort,
    required this.onGeneri,
    required this.onWatch,
    required this.onReset,
  });

  @override
  State<_PannelloFiltri> createState() => _PannelloFiltriState();
}

class _PannelloFiltriState extends State<_PannelloFiltri> {
  late _SortMode _sort = widget.sortIniziale;
  late Set<int> _generi = Set<int>.of(widget.generiIniziali);
  late _WatchFilter _watch = widget.watchIniziale;

  void _setSort(_SortMode s) {
    setState(() => _sort = s);
    widget.onSort(s);
  }

  void _toggleGenre(int id) {
    setState(() {
      if (_generi.contains(id)) {
        _generi.remove(id);
      } else {
        _generi.add(id);
      }
    });
    widget.onGeneri(Set<int>.of(_generi));
  }

  void _setWatch(_WatchFilter w) {
    setState(() => _watch = w);
    widget.onWatch(w);
  }

  void _reset() {
    setState(() {
      _sort = _SortMode.none;
      _generi = {};
      _watch = _WatchFilter.all;
    });
    widget.onReset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ordinamento', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('filtri-sort-none'),
                  label: const Text('Predefinito'),
                  selected: _sort == _SortMode.none,
                  onSelected: (_) => _setSort(_SortMode.none),
                ),
                ChoiceChip(
                  key: const Key('filtri-sort-az'),
                  label: const Text('A-Z'),
                  selected: _sort == _SortMode.az,
                  onSelected: (_) => _setSort(_SortMode.az),
                ),
                ChoiceChip(
                  key: const Key('filtri-sort-za'),
                  label: const Text('Z-A'),
                  selected: _sort == _SortMode.za,
                  onSelected: (_) => _setSort(_SortMode.za),
                ),
                if (widget.mostraVoti) ...[
                  ChoiceChip(
                    key: const Key('filtri-sort-voto-desc'),
                    label: const Text('Voto ↓'),
                    selected: _sort == _SortMode.voteDesc,
                    onSelected: (_) => _setSort(_SortMode.voteDesc),
                  ),
                  ChoiceChip(
                    key: const Key('filtri-sort-voto-asc'),
                    label: const Text('Voto ↑'),
                    selected: _sort == _SortMode.voteAsc,
                    onSelected: (_) => _setSort(_SortMode.voteAsc),
                  ),
                ],
              ],
            ),
            if (widget.generiDisponibili.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Genere (puoi scegliere più valori)',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in widget.generiDisponibili.entries)
                    ChoiceChip(
                      key: Key('filtri-genere-${entry.key}'),
                      label: Text(entry.value),
                      selected: _generi.contains(entry.key),
                      onSelected: (_) => _toggleGenre(entry.key),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text('Visti', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('filtri-watch-all'),
                  label: const Text('Tutti'),
                  selected: _watch == _WatchFilter.all,
                  onSelected: (_) => _setWatch(_WatchFilter.all),
                ),
                ChoiceChip(
                  key: const Key('filtri-watch-watched'),
                  label: const Text('Visti'),
                  selected: _watch == _WatchFilter.watched,
                  onSelected: (_) => _setWatch(_WatchFilter.watched),
                ),
                ChoiceChip(
                  key: const Key('filtri-watch-unwatched'),
                  label: const Text('Non visti'),
                  selected: _watch == _WatchFilter.unwatched,
                  onSelected: (_) => _setWatch(_WatchFilter.unwatched),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                TextButton.icon(
                  key: const Key('filtri-reimposta'),
                  onPressed: _reset,
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('Reimposta'),
                ),
                const Spacer(),
                FilledButton(
                  key: const Key('filtri-chiudi'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Fine'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Riga della cronologia: toccandola si apre la scheda del film, come nelle
/// altre liste (il film è ricostruito dai dati salvati nella entry).
class _HistoryTile extends StatelessWidget {
  final HistoryEntry entry;

  const _HistoryTile({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final when = DateTime.fromMillisecondsSinceEpoch(entry.pickedAt);
    final date =
        '${when.day.toString().padLeft(2, '0')}/${when.month.toString().padLeft(2, '0')}/${when.year}';
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openMovieDetail(
        context,
        Movie(id: entry.tmdbId, title: entry.movieTitle, year: 0),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              entry.mode == 'couples'
                  ? Icons.favorite_border
                  : entry.mode == 'friends'
                      ? Icons.groups_outlined
                      : Icons.casino_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.movieTitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.modeLabel} · $date',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (entry.detail != null && entry.detail!.isNotEmpty)
              Icon(Icons.chevron_right,
                  size: 18, color: theme.colorScheme.outline),
          ],
        ),
      ),
    );
  }
}
