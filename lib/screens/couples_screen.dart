import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/couples_controller.dart';
import '../models/movie.dart';
import '../tutorial/tutorial_targets.dart';
import '../widgets/movie_actions.dart';
import '../widgets/movie_card.dart';
import '../widgets/state_views.dart';
import 'movie_detail_screen.dart';

/// Modalità 3 — "Couples film".
///
/// Due liste (Lei/Lui, rinominabili) + vista "Entrambi". L'utente aggiunge i
/// film che preferisce (cercando nel servizio): l'aggiunta vale per ENTRAMBE
/// le liste (operazione unica), così il film è disponibile a tutti e due.
/// Poi estrazione a caso (facoltativamente filtrata per genere), con "Rigira"
/// per un altro film e "Da vedere" per aggiungere la scelta alla lista
/// condivisa (la cronologia della serata è stata rimossa per scelta).
class CouplesScreen extends StatefulWidget {
  const CouplesScreen({super.key});

  @override
  State<CouplesScreen> createState() => _CouplesScreenState();
}

class _CouplesScreenState extends State<CouplesScreen> {
  final _searchCtrl = TextEditingController();
  List<Movie> _searchResults = [];
  bool _searching = false;
  bool _searchingError = false;

  /// Ultima query cercata (per il pulsante "Riprova" sull'errore).
  String _lastQuery = '';

  /// Generazione dell'ultima ricerca: risposte vecchie vengono scartate
  /// se l'utente continua a digitare (evita che un risultato lento
  /// sovrascriva risultati più recenti).
  int _searchGen = 0;

  /// True dopo una ricerca completata con successo: serve per distinguere
  /// "non hai ancora cercato" da "la ricerca non ha prodotto nulla".
  bool _searchDone = false;

  /// Timer del debounce della ricerca: attende che l'utente smetta di
  /// digitare prima di chiamare il servizio, così un titolo lungo non
  /// scatena una richiesta TMDB per ogni tasto premuto.
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    final c = context.read<CouplesController>();
    // I caricamenti partono DOPO il primo frame: CouplesController.loadFilms
    // notifica gli listener in modo sincrono (stato "loading"), e farlo
    // durante la build segnerebbe il provider come dirty mentre il framework
    // sta già costruendo (assertion in debug + notifica persa). Un frame di
    // ritardo è invisibile all'utente.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      c.loadProfiles();
      c.loadGenres();
      c.loadFilms();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Handler di [TextField.onChanged]: debounce di 400 ms prima di cercare.
  /// Svuotare il campo azzera i risultati subito (nessuna richiesta in volo).
  void _onQueryChanged(String query) {
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      _search(query);
      return;
    }
    _searchDebounce =
        Timer(const Duration(milliseconds: 400), () => _search(query));
  }

  Future<void> _search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _searchGen++; // invalida eventuali ricerche in volo
      setState(() {
        _searchResults = [];
        _searching = false;
        _searchingError = false;
        _searchDone = false;
        _lastQuery = '';
      });
      return;
    }
    final gen = ++_searchGen;
    setState(() {
      _searching = true;
      _searchingError = false;
      _lastQuery = trimmed;
    });
    try {
      final c = context.read<CouplesController>();
      final results = await c.app.service.search(trimmed);
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searchResults = results;
        _searching = false;
        _searchDone = true;
      });
    } catch (e) {
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searchResults = [];
        _searching = false;
        _searchDone = false;
        _searchingError = true;
      });
    }
  }

  /// Estrazione con feedback quando non ci sono candidati (lista vuota o
  /// filtro genere troppo restrittivo): niente tap "a vuoto".
  void _onExtract() {
    final c = context.read<CouplesController>();
    if (c.candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            c.films.isEmpty
                ? 'La lista è vuota: cerca e aggiungi prima dei film.'
                : 'Nessun film corrisponde al filtro genere selezionato.',
          ),
        ),
      );
      return;
    }
    c.extractRandom();
  }

  /// Aggiunta di un film: vale per ENTRAMBE le liste (l'operazione è atomica
  /// lato database, vedi CouplesController.addFilm).
  Future<void> _addFilm(Movie movie) async {
    final c = context.read<CouplesController>();
    await c.addFilm(movie);
    _searchCtrl.clear();
    // Nessun SnackBar di conferma (P8): il film sparisce dai risultati di
    // ricerca e compare nella lista — quello è il feedback. Gli errori
    // (rete, DB) restano messaggati.
    setState(() => _searchResults = []);
  }

  Future<void> _editProfileName(CouplesController c) async {
    final currentName = c.profileName(c.selectedProfileId);
    final ctrl = TextEditingController(text: currentName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rinomina profilo'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome'),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => Navigator.of(ctx).pop(ctrl.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    if (newName != null) await c.renameProfile(c.selectedProfileId, newName);
  }

  Future<void> _confirmClear(CouplesController c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Svuotare la lista?'),
        content: const Text(
          'Tutti i film delle liste couple verranno eliminati per entrambi '
          'i profili. L\'operazione non è reversibile.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Svuota'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await c.clearList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.watch<CouplesController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Couples film'),
        actions: [
          if (c.selectedProfileId != -1)
            IconButton(
              tooltip: 'Rinomina profilo',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _editProfileName(c),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _ProfileTabs(controller: c),
            const SizedBox(height: 16),
            const SectionHeader(title: 'Aggiungi un film'),
            KeyedSubtree(
              key: tutorialCouplesSearchKey,
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Cerca un film per titolo…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchDebounce?.cancel();
                                _searchGen++; // invalida ricerche in volo
                                _searchCtrl.clear();
                                setState(() {
                                  _searchResults = [];
                                  _searchDone = false;
                                  _lastQuery = '';
                                });
                              },
                            )
                          : null,
                  border: const OutlineInputBorder(),
                ),
                onChanged: _onQueryChanged,
              ),
            ),
            if (_searchingError) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ricerca non riuscita. Controlla la connessione o la chiave API.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _search(_lastQuery),
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Riprova'),
                  ),
                ],
              ),
            ],
            if (_searchDone &&
                _searchResults.isEmpty &&
                !_searching &&
                !_searchingError) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Nessun risultato per «$_lastQuery». Prova con un altro titolo.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (_searchResults.isNotEmpty) ...[
              const SizedBox(height: 8),
              ..._searchResults.take(5).map(
                    (m) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.movie_outlined),
                      title: Text(
                        m.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${m.year} · ${m.durationLabel}',
                        style: theme.textTheme.bodySmall,
                      ),
                      trailing: const Icon(Icons.add_circle_outline),
                      onTap: () => _addFilm(m),
                    ),
                  ),
            ],
            const SizedBox(height: 8),
            SectionHeader(title: 'Estrai un film'),
            _TurnBanner(controller: c),
            const SizedBox(height: 12),
            _GenreFilter(controller: c),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: c.loading ? null : _onExtract,
              icon: const Icon(Icons.casino_outlined),
              label: const Text('Estrai dalla lista'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            if (c.current != null) ...[
              const SizedBox(height: 12),
              // Tag Hero con prefisso schermata: la card current di couples
              // e quella di random possono essere montate insieme (tab),
              // il prefisso evita collisioni di tag — P3-2.
              MovieCard(
                movie: c.current!,
                heroTag: 'couples-${c.current!.id ?? c.current!.title}-current',
                onTap: () => openMovieDetail(
                  context,
                  c.current!,
                  heroTag:
                      'couples-${c.current!.id ?? c.current!.title}-current',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          c.candidates.length > 1 ? c.nextExtraction : null,
                      icon: const Icon(Icons.shuffle_outlined),
                      label: const Text('Rigira'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: WatchlistActionButton(
                      inList: c.isCurrentInWatchlist(),
                      onToggle: () => c.toggleWatchlistCurrent(),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            _FilmsSection(controller: c, onClear: () => _confirmClear(c)),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Banner "stasera tocca a...": legato alla lista SELEZIONATA, via
/// [CouplesController.turnText].
class _TurnBanner extends StatelessWidget {
  final CouplesController controller;

  const _TurnBanner({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.person_outline,
              size: 20, color: theme.colorScheme.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              controller.turnText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileTabs extends StatelessWidget {
  final CouplesController controller;

  const _ProfileTabs({required this.controller});

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (id: 0, label: controller.profileName(0)),
      (id: 1, label: controller.profileName(1)),
      (id: -1, label: 'Entrambi'),
    ];
    return SegmentedButton<int>(
      segments: [
        for (final t in tabs)
          ButtonSegment<int>(
            value: t.id,
            label: Text(t.label),
          ),
      ],
      selected: {controller.selectedProfileId},
      onSelectionChanged: (set) {
        controller.selectProfile(set.first);
      },
    );
  }
}

class _GenreFilter extends StatelessWidget {
  final CouplesController controller;

  const _GenreFilter({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<int>(
          key: ValueKey(controller.genreFilterId),
          initialValue: controller.genreFilterId,
          // isExpanded: senza questo il testo dell'item non va in Expanded
          // e con nomi di genere lunghi il Row interno va in overflow.
          isExpanded: true,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.category_outlined),
            border: OutlineInputBorder(),
            hintText: 'Filtro genere (opzionale)',
          ),
          items: [
            const DropdownMenuItem<int>(
                value: null, child: Text('Tutti i generi')),
            ...controller.genres.map((g) => DropdownMenuItem<int>(
                  value: g.id,
                  child: Text(g.name),
                )),
          ],
          onChanged: (id) {
            controller.setGenreFilter(id);
          },
        ),
        if (controller.genresError != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  controller.genresError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: controller.loadGenres,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Riprova'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Sezione liste: singola o due (vista "Entrambi").
class _FilmsSection extends StatelessWidget {
  final CouplesController controller;
  final VoidCallback onClear;

  const _FilmsSection({required this.controller, required this.onClear});

  @override
  Widget build(BuildContext context) {
    if (controller.loading) {
      return const LoadingState(message: 'Caricamento lista…');
    }
    if (controller.error != null) {
      return ErrorState(
        message: controller.error!,
        onRetry: () => controller.loadFilms(),
      );
    }
    if (controller.selectedProfileId == -1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ListSection(
            controller: controller,
            profileId: 0,
            title: controller.profileName(0),
          ),
          const SizedBox(height: 16),
          _ListSection(
            controller: controller,
            profileId: 1,
            title: controller.profileName(1),
          ),
        ],
      );
    }
    return _ListSection(
      controller: controller,
      profileId: controller.selectedProfileId,
      title: controller.profileLabel,
      onClear: controller.films.isEmpty ? null : onClear,
    );
  }
}

class _ListSection extends StatelessWidget {
  final CouplesController controller;
  final int profileId;
  final String title;
  final VoidCallback? onClear;

  const _ListSection({
    required this.controller,
    required this.profileId,
    required this.title,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return FutureBuilder<List<Movie>>(
      future: controller.filmsFor(profileId),
      builder: (context, snapshot) {
        final list = snapshot.data ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: title,
              action: onClear == null
                  ? null
                  : TextButton.icon(
                      onPressed: onClear,
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: const Text('Svuota'),
                    ),
            ),
            if (list.isEmpty)
              EmptyState(
                icon: Icons.favorite_border,
                title: 'Lista vuota',
                subtitle: 'Cerca e aggiungi dei film qui sopra.',
              )
            else
              // Tag Hero: prefisso profilo + indice dentro la lista. In
              // vista "Entrambi" due liste sono sulla STESSA rotta e lo
              // stesso film può comparci in entrambe alla stessa posizione:
              // senza profileId i tag colliderebbero (crash Hero) — P3-2.
              ...list.asMap().entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: MovieCard(
                        movie: e.value,
                        compact: true,
                        heroTag:
                            'couples-p$profileId-${e.value.id ?? e.value.title}-${e.key}',
                        onTap: () => openMovieDetail(
                          context,
                          e.value,
                          heroTag:
                              'couples-p$profileId-${e.value.id ?? e.value.title}-${e.key}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Rimuovi (per entrambi)',
                          icon: const Icon(Icons.close),
                          color: theme.colorScheme.error,
                          onPressed: () => controller.removeFilm(e.value),
                        ),
                      ),
                    ),
                  ),
          ],
        );
      },
    );
  }
}
