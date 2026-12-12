import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/friends_controller.dart';
import '../models/movie.dart';
import '../widgets/movie_actions.dart';
import '../widgets/movie_card.dart';
import '../widgets/state_views.dart';
import 'movie_detail_screen.dart';
import 'random_screen.dart';

/// Modalità 2 — "Serata tra amici".
///
/// Fase 1 "Proposte": ogni partecipante sceglie un genere OPPURE un film
/// specifico (ricerca). Fase 2 "Votazione": ogni partecipante vota per UNA
/// proposta; il vincitore è la proposta con più voti; in caso di parità si
/// può estrarre il vincitore a sorteggio (P2-7). La classifica è sempre
/// visibile.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  bool _voting = false;

  @override
  void initState() {
    super.initState();
    context.read<FriendsController>().loadGenres();
  }

  void _reset() {
    context.read<FriendsController>().reset();
    setState(() => _voting = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.watch<FriendsController>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Serata tra amici'),
        actions: [
          if (c.participants.isNotEmpty)
            TextButton.icon(
              onPressed: _reset,
              icon: const Icon(Icons.restart_alt, size: 18),
              label: const Text('Reset'),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (c.error != null) ...[
              // Errore di caricamento generi (o altro I/O del controller):
              // prima non veniva mai mostrato — l'utente vedeva un dropdown
              // vuoto senza capirne il motivo.
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off_outlined,
                        size: 18, color: theme.colorScheme.onErrorContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        c.error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: c.loadGenres,
                      child: const Text('Riprova'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (c.participants.isEmpty)
              EmptyState(
                icon: Icons.groups_outlined,
                title: 'Nessun partecipante',
                subtitle:
                    'Aggiungi le persone della serata e fai proporre loro un genere o un film.',
                action: FilledButton.icon(
                  onPressed: () => c.addParticipant(),
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('Aggiungi partecipante'),
                ),
              )
            else ...[
              if (!_voting) ...[
                SectionHeader(title: 'Proposte'),
                Text(
                  'Ogni persona sceglie un genere oppure un film specifico.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                ...c.participants.asMap().entries.map(
                      (e) => _ParticipantCard(
                        controller: c,
                        participant: e.value,
                        index: e.key,
                      ),
                    ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => c.addParticipant(),
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('Aggiungi partecipante'),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: c.allProposalsComplete
                      ? () => setState(() => _voting = true)
                      : null,
                  icon: const Icon(Icons.how_to_vote_outlined),
                  label: const Text('Passa alla votazione'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
                if (!c.allProposalsComplete)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Completa tutte le proposte per passare alla votazione.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ] else ...[
                SectionHeader(title: 'Votazione'),
                Text(
                  'Ogni persona vota per una proposta. Il vincitore è la proposta con più voti.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                ...c.participants.map(
                  (p) => _VotingCard(controller: c, participant: p),
                ),
                const SizedBox(height: 16),
                if (c.allVoted) ...[
                  _ResultsSection(controller: c),
                ] else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Voti obbligatori: ${c.votes.length}/${c.participants.length}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _voting = false),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Modifica proposte'),
                ),
              ],
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Scheda di proposta per una persona.
class _ParticipantCard extends StatefulWidget {
  final FriendsController controller;
  final FriendParticipant participant;
  final int index;

  const _ParticipantCard({
    required this.controller,
    required this.participant,
    required this.index,
  });

  @override
  State<_ParticipantCard> createState() => _ParticipantCardState();
}

class _ParticipantCardState extends State<_ParticipantCard> {
  final _nameCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  List<Movie> _searchResults = [];
  bool _searching = false;

  /// Ultima query cercata (per "Riprova") e generazione per scartare le
  /// risposte vecchie se l'utente continua a digitare.
  String _lastQuery = '';
  int _searchGen = 0;
  bool _searchError = false;
  bool _searchDone = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.participant.name;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _searchGen++; // invalida eventuali ricerche in volo
      setState(() {
        _searchResults = [];
        _searching = false;
        _searchError = false;
        _searchDone = false;
        _lastQuery = '';
      });
      return;
    }
    final gen = ++_searchGen;
    setState(() {
      _searching = true;
      _searchError = false;
      _lastQuery = trimmed;
    });
    try {
      final results = await widget.controller.app.service.search(trimmed);
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searchResults = results;
        _searching = false;
        _searchDone = true;
      });
    } catch (e) {
      // Prima falliva in silenzio: ora l'errore è visibile e ritentabile.
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searchResults = [];
        _searching = false;
        _searchError = true;
        _searchDone = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.controller;
    final p = widget.participant;
    final isGenre = p.proposal.type == 'genre';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: Text(
                      '${widget.index + 1}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: UnderlineInputBorder(),
                      labelText: 'Nome',
                    ),
                    onSubmitted: (v) => c.renameParticipant(p.id, v),
                  ),
                ),
                IconButton(
                  tooltip: 'Rimuovi',
                  icon: const Icon(Icons.delete_outline),
                  color: theme.colorScheme.error,
                  onPressed: () => c.removeParticipant(p.id),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment<String>(
                  value: 'genre',
                  icon: Icon(Icons.category_outlined, size: 16),
                  label: Text('Genere'),
                ),
                ButtonSegment<String>(
                  value: 'movie',
                  icon: Icon(Icons.movie_outlined, size: 16),
                  label: Text('Film'),
                ),
              ],
              selected: {p.proposal.type},
              onSelectionChanged: (set) => c.setProposalType(p.id, set.first),
            ),
            const SizedBox(height: 10),
            if (isGenre)
              DropdownButtonFormField<int>(
                key: ValueKey(p.proposal.genreId),
                initialValue: p.proposal.genreId,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.category_outlined),
                  hintText: 'Scegli un genere',
                  border: OutlineInputBorder(),
                ),
                items: c.genres
                    .map((g) => DropdownMenuItem<int>(
                          value: g.id,
                          child: Text(g.name, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (id) {
                  if (id != null) c.setProposalGenre(p.id, id);
                },
              )
            else ...[
              if (p.proposal.movie != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.movie_outlined, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          p.proposal.movie!.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cambia film',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () {
                          c.setProposalType(p.id, 'movie');
                          _searchCtrl.clear();
                          setState(() => _searchResults = []);
                        },
                      ),
                    ],
                  ),
                )
              else
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Cerca un film per titolo…',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: _search,
                ),
              if (_searchError)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline,
                          size: 16, color: theme.colorScheme.error),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Ricerca non riuscita.',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.error),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _search(_lastQuery),
                        child: const Text('Riprova'),
                      ),
                    ],
                  ),
                ),
              if (_searchDone && _searchResults.isEmpty && !_searchError)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Nessun risultato per «$_lastQuery».',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              if (_searchResults.isNotEmpty && p.proposal.movie == null) ...[
                const SizedBox(height: 6),
                ..._searchResults.take(4).map(
                      (m) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.movie_outlined, size: 18),
                        title: Text(
                          m.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                        trailing:
                            const Icon(Icons.add_circle_outline, size: 18),
                        onTap: () {
                          c.setProposalMovie(p.id, m);
                          _searchCtrl.clear();
                          setState(() => _searchResults = []);
                        },
                      ),
                    ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Scheda di votazione per una persona.
class _VotingCard extends StatelessWidget {
  final FriendsController controller;
  final FriendParticipant participant;

  const _VotingCard({required this.controller, required this.participant});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final myVote = c.votes[participant.id];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${participant.name} vota per…',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            RadioGroup<int>(
              groupValue: myVote,
              onChanged: (v) {
                if (v != null) c.castVote(participant.id, v);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: c.participants.asMap().entries.map(
                  (e) {
                    final idx = e.key;
                    final proposal = e.value.proposal;
                    final isChosen = myVote == idx;
                    return RadioListTile<int>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: idx,
                      title: Text(
                        '${e.value.name}: ${proposal.label}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: isChosen ? FontWeight.w700 : null,
                          color: isChosen ? theme.colorScheme.primary : null,
                        ),
                      ),
                    );
                  },
                ).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Risultati: vincitore + classifica.
class _ResultsSection extends StatelessWidget {
  final FriendsController controller;

  const _ResultsSection({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // P3-4: rispetta "riduci animazioni" di sistema — transizioni istantanee.
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final c = controller;
    final app = context.watch<AppController>();
    final winner = c.effectiveWinnerIndex;
    final ranking = c.ranking;
    // Proposta del vincitore: film (→ azioni + poster, mod 2) o genere
    // (→ "Vai a estrarre un film", mod 3). Locali promossi a non-null dai
    // respective `if` qui sotto.
    final winnerProposal =
        winner != null ? c.participants[winner].proposal : null;
    final winnerMovie = (winnerProposal != null && winnerProposal.type == 'movie')
        ? winnerProposal.movie
        : null;
    final winnerGenreId = (winnerProposal != null && winnerProposal.type == 'genre')
        ? winnerProposal.genreId
        : null;

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.emoji_events_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Risultati',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Vincitore o parità: transizione con scala+dissolvenza quando
            // il sorteggio risolve la parità (P2-7).
            AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 450),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: winner != null
                  ? Column(
                      key: ValueKey('vincitore-$winner'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Vincitore: ${c.participants[winner].name}',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '«${c.participants[winner].proposal.label}» — ${ranking.first['votes']} voti',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        if (c.tieBreakUsed) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Sorteggio tra le pari: la proposta vincente è '
                            'uscita a sorte.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                        // Mod 2: vincitore = FILM → poster cliccabile (→ dettaglio)
                        // + stesse azioni di Film random (widget condivisi, logica
                        // in AppController).
                        if (winnerMovie != null) ...[
                          const SizedBox(height: 12),
                          MovieCard(
                            movie: winnerMovie,
                            heroTag:
                                'friends-vincitore-${winnerMovie.id ?? winnerMovie.title}',
                            onTap: () => openMovieDetail(
                              context,
                              winnerMovie,
                              heroTag:
                                  'friends-vincitore-${winnerMovie.id ?? winnerMovie.title}',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              WatchlistActionButton(
                                inList: app.isInWatchlist(winnerMovie),
                                onToggle: () =>
                                    app.toggleWatchlist(winnerMovie),
                              ),
                              FavoriteActionButton(
                                isFav: app.isFavorite(winnerMovie),
                                onToggle: () =>
                                    app.toggleFavorite(winnerMovie),
                              ),
                              WatchedActionButton(
                                isWatched:
                                    app.watchedFor(winnerMovie) != null,
                                onToggle: () {
                                  final item =
                                      app.watchedFor(winnerMovie);
                                  if (item != null && item.id != null) {
                                    app.removeWatchedItem(item.id!);
                                  } else {
                                    app.markWatched(winnerMovie);
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                        // Mod 3: vincitore = GENERE → porta a Film random con il
                        // genere pre-selezionato (preset, non sovrascrive i filtri
                        // salvati).
                        if (winnerGenreId != null) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => RandomScreen(
                                  preset:
                                      RandomPreset(genreId: winnerGenreId),
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.movie_outlined),
                            label: const Text('Vai a estrarre un film'),
                          ),
                        ],
                      ],
                    )
                  : Column(
                      key: const ValueKey('parita'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Parità!',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Pari merito in testa: la classifica è qui sotto, '
                          'oppure estrai il vincitore a sorteggio.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: c.resolveTiebreak,
                          icon: const Icon(Icons.casino_outlined),
                          label: const Text('Estrai il vincitore'),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            ...ranking.asMap().entries.map(
              (e) {
                final pos = e.key + 1;
                final r = e.value;
                final idx = r['index'] as int;
                final isWinner = idx == winner;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: isWinner
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '$pos.',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: isWinner
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${r['name']}: ${(r['proposal'] as Proposal).label}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: isWinner ? FontWeight.w700 : null,
                              color:
                                  isWinner ? theme.colorScheme.onPrimary : null,
                            ),
                          ),
                        ),
                        Text(
                          '${r['votes']} voti',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: isWinner
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                controller.clearVotes();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Ricomincia voti'),
            ),
          ],
        ),
      ),
    );
  }
}
