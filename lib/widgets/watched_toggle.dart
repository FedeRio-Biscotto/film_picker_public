import '../controllers/app_controller.dart';
import '../models/movie.dart';

/// Toggle "già visto" condiviso da tutte le schermate (ricerca, liste,
/// scheda film, risultato random).
///
/// Nessun messaggio di conferma: lo stato delle icone è il feedback (regola
/// del progetto: nessuno SnackBar sulle azioni). Segnare come visto rimuove
/// anche il film da "Da vedere" (vedi [AppController.markWatched]); la
/// rimozione passa sempre da [AppController.removeWatchedItem] (riga DB) e
/// [AppController.markWatched] è no-op se il film è già visto: nessun
/// duplicato in database.
Future<void> toggleWatched(AppController app, Movie movie) async {
  final item = app.watchedFor(movie);
  if (item != null && item.id != null) {
    await app.removeWatchedItem(item.id!);
  } else {
    await app.markWatched(movie);
  }
}
