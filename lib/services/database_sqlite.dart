import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/history_entry.dart';
import '../models/movie.dart';
import '../models/saved_filter.dart';
import '../models/watched_item.dart';
import 'database.dart';

/// Implementazione SQLite (piattaforme native: Android, iOS, macOS, Windows, Linux).
class SqliteDatabase implements AppDatabase {
  static const String _dbName = 'film_picker.db';

  /// Versione schema. Versionamento con `onUpgrade` per migrazioni future
  /// senza perdere i dati utente.
  ///   v1: schema iniziale (settings, couple_profiles, couple_films,
  ///       favorites, history) + profili Lei/Lui di default.
  ///   v2: indici sulle colonne più usate nelle query (profile_id,
  ///       picked_at, created_at). Nessuna modifica ai dati.
  ///   v3: tabella `watched` (film già visti). Nessuna modifica ai dati
  ///       esistenti: i database v1/v2 semplicemente perdono la tabella.
  ///   v4: tabella `movie_cache` (cache-aside delle risposte dei servizi
  ///       film: ricerca e dettagli). Nessuna modifica ai dati esistenti.
  ///   v5: tabelle `saved_filters` (filtri salvati della Modalità 1) e
  ///       `watchlist` (lista "da vedere"). Nessuna modifica ai dati
  ///       esistenti.
  ///   v6: colonne `pick_from_favorites` / `pick_from_watchlist` in
  ///       `saved_filters` (checkbox "sorgente" dell'estrazione dalle
  ///       liste). ALTER TABLE non distruttivo: i filtri esistenti restano.
  ///   v7: tabella `movies` (snapshot dei dati TMDB: preferiti, da vedere,
  ///       visti e cronologia puntano ai film per tmdb_id); colonna
  ///       `tmdb_id` in `history` (upsert + join con lo snapshot); colonna
  ///       `results_count` in `saved_filters` ("Quanti film mostrare").
  ///       Migrazioni non distruttive: i dati esistenti restano validi.
  static const int _version = 8;

  Database? _db;

  @override
  String get name => 'SQLite';

  @override
  Future<void> init() async {
    if (_db != null) return;
    // Su Windows/Linux il pacchetto sqflite non ha implementazione: si usa
    // sqflite_common_ffi (la libreria sqlite3 nativa arriva dai native
    // assets del pacchetto sqlite3, già cablati nella build). Android, iOS
    // e macOS usano sqflite standard.
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    // Windows: directory di SUPPORTO dell'app (percorso fisso e
    // persistente); altrove la documents directory, come prima.
    final dir = Platform.isWindows
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    // Primo avvio su macchina pulita: la cartella del database potrebbe non
    // esistere ancora. getApplicationSupportDirectory/Documents la crea già
    // (path_provider_windows: Directory.create(recursive: true)), ma lo
    // rendiamo esplicito e cross-platform così l'app non dipende dal
    // comportamento del plugin: se la cartella manca viene creata, e se la
    // creazione fallisce (permessi) l'errore è immediato e localizzato.
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final path = p.join(dir.path, _dbName);
    _db = await openDatabase(
      path,
      version: _version,
      onConfigure: (db) async {
        // Foreign keys attive anche se per ora non ci sono vincoli FK:
        // comportamento coerente tra piattaforme e futuro-proof.
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE couple_profiles (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE couple_films (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            profile_id INTEGER NOT NULL,
            tmdb_id INTEGER,
            title TEXT NOT NULL,
            year INTEGER NOT NULL,
            duration_minutes INTEGER,
            rating REAL NOT NULL,
            genre_ids TEXT NOT NULL,
            genre_names TEXT NOT NULL,
            overview TEXT,
            poster_path TEXT,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE favorites (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tmdb_id INTEGER,
            title TEXT NOT NULL,
            year INTEGER NOT NULL,
            duration_minutes INTEGER,
            rating REAL NOT NULL,
            genre_ids TEXT NOT NULL,
            genre_names TEXT NOT NULL,
            overview TEXT,
            poster_path TEXT,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            movie_title TEXT NOT NULL,
            mode TEXT NOT NULL,
            detail TEXT,
            picked_at INTEGER NOT NULL,
            tmdb_id INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE watched (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tmdb_id INTEGER,
            title TEXT NOT NULL,
            watched_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE movie_cache (
            key TEXT PRIMARY KEY,
            movie_map TEXT NOT NULL,
            fetched_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE saved_filters (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            genre_ids TEXT NOT NULL,
            runtime_min INTEGER,
            runtime_max INTEGER,
            year_from INTEGER,
            year_to INTEGER,
            min_rating REAL NOT NULL,
            include_watched INTEGER NOT NULL,
            pick_from_favorites INTEGER NOT NULL DEFAULT 0,
            pick_from_watchlist INTEGER NOT NULL DEFAULT 0,
            results_count INTEGER NOT NULL DEFAULT 1,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE watchlist (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tmdb_id INTEGER,
            title TEXT NOT NULL,
            year INTEGER NOT NULL,
            duration_minutes INTEGER,
            rating REAL NOT NULL,
            genre_ids TEXT NOT NULL,
            genre_names TEXT NOT NULL,
            overview TEXT,
            poster_path TEXT,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE movies (
            tmdb_id INTEGER PRIMARY KEY,
            title TEXT NOT NULL,
            original_title TEXT,
            year INTEGER NOT NULL,
            duration_minutes INTEGER,
            rating REAL NOT NULL,
            genre_ids TEXT NOT NULL,
            genre_names TEXT NOT NULL,
            overview TEXT,
            poster_path TEXT,
            release_date TEXT,
            fetched_at INTEGER NOT NULL
          )
        ''');
        await _createIndexes(db);
        // Profili di default: Lei / Lui
        await db.insert('couple_profiles', {'id': 0, 'name': 'Lei'});
        await db.insert('couple_profiles', {'id': 1, 'name': 'Lui'});
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // Migrazioni incrementali: ogni passo porta lo schema da
        // oldVersion a newVersion senza toccare i dati utente.
        if (oldVersion < 2) {
          await _createIndexes(db);
        }
        if (oldVersion < 3) {
          await db.execute('''
            CREATE TABLE watched (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              tmdb_id INTEGER,
              title TEXT NOT NULL,
              watched_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 4) {
          // Migrazione non distruttiva: aggiunge solo la tabella cache.
          await db.execute('''
            CREATE TABLE movie_cache (
              key TEXT PRIMARY KEY,
              movie_map TEXT NOT NULL,
              fetched_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 5) {
          // Migrazione non distruttiva: filtri salvati + lista "da vedere".
          await db.execute('''
            CREATE TABLE saved_filters (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              genre_ids TEXT NOT NULL,
              runtime_min INTEGER,
              runtime_max INTEGER,
              year_from INTEGER,
              year_to INTEGER,
              min_rating REAL NOT NULL,
              include_watched INTEGER NOT NULL,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE watchlist (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              tmdb_id INTEGER,
              title TEXT NOT NULL,
              year INTEGER NOT NULL,
              duration_minutes INTEGER,
              rating REAL NOT NULL,
              genre_ids TEXT NOT NULL,
              genre_names TEXT NOT NULL,
              overview TEXT,
              poster_path TEXT,
              created_at INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 6) {
          // Checkbox "sorgente" dell'estrazione dalle liste: due colonne
          // nuove in saved_filters. ALTER TABLE è non distruttivo: i filtri
          // salvati dalle versioni precedenti restano validi e le colonne
          // nuove valgono 0 (comportamento di prima).
          await db.execute('ALTER TABLE saved_filters '
              'ADD COLUMN pick_from_favorites INTEGER NOT NULL DEFAULT 0');
          await db.execute('ALTER TABLE saved_filters '
              'ADD COLUMN pick_from_watchlist INTEGER NOT NULL DEFAULT 0');
        }
        if (oldVersion < 7) {
          // Snapshot dei dati TMDB (P7): le liste (preferiti/da vedere/visti)
          // e la cronologia puntano ai film per tmdb_id; il runtime — che i
          // risultati di discover non includono — viene recuperato una sola
          // volta via /movie/{id} quando il film entra in una lista.
          await db.execute('''
            CREATE TABLE movies (
              tmdb_id INTEGER PRIMARY KEY,
              title TEXT NOT NULL,
              original_title TEXT,
              year INTEGER NOT NULL,
              duration_minutes INTEGER,
              rating REAL NOT NULL,
              genre_ids TEXT NOT NULL,
              genre_names TEXT NOT NULL,
              overview TEXT,
              poster_path TEXT,
              release_date TEXT,
              fetched_at INTEGER NOT NULL
            )
          ''');
          await db.execute('ALTER TABLE history ADD COLUMN tmdb_id INTEGER');
          await db.execute('ALTER TABLE saved_filters '
              'ADD COLUMN results_count INTEGER NOT NULL DEFAULT 1');
        }
        if (oldVersion < 8) {
          // Rimozione della funzione "veto" settimanale delle liste couple:
          // lo stato (chiavi settings 'couples_veto_<id>') viene cancellato;
          // nessun altro dato utente viene toccato.
          await db
              .execute("DELETE FROM settings WHERE key LIKE 'couples_veto_%'");
        }
      },
    );
  }

  static Future<void> _createIndexes(Database db) async {
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_couple_films_profile ON couple_films(profile_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_favorites_created ON favorites(created_at)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_history_picked ON history(picked_at)');
  }

  @override
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) {
      await db.close();
    }
  }

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('Database non inizializzato: chiama init() prima');
    }
    return db;
  }

  @override
  Future<String?> getSetting(String key) async {
    await init();
    final rows =
        await _database.query('settings', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  @override
  Future<void> setSetting(String key, String value) async {
    await init();
    await _database.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getCoupleProfiles() async {
    await init();
    final rows = await _database.query('couple_profiles', orderBy: 'id ASC');
    return rows;
  }

  @override
  Future<void> saveCoupleProfile(int id, String name) async {
    await init();
    await _database.insert(
      'couple_profiles',
      {'id': id, 'name': name},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Movie _movieFromRow(Map<String, dynamic> row) {
    final genreIdsRaw = (row['genre_ids'] as String?) ?? '';
    final genreNamesRaw = (row['genre_names'] as String?) ?? '';
    return Movie(
      id: row['tmdb_id'] as int?,
      rowId: row['id'] as int?,
      title: row['title'] as String,
      year: row['year'] as int? ?? 0,
      durationMinutes: row['duration_minutes'] as int?,
      rating: (row['rating'] as num?)?.toDouble() ?? 0.0,
      genreIds: genreIdsRaw.isEmpty
          ? const []
          : genreIdsRaw.split(',').map(int.tryParse).whereType<int>().toList(),
      genreNames: genreNamesRaw.isEmpty
          ? const []
          : genreNamesRaw.split('|').where((s) => s.isNotEmpty).toList(),
      overview: row['overview'] as String?,
      posterPath: row['poster_path'] as String?,
      // Colonne presenti solo nello snapshot `movies`; nelle tabelle liste
      // la riga non le contiene e valgono null.
      originalTitle: row['original_title'] as String?,
      releaseDate: row['release_date'] as String?,
    );
  }

  @override
  Future<List<Movie>> getCoupleFilms(int profileId) async {
    await init();
    final rows = await _database.query(
      'couple_films',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
    return rows.map(_movieFromRow).toList();
  }

  Future<void> _addMovieToTable(
      String table, int? profileId, Movie movie) async {
    final map = movie.toMap();
    map['created_at'] = DateTime.now().millisecondsSinceEpoch;
    if (profileId != null) map['profile_id'] = profileId;
    map.remove('id');
    map.remove('tmdb_id');
    map['tmdb_id'] = movie.id;
    await _database.insert(table, map);
  }

  @override
  Future<void> addCoupleFilm(int profileId, Movie movie) async {
    await init();
    await _addMovieToTable('couple_films', profileId, movie);
  }

  @override
  Future<void> removeCoupleFilm(int profileId, int rowId) async {
    await init();
    await _database.delete(
      'couple_films',
      where: 'id = ? AND profile_id = ?',
      whereArgs: [rowId, profileId],
    );
  }

  @override
  Future<void> clearCoupleFilms(int profileId) async {
    await init();
    await _database.delete('couple_films',
        where: 'profile_id = ?', whereArgs: [profileId]);
  }

  /// Stesso film? Per tmdb_id se presente in entrambi; altrimenti per titolo
  /// (i film mock/di prova possono non avere id).
  static bool _sameMovieRow(Map<String, dynamic> row, Movie movie) {
    final rowTmdbId = row['tmdb_id'] as int?;
    if (movie.id != null && rowTmdbId != null) return rowTmdbId == movie.id;
    return (row['title'] as String?) == movie.title;
  }

  @override
  Future<void> addCoupleMovieToBoth(Movie movie) async {
    await init();
    final db = _database;
    // Unica transazione: o il film finisce in tutte le liste couple (dove
    // manca), o in nessuna.
    await db.transaction((txn) async {
      final profileRows = await txn.query('couple_profiles', columns: ['id']);
      // Tabella profili vuota (i default Lei/Lui non sono persistiti): si
      // usa la coppia 0/1, coerente con CouplesController.loadProfiles.
      final profileIds = profileRows.isEmpty
          ? const [0, 1]
          : profileRows.map((r) => r['id'] as int).toList();
      for (final profileId in profileIds) {
        final existing = await txn.query(
          'couple_films',
          where: 'profile_id = ?',
          whereArgs: [profileId],
        );
        // Dedup per profilo: se la lista lo contiene già, si salta.
        if (existing.any((r) => _sameMovieRow(r, movie))) continue;
        final map = movie.toMap();
        map['created_at'] = DateTime.now().millisecondsSinceEpoch;
        map['profile_id'] = profileId;
        map.remove('id');
        map.remove('tmdb_id');
        map['tmdb_id'] = movie.id;
        await txn.insert('couple_films', map);
      }
    });
  }

  @override
  Future<void> removeCoupleMovieFromBoth(
      {int? tmdbId, required String title}) async {
    await init();
    final db = _database;
    await db.transaction((txn) async {
      if (tmdbId != null) {
        // Righe con lo stesso tmdb_id, più eventuali righe senza id ma con
        // lo stesso titolo (stesso film aggiunto senza tmdb_id).
        await txn.delete(
          'couple_films',
          where: 'tmdb_id = ? OR (tmdb_id IS NULL AND title = ?)',
          whereArgs: [tmdbId, title],
        );
      } else {
        await txn
            .delete('couple_films', where: 'title = ?', whereArgs: [title]);
      }
    });
  }

  @override
  Future<void> clearCoupleFilmsAll() async {
    await init();
    await _database.delete('couple_films');
  }

  @override
  Future<List<Movie>> getFavorites() async {
    await init();
    final rows = await _database.query('favorites', orderBy: 'created_at DESC');
    return rows.map(_movieFromRow).toList();
  }

  @override
  Future<void> addFavorite(Movie movie) async {
    await init();
    await _addMovieToTable('favorites', null, movie);
  }

  @override
  Future<void> removeFavorite(int rowId) async {
    await init();
    await _database.delete('favorites', where: 'id = ?', whereArgs: [rowId]);
  }

  @override
  Future<void> clearFavorites() async {
    await init();
    await _database.delete('favorites');
  }

  // --- Lista "da vedere" (sorgente del filtro automatico) ---

  @override
  Future<List<Movie>> getWatchlist() async {
    await init();
    final rows = await _database.query('watchlist', orderBy: 'created_at DESC');
    return rows.map(_movieFromRow).toList();
  }

  @override
  Future<void> addWatchlistMovie(Movie movie) async {
    await init();
    await _addMovieToTable('watchlist', null, movie);
  }

  @override
  Future<void> removeWatchlistMovie(int rowId) async {
    await init();
    await _database.delete('watchlist', where: 'id = ?', whereArgs: [rowId]);
  }

  // --- Filtri salvati (Modalità 1) ---

  @override
  Future<List<SavedFilter>> getSavedFilters() async {
    await init();
    final rows =
        await _database.query('saved_filters', orderBy: 'created_at ASC');
    return rows.map(SavedFilter.fromMap).toList();
  }

  @override
  Future<void> addSavedFilter(SavedFilter filter) async {
    await init();
    final map = filter.toMap();
    map.remove('id');
    await _database.insert('saved_filters', map);
  }

  @override
  Future<void> renameSavedFilter(int id, String name) async {
    await init();
    await _database.update('saved_filters', {'name': name},
        where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> deleteSavedFilter(int id) async {
    await init();
    await _database.delete('saved_filters', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<List<WatchedItem>> getWatched() async {
    await init();
    final rows = await _database.query('watched', orderBy: 'watched_at DESC');
    return rows.map(WatchedItem.fromMap).toList();
  }

  @override
  Future<void> addWatched(WatchedItem item) async {
    await init();
    // Dedup a livello DB: lo stesso film non finisce due volte in "visti"
    // (match per tmdb_id oppure per titolo, come nella UI). Nessuna modifica
    // allo schema: i dati esistenti restano validi.
    final existing = item.tmdbId != null
        ? await _database.query(
            'watched',
            where: 'tmdb_id = ? OR title = ?',
            whereArgs: [item.tmdbId, item.title],
            limit: 1,
          )
        : await _database.query(
            'watched',
            where: 'title = ?',
            whereArgs: [item.title],
            limit: 1,
          );
    if (existing.isNotEmpty) return;
    final map = item.toMap();
    map.remove('id');
    await _database.insert('watched', map);
  }

  @override
  Future<void> removeWatched(int rowId) async {
    await init();
    await _database.delete('watched', where: 'id = ?', whereArgs: [rowId]);
  }

  @override
  Future<void> clearWatched() async {
    await init();
    await _database.delete('watched');
  }

  @override
  Future<List<HistoryEntry>> getHistory({int limit = 60}) async {
    await init();
    final rows = await _database.query(
      'history',
      orderBy: 'picked_at DESC',
      limit: limit,
    );
    return rows.map((r) => HistoryEntry.fromMap(r)).toList();
  }

  @override
  Future<void> addHistory(HistoryEntry entry) async {
    await init();
    final tmdbId = entry.tmdbId;
    if (tmdbId != null) {
      // Upsert: se il film è già in cronologia aggiorna la data (rimuovendo
      // la riga vecchia) invece di duplicarla.
      await _database
          .delete('history', where: 'tmdb_id = ?', whereArgs: [tmdbId]);
    }
    final map = entry.toMap();
    map.remove('id');
    await _database.insert('history', map);
  }

  @override
  Future<void> trimHistory({int keep = 5}) async {
    await init();
    // Mantiene solo le `keep` scelte più recenti (a parità di timestamp
    // vince l'inserimento più recente, id più alto).
    await _database.execute(
      'DELETE FROM history WHERE id NOT IN '
      '(SELECT id FROM history ORDER BY picked_at DESC, id DESC LIMIT ?)',
      [keep],
    );
  }

  @override
  Future<void> clearHistory() async {
    await init();
    await _database.delete('history');
  }

  // --- Snapshot dei dati TMDB (tabella `movies`, v7) ---

  @override
  Future<void> saveMovieSnapshot(Movie movie, {int? runtimeMinutes}) async {
    await init();
    final tmdbId = movie.id;
    if (tmdbId == null || tmdbId < 0) return; // mock: niente snapshot
    final prevRows = await _database.query('movies',
        where: 'tmdb_id = ?', whereArgs: [tmdbId], limit: 1);
    final prev = prevRows.isEmpty ? null : prevRows.first;
    final map = movie.toMap();
    // Campi che possono mancare (discover non ha runtime, ecc.): il valore
    // nuovo vince, altrimenti si tiene quello già in snapshot.
    map['duration_minutes'] = runtimeMinutes ??
        (prev?['duration_minutes'] as int?) ??
        movie.durationMinutes;
    map['original_title'] = movie.originalTitle ?? prev?['original_title'];
    map['release_date'] = movie.releaseDate ?? prev?['release_date'];
    map['rating'] = movie.rating > 0
        ? movie.rating
        : ((prev?['rating'] as num?)?.toDouble() ?? 0);
    map['fetched_at'] = DateTime.now().millisecondsSinceEpoch;
    await _database.insert('movies', map,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Movie?> getMovieSnapshot(int tmdbId) async {
    await init();
    final rows = await _database.query('movies',
        where: 'tmdb_id = ?', whereArgs: [tmdbId], limit: 1);
    if (rows.isEmpty) return null;
    return _movieFromRow(rows.first);
  }

  @override
  Future<void> updateMovieRuntime(int tmdbId, int runtimeMinutes) async {
    await init();
    // Il runtime arriva in un secondo momento (dettagli film): allinea le
    // righe delle liste (preferiti, da vedere, coppie) così il filtro
    // automatico lo vede davvero.
    for (final table in const ['favorites', 'watchlist', 'couple_films']) {
      await _database.update(table, {'duration_minutes': runtimeMinutes},
          where: 'tmdb_id = ?', whereArgs: [tmdbId]);
    }
  }

  // --- Cache film (cache-aside, P4-1) ---
  // La cache è persistente; la scadenza (TTL) è facoltativa e la decide il
  // chiamante: discover/search 24h, generi 7 giorni (P7). Senza `maxAge`
  // le voci non scadono (comportamento storico).

  @override
  Future<List<Movie>?> getCachedMovies(String key, {Duration? maxAge}) async {
    await init();
    final where = StringBuffer('key = ?');
    final args = <Object>[key];
    if (maxAge != null) {
      where.write(' AND fetched_at > ?');
      args.add(DateTime.now().subtract(maxAge).millisecondsSinceEpoch);
    }
    final rows = await _database.query('movie_cache',
        where: where.toString(), whereArgs: args, limit: 1);
    if (rows.isEmpty) return null;
    final raw = rows.first['movie_map'] as String?;
    if (raw == null) return null;
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map<String, dynamic>>().map(Movie.fromMap).toList();
    } catch (_) {
      // Dati in cache corrotti (es. scrittura interrotta o schema diverso):
      // li consideriamo un miss e rimuoviamo la voce, così la chiamata
      // successiva riscrive un entry fresco.
      await _database.delete('movie_cache', where: 'key = ?', whereArgs: [key]);
      return null;
    }
  }

  @override
  Future<void> cacheMovies(String key, List<Movie> movies) async {
    await init();
    await _database.insert(
      'movie_cache',
      {
        'key': key,
        'movie_map': jsonEncode(movies.map((m) => m.toMap()).toList()),
        'fetched_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<String?> getCachedRaw(String key, {Duration? maxAge}) async {
    await init();
    final where = StringBuffer('key = ?');
    final args = <Object>[key];
    if (maxAge != null) {
      where.write(' AND fetched_at > ?');
      args.add(DateTime.now().subtract(maxAge).millisecondsSinceEpoch);
    }
    final rows = await _database.query('movie_cache',
        where: where.toString(), whereArgs: args, limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['movie_map'] as String?;
  }

  @override
  Future<void> cacheRaw(String key, String value) async {
    await init();
    await _database.insert(
      'movie_cache',
      {
        'key': key,
        'movie_map': value,
        'fetched_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> clearMovieCache() async {
    await init();
    await _database.delete('movie_cache');
  }
}

/// Crea l'implementazione SQLite. Usato da [database_factory.dart].
AppDatabase createDatabase() => SqliteDatabase();
