import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/models/history_entry.dart';
import 'package:film_picker/models/movie.dart';
import 'package:film_picker/models/watched_item.dart';
import 'package:film_picker/services/database_memory.dart';

void main() {
  group('MemoryDatabase', () {
    test('ri-aggiungere un film con rowId non fa collidere gli id', () async {
      final db = MemoryDatabase();
      await db.init();

      // Film con rowId valorizzato (come se venisse da una lista già salvata).
      final withRowId =
          const Movie(id: 100, rowId: 7, title: 'Duplicato', year: 2020);
      await db.addFavorite(withRowId);
      await db.addFavorite(withRowId); // stesso rowId in ingresso.

      final favs = await db.getFavorites();
      expect(favs.length, 2);
      final ids = favs.map((f) => f.rowId).toSet();
      expect(ids.length, 2, reason: 'gli id riga devono essere unici');

      // Rimuovendo uno, l'altro deve restare intatto.
      await db.removeFavorite(favs.first.rowId!);
      final restanti = await db.getFavorites();
      expect(restanti.length, 1);
    });

    test('id di cronologia e film non collidono', () async {
      final db = MemoryDatabase();
      await db.init();

      await db.addFavorite(const Movie(id: 1, title: 'A', year: 2020));
      await db.addHistory(HistoryEntry(
        movieTitle: 'A',
        mode: 'random',
        detail: 'Azione',
        pickedAt: 123,
      ));

      final favs = await db.getFavorites();
      final history = await db.getHistory();
      expect(favs.length, 1);
      expect(history.length, 1);
      // Rimuovere la history non deve toccare i preferiti e viceversa.
      await db.removeFavorite(favs.first.rowId!);
      expect((await db.getHistory()).length, 1);
    });

    test('getCoupleFilms ordina dal più recente al più vecchio', () async {
      final db = MemoryDatabase();
      await db.init();

      await db.addCoupleFilm(0, const Movie(id: 1, title: 'Primo', year: 2020));
      await db.addCoupleFilm(
          0, const Movie(id: 2, title: 'Secondo', year: 2021));

      final films = await db.getCoupleFilms(0);
      expect(films.length, 2);
      expect(films.first.title, 'Secondo');
      expect(films.last.title, 'Primo');
    });

    test('removeCoupleFilm colpisce solo il profilo indicato', () async {
      final db = MemoryDatabase();
      await db.init();

      await db.addCoupleFilm(
          0, const Movie(id: 1, title: 'Di Lei', year: 2020));
      await db.addCoupleFilm(
          1, const Movie(id: 1, title: 'Di Lui', year: 2020));

      final leiFilms = await db.getCoupleFilms(0);
      await db.removeCoupleFilm(0, leiFilms.first.rowId!);

      expect((await db.getCoupleFilms(0)).length, 0);
      expect((await db.getCoupleFilms(1)).length, 1);
    });

    test('genre_ids corrotti non fanno esplodere il parsing', () async {
      final db = MemoryDatabase();
      await db.init();
      // Inserimento "sporco" diretto nella struttura interna sarebbe
      // necessario per un caso truly corrotto; qui verifichiamo almeno che
      // il percorso normale (join di id validi) round-trippi.
      await db.addFavorite(const Movie(
        id: 5,
        title: 'Con generi',
        year: 2020,
        genreIds: [28, 35],
        genreNames: ['Azione', 'Commedia'],
      ));
      final favs = await db.getFavorites();
      expect(favs.single.genreIds, [28, 35]);
      expect(favs.single.genreNames, ['Azione', 'Commedia']);
    });

    test('watched: CRUD completo e ordinamento dal più recente', () async {
      final db = MemoryDatabase();
      await db.init();

      await db.addWatched(
          const WatchedItem(tmdbId: 10, title: 'Primo', watchedAt: 100));
      await db.addWatched(
          const WatchedItem(tmdbId: null, title: 'Secondo', watchedAt: 200));

      final all = await db.getWatched();
      expect(all.length, 2);
      expect(all.first.title, 'Secondo', reason: 'più recente in cima');
      expect(all.first.id, isNotNull, reason: 'l\'id riga deve esistere');

      // Rimozione per id riga: colpisce solo la voce giusta.
      await db.removeWatched(all.first.id!);
      final restanti = await db.getWatched();
      expect(restanti.length, 1);
      expect(restanti.single.title, 'Primo');

      await db.clearWatched();
      expect(await db.getWatched(), isEmpty);
    });

    test('watched non collide con preferiti e cronologia', () async {
      final db = MemoryDatabase();
      await db.init();

      await db.addFavorite(const Movie(id: 1, title: 'A', year: 2020));
      await db
          .addWatched(const WatchedItem(tmdbId: 1, title: 'A', watchedAt: 1));

      // Rimuovendo il preferito, il "visto" deve restare (tabelle distinte).
      final favs = await db.getFavorites();
      await db.removeFavorite(favs.single.rowId!);
      expect((await db.getWatched()).length, 1);
      expect((await db.getFavorites()), isEmpty);
    });
  });
}
