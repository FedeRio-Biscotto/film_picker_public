import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/friends_controller.dart';
import '../models/movie.dart';
import '../tutorial/tutorial_targets.dart';
import '../widgets/movie_actions.dart';
import '../widgets/movie_card.dart';
import '../widgets/state_views.dart';
import 'movie_detail_screen.dart';
import 'random_screen.dart';

/// Modalità 2 — "Serata tra amici".
///
/// Fase 1 "Proposte": ogni partecipante sceglie un genere OPPURE un film
/// specifico (ricerca). Fase 2 "Votazione" A TURNI: il telefono si passa di
/// persona in persona; per ognuna una schermata di passaggio ("Tocca a X:
/// passagli il telefono") seguita dalle sole opzioni di voto di quella
/// persona, con "Indietro" e "Continua" (attivo solo con scelta valida). Le
/// scelte degli altri non sono visibili a chi vota dopo; "Indietro" (anche
/// il tasto di sistema) torna al passo precedente senza perdere né contare
/// due volte i voti. Il vincitore è la proposta con più voti; in caso di
/// parità si può estrarre il vincitore a sorteggio (P2-7). La classifica è
/// sempre visibile nei risultati.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  bool _voting = false;

  /// Stato della votazione a turni: di chi è il turno e quale schermata
  /// mostrarci (passaggio / scelte della persona / risultati).
  int _voterIndex = 0;
  _VoteStep _step = _VoteStep.handoff;

  @override
  void initState() {
    super.initState();
    context.read<FriendsController>().loadGenres();
  }

  void _reset() {
    context.read<FriendsController>().reset();
    setState(() {
      _voting = false;
      _voterIndex = 0;
      _step = _VoteStep.handoff;
    });
  }

  void _startVoting() {
    setState(() {
      _voting = true;
      _voterIndex = 0;
      _step = _VoteStep.handoff;
    });
  }

  void _backToProposals() {
    setState(() {
      _voting = false;
      _voterIndex = 0;
      _step = _VoteStep.handoff;
    });
  }

  /// "Continua": dal turno attuale a quello successivo; dopo l'ultimo si
  /// mostra il riepilogo con i risultati.
  void _advance() {
    final last = _voterIndex >=
        context.read<FriendsController>().participants.length - 1;
    setState(() {
      if (last) {
        _step = _VoteStep.results;
      } else {
        _voterIndex++;
        _step = _VoteStep.handoff;
      }
    });
  }

  /// "Indietro" (pulsante e tasto di sistema Android): al passo precedente.
  /// I voti non si perdono e non si contano due volte: vivono nel controller
  /// keyed per persona e ri-votare sovrascrive la stessa voce.
  void _goBackStep() {
    final n = context.read<FriendsController>().participants.length;
    switch (_step) {
      case _VoteStep.vote:
        // Alla schermata di passaggio della persona che sta votando.
        setState(() => _step = _VoteStep.handoff);
      case _VoteStep.handoff:
        if (_voterIndex == 0) {
          // Dalla prima: conferma prima di annullare l'intera votazione.
          _confirmCancel();
        } else {
          // Al turno della persona precedente: ha già votato, quindi si
          // mostra prima la schermata di passaggio (poi le sue scelte, con
          // il voto già espresso pre-selezionato).
          setState(() => _voterIndex--);
        }
      case _VoteStep.results:
        // All'ultimo turno (passaggio prima, come sopra).
        setState(() {
          _voterIndex = n - 1;
          _step = _VoteStep.handoff;
        });
    }
  }

  Future<void> _confirmCancel() async {
    final conferma = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Annullare la votazione?'),
        content: const Text(
          'Tornerai alla fase delle proposte. I voti già espressi restano '
          'salvati: riaprendo la votazione li troverai pre-selezionati.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Mantieni la votazione'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Torna alle proposte'),
          ),
        ],
      ),
    );
    if (conferma == true && mounted) _backToProposals();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.watch<FriendsController>();

    // Votazione a turni: schermate a tutto schermo (senza AppBar), una per
    // persona più i risultati finali. Il tasto di sistema back segue le
    // stesse regole del pulsante "Indietro".
    if (_voting && c.participants.isNotEmpty) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _goBackStep();
        },
        child: _buildVotingFlow(theme, c),
      );
    }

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
                // Stessa GlobalKey del pulsante "Aggiungi partecipante" più
                // sotto: i due rami (lista vuota / con proposte) sono
                // mutuamente esclusivi, quindi il target del tutorial è
                // sempre presente.
                action: KeyedSubtree(
                  key: tutorialFriendsAddKey,
                  child: FilledButton.icon(
                    onPressed: () => c.addParticipant(),
                    icon: const Icon(Icons.person_add_outlined),
                    label: const Text('Aggiungi partecipante'),
                  ),
                ),
              )
            else ...[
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
              KeyedSubtree(
                key: tutorialFriendsAddKey,
                child: OutlinedButton.icon(
                  onPressed: () => c.addParticipant(),
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('Aggiungi partecipante'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: c.allProposalsComplete ? _startVoting : null,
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
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  /// Schermata corrente della votazione a turni.
  Widget _buildVotingFlow(ThemeData theme, FriendsController c) {
    switch (_step) {
      case _VoteStep.handoff:
        return _HandoffView(
          participant: c.participants[_voterIndex],
          position: _voterIndex + 1,
          total: c.participants.length,
          onStart: () => setState(() => _step = _VoteStep.vote),
        );
      case _VoteStep.vote:
        return _TurnVoteView(
          controller: c,
          index: _voterIndex,
          onBack: _goBackStep,
          onContinue: _advance,
        );
      case _VoteStep.results:
        return _TurnResultsView(
          controller: c,
          onBackToProposals: _backToProposals,
          onRestart: () => setState(() {
            _voterIndex = 0;
            _step = _VoteStep.handoff;
          }),
        );
    }
  }
}

/// Passaggi della votazione a turni.
enum _VoteStep { handoff, vote, results }

/// Schermata di passaggio: "Tocca a X — passagli il telefono". Nasconde ogni
/// informazione sulla votazione finché il telefono non è nelle mani giuste.
class _HandoffView extends StatelessWidget {
  final FriendParticipant participant;
  final int position;
  final int total;
  final VoidCallback onStart;

  const _HandoffView({
    required this.participant,
    required this.position,
    required this.total,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Turno $position di $total',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 32),
                Icon(
                  Icons.smartphone_outlined,
                  size: 72,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 24),
                Text(
                  'Tocca a ${participant.name}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Passagli il telefono',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 48),
                FilledButton.icon(
                  onPressed: onStart,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Inizia'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Schermata di voto DI UNA sola persona: solo le opzioni votabili (stesse
/// di prima), il voto precedente pre-selezionato, "Indietro" e "Continua"
/// (quest'ultimo attivo solo con scelta valida). Nessun riferimento ai voti
/// o alle scelte degli altri.
class _TurnVoteView extends StatelessWidget {
  final FriendsController controller;
  final int index;
  final VoidCallback onBack;
  final VoidCallback onContinue;

  const _TurnVoteView({
    required this.controller,
    required this.index,
    required this.onBack,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    final p = c.participants[index];
    final myVote = c.votes[p.id];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${p.name} vota per…',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Turno ${index + 1} di ${c.participants.length} — '
                    'una sola scelta, poi passa il telefono.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: RadioGroup<int>(
                  groupValue: myVote,
                  onChanged: (v) {
                    if (v != null) c.castVote(p.id, v);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: c.participants.asMap().entries.map(
                      (e) {
                        final idx = e.key;
                        final proposal = e.value.proposal;
                        final isChosen = myVote == idx;
                        return RadioListTile<int>(
                          contentPadding: EdgeInsets.zero,
                          value: idx,
                          title: Text(
                            '${e.value.name}: ${proposal.label}',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: isChosen ? FontWeight.w700 : null,
                              color:
                                  isChosen ? theme.colorScheme.primary : null,
                            ),
                          ),
                        );
                      },
                    ).toList(),
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Indietro'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        // Attivo solo quando la scelta è valida (voto
                        // presente: prima scelta o precedente già espresso).
                        onPressed: myVote != null ? onContinue : null,
                        icon: const Icon(Icons.check),
                        label: const Text('Continua'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Risultati finali: riepilogo in alto, sezione vincitori/classifica come
/// prima sotto. Se i voti sono stati azzerati ("Ricomincia voti"), offre di
/// ricominciare la votazione a turni.
class _TurnResultsView extends StatelessWidget {
  final FriendsController controller;
  final VoidCallback onBackToProposals;
  final VoidCallback onRestart;

  const _TurnResultsView({
    required this.controller,
    required this.onBackToProposals,
    required this.onRestart,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = controller;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (c.allVoted) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.how_to_vote,
                        color: theme.colorScheme.onSecondaryContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Votazione completata: ${c.participants.length} '
                        'voti espressi da ${c.participants.length} persone.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _ResultsSection(controller: c),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onBackToProposals,
                icon: const Icon(Icons.arrow_back),
                label: const Text('Modifica proposte'),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 48),
                child: EmptyState(
                  icon: Icons.how_to_vote_outlined,
                  title: 'Voti azzerati',
                  subtitle: 'La votazione è da ricominciare dal primo.',
                  action: FilledButton.icon(
                    onPressed: onRestart,
                    icon: const Icon(Icons.replay),
                    label: const Text('Ricomincia la votazione'),
                  ),
                ),
              ),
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

  /// Timer del debounce della ricerca: come in CouplesScreen, evita una
  /// richiesta TMDB per ogni tasto premuto.
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.participant.name;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Handler di [TextField.onChanged]: debounce di 400 ms prima di cercare.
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
                          _searchDebounce?.cancel();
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
                  onChanged: _onQueryChanged,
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
    final winnerMovie =
        (winnerProposal != null && winnerProposal.type == 'movie')
            ? winnerProposal.movie
            : null;
    final winnerGenreId =
        (winnerProposal != null && winnerProposal.type == 'genre')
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
                                onToggle: () => app.toggleFavorite(winnerMovie),
                              ),
                              WatchedActionButton(
                                isWatched: app.watchedFor(winnerMovie) != null,
                                onToggle: () {
                                  final item = app.watchedFor(winnerMovie);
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
                                  preset: RandomPreset(genreId: winnerGenreId),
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
