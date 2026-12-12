import 'package:flutter/material.dart';

/// Azioni condivise sulle liste (preferiti / "da vedere" / "già visto"),
/// riusate da Film random, Coppie e Serata tra amici.
///
/// Sono widget **presentazionali**: ricevono lo stato (già in lista / visto) e
/// la callback di toggle, così icona ed etichetta cambiano stato in modo
/// identico in ogni schermata. La logica di toggle NON vive qui: sta nei
/// controller ([AppController] come fonte unica di preferiti/"da vedere"),
/// quindi il comportamento su liste/DB è lo stesso ovunque.
///
/// Pattern coerente con la scheda film e con la vetrina di Film random:
/// l'icona che cambia stato è il feedback (nessun SnackBar di successo).

/// Pulsante "Da vedere" / "In da vedere".
///
/// [filled] = azione primaria ([FilledButton], come nella vetrina quando è
/// mostrato un solo film); altrimenti [OutlinedButton] con bordo/colorazione
/// del tema quando il film è già in lista.
class WatchlistActionButton extends StatelessWidget {
  const WatchlistActionButton({
    super.key,
    required this.inList,
    required this.onToggle,
    this.filled = false,
  });

  /// True se il film è già nella lista "da vedere".
  final bool inList;

  /// Aggiunge/rimuove il film dalla lista (toggle).
  final VoidCallback onToggle;

  /// True per il render "primario" (FilledButton).
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(inList ? Icons.playlist_add_check : Icons.playlist_add);
    final label = Text(inList ? 'In da vedere' : 'Da vedere');
    if (filled) {
      return FilledButton.icon(onPressed: onToggle, icon: icon, label: label);
    }
    final theme = Theme.of(context);
    return OutlinedButton.icon(
      onPressed: onToggle,
      icon: icon,
      label: label,
      style: inList
          ? OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
            )
          : null,
    );
  }
}

/// Pulsante "Preferiti": icona [Icons.favorite] quando è nei preferiti,
/// [Icons.favorite_border] altrimenti; bordo colorato del tema quando attivo.
class FavoriteActionButton extends StatelessWidget {
  const FavoriteActionButton({
    super.key,
    required this.isFav,
    required this.onToggle,
  });

  /// True se il film è nei preferiti.
  final bool isFav;

  /// Aggiunge/rimuove il film dai preferiti (toggle).
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton.icon(
      onPressed: onToggle,
      icon: Icon(isFav ? Icons.favorite : Icons.favorite_border),
      label: const Text('Preferiti'),
      style: isFav
          ? OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
            )
          : null,
    );
  }
}

/// Pulsante "Segna visto" / "Già visto": stato letto da [AppController]
/// (watchedFor/markWatched/removeWatchedItem), stesso pattern della scheda film.
class WatchedActionButton extends StatelessWidget {
  const WatchedActionButton({
    super.key,
    required this.isWatched,
    required this.onToggle,
  });

  /// True se il film risulta già visto.
  final bool isWatched;

  /// Segna/rimuove il film dai "già visti" (toggle).
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton.icon(
      onPressed: onToggle,
      icon: Icon(isWatched ? Icons.check_circle : Icons.check_circle_outline),
      label: Text(isWatched ? 'Già visto' : 'Segna visto'),
      style: isWatched
          ? OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
            )
          : null,
    );
  }
}
