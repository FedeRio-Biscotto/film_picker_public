# Film Picker

> **Versione in italiano:** [README.md](README.md)

Flutter app to decide **what movie to watch**: it pulls candidates from [TMDB](https://www.themoviedb.org/)
with filters, saved lists and picking modes for one person, a couple or a group of friends.

## Features

### Mode 1 — Solo (random pick)
- **TMDB Discover** with filters: genre(s) (OR), year, runtime, minimum rating.
- **"How many movies to show"** (1–10, default 1): more movies on showcase, each with its own
  actions; if there are fewer than N candidates, the app warns ("Found only X movies with these filters").
- **Picking from saved lists**: two checkboxes ("Choose from favorites" / "Choose from
  watchlist") draw at random from the local lists, with filters applied without API calls.
  No movie proposed twice in a row.
- **Automatic "From my list" filter**: computed from local data (union of favorites +
  watchlist, deduplicated) when there are at least 3 movies; generates typical genre/runtime/year.
- **"Reroll" without new TMDB calls**: discover results (20 movies) stay in an in-memory
  pool; the pool refills only when it is exhausted (random pages 1..500) or when the
  filters change.
- **Movie actions**: favorites and "watchlist" are toggles (tap again to remove), "watched"
  separate. Marking a movie as watched immediately removes it from the "watchlist" and adds
  it to "Watched", with updated counters. Icon state is read from the database/provider: no
  intrusive confirmation (SnackBar) on actions, only on errors.
- **Automatic history**: every drawn movie ends up in the history (last 5, upsert by
  tmdb_id: if the movie comes back, the date is updated instead of duplicating it). Entries
  are clickable and open the movie's detail screen.

### Mode 2 — Movie night with friends
Each participant proposes a genre or a movie; you vote and the ranking is drawn up. In case of
a tie at first place, a tiebreak draw decides the winner. The winner can be a movie (with
favorites/"watchlist"/watched actions and a clickable detail card) or a genre (with "Go draw a
movie", opening random mode with that genre preselected).

### Mode 3 — Couple
"Her"/"His"/"Both" lists with drawing ("Reroll"); the drawn movie can be added to the
"watchlist" (like in random mode). Couple-mode draws do not feed the history. Adding a movie
counts for **both** lists (atomic operation,
no duplicates), and removing it deletes it for both. The "Tonight it's …'s turn" banner is
tied to the active selection.

### Cross-cutting
- Favorites, "watchlist", watched movies and saved filters persist (SQLite).
- **Saved filters**: name + all parameters (genres, runtime, years, rating, include watched,
  list sources, movie count).
- **Movie snapshot**: on first addition to a list, the movie is enriched with the runtime
  (via `/movie/{id}`, once only) and saved in the `movies` table; the lists are shown
  without TMDB calls.
- **Search and filters in lists**: search bar by title (real time, local data only) and
  filters button with bottom sheet — sorting (A-Z/Z-A/rating), genre (multiple
  choice) and watched/unwatched, combinable with each other; active-filters indicator and "Reset".
- Light/dark/system themes, TMDB API key in secure storage.
- **Guided tutorial**: 8-step in-app spotlight tour on first launch (re-runnable or
  disableable from Settings → Tutorial).
- Local cache (see below).

## Cache and TMDB API usage

`CachedMovieService` (cache-aside on DB, explicit TTLs):

| Data | Key | TTL |
|---|---|---|
| Genres | `genres:v1` | 7 days |
| Title search | `search:$query` | 24 hours |
| Discover (per filter combination) | `discover:$generi:$anni:$durata:$voto:$limit:$pagina` | 24 hours |
| Movie details | `details:$id` | no limit (needed for the snapshot runtime) |

`TmdbClient` (fallback) also has an in-memory cache (30 min) with **raw bytes** and
explicit charset headers (no latin1 re-encodings on titles with non-ASCII characters),
retry with backoff on 429/5xx/timeout and the API key masked in error messages.
Posters use `cached_network_image` (disk cache).

## Architecture

```
lib/
├── main.dart                 startup: DB → AppController → runApp
├── app.dart                  MultiProvider (App, Random, Couples, Friends) + MaterialApp
├── models/                   Movie, Genre, MovieDetail, SavedFilter, HistoryEntry, WatchedItem…
├── services/
│   ├── tmdb_client.dart      TMDB REST client (discover/search/details/genres)
│   ├── mock_service.dart     28 demo movies for dev/test without API key
│   ├── movie_service.dart    MovieService interface + createMovieService factory
│   ├── cached_movie_service.dart  cache-aside on DB (TTL 24h/7d)
│   ├── database.dart         AppDatabase interface
│   ├── database_sqlite.dart  SQLite implementation (sqflite; ffi on Windows/Linux)
│   ├── database_memory.dart  in-memory implementation (web/test)
│   ├── database_factory.dart conditional export: native→sqlite, web→memory
│   ├── filter_stats_service.dart automatic filter computation (pure, testable)
│   └── secure_storage.dart   API key
├── controllers/              AppController, RandomController, CouplesController,
│                             FriendsController (ChangeNotifier + provider)
├── screens/                  RandomScreen, ListsScreen, CouplesScreen, FriendsScreen,
│                             HomeScreen, SettingsScreen, MovieDetailScreen, ApiKeyScreen,
│                             SearchScreen
├── tutorial/                 in-app guide (controller, spotlight overlay, steps, targets)
└── widgets/                  MovieCard, MovieListActions, WatchedActionButton, state views
                              (loading/empty/error), …
```

### Database (schema v8)

Local SQLite (`film_picker.db`; on Windows in `getApplicationSupportDirectory`).
Incremental non-destructive migrations (v2→v8; v8 only removes the veto state
of the couple lists, no other data). Tables:

| Table | Content |
|---|---|
| `settings` | key/value pairs (e.g. forceMock, theme) |
| `couple_profiles` / `couple_films` | profiles and movies of the couple mode |
| `favorites` / `watchlist` | favorites and "watchlist" (movie snapshot) |
| `watched` | watched movies (tmdb_id, title, date) |
| `history` | history: `movie_title`, `mode`, `detail`, `tmdb_id`, `picked_at` |
| `saved_filters` | saved filters, incl. `results_count` and source checkbox |
| `movies` | enriched snapshots (original title, release_date, runtime, …) |
| `movie_cache` | cached service responses (TTL applied on read) |

On **web** the DB is in memory (data does not persist); on **Android** normal sqflite;
on **Windows/Linux** `sqflite_common_ffi`.

## How to get the TMDB API key

The app works even without a key (local demo data), but for real movie data you need
a **free**, personal TMDB API key (everyone creates their own):

1. Create an account on [themoviedb.org](https://www.themoviedb.org/).
2. Go to **Settings → API** (direct link: <https://www.themoviedb.org/settings/api>).
3. Request an API key: type **Developer** (non-commercial use) and accept the terms.
4. Copy the v3 key (about 32 characters).
5. Paste it in the app: **Settings → Configure API key** (guided screen).
   The key is saved in the device's secure storage (keychain/DPAPI), never in
   clear text in the database.

On first launch without a key the app shows a guided screen to get and paste it
(you can continue in demo mode).

## TMDB attribution

![TMDB Logo](assets/tmbd_logo.svg)

> This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

The same attribution (official logo + text) is visible in the app's **Info / Credits**
screen: Settings → Info / Credits.

## Non-commercial use

Film Picker is a **free** app and is not for sale; the author does not authorize its sale.
TMDB API usage is for **non-commercial** purposes.

## License

The source code is published under the **PolyForm Noncommercial License 1.0.0**
([LICENSE](LICENSE)): free use for non-commercial purposes. **Selling and use in
paid products or services are not allowed** without the author's permission.

## Tests

```
flutter test        # 234 tests (unit + widget)
flutter analyze
dart format lib test
```

The tests use `MemoryDatabase` and fake services: no network calls, no API key.

## Installation

Film Picker is not on Google Play: install it from the release APK.

**With Obtainium (recommended, automatic updates):** install
[Obtainium](https://github.com/ImranR98/Obtainium/releases), tap **"+"**,
choose **"Add app from URL"**, paste
`https://github.com/FedeRio-Biscotto/Film_Picker_public`, select **Film
Picker**, choose the latest release and tap **Install**. Obtainium will then
offer updates automatically (auto-update can be enabled in its settings); app
data (favorites, lists, API key) is preserved across updates.

**Manually:** go to the
[Releases page](https://github.com/FedeRio-Biscotto/Film_Picker_public/releases),
download `film-picker-<version>.apk` (universal) from the latest release and
open it from the file manager. You will need to allow "install unknown apps"
for the app you open the file with; the wording varies by manufacturer.

## Running

```
git clone https://github.com/FedeRio-Biscotto/Film_Picker_public
cd Film_Picker_public
flutter pub get
flutter run                 # connected device/emulator
flutter run -d windows      # desktop (requires Visual Studio C++ workload)
```

The TMDB API key (free, v3 key) is entered from **Settings → TMDB API key**
(on first open the app shows the instructions). Without a key, demo mode is
available (`forceMock`, 28 movies).

### Android build

```
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The manifest includes `android.permission.INTERNET`. On the device, USB debugging
must be enabled for `adb install`.

To install an APK outside the Play Store (sideloading), enable **"Install unknown
apps"** for the app you use to open the file — usually the browser or the file
manager. The wording varies by manufacturer ("Unknown sources", "Install app from
external sources", …).

## Notes

- "Demo" movies have negative ids: they are not enriched nor cached as real ones.
- Mode 1's history keeps the last 5 drawn movies; draws from the other
  modes do not feed it (the dedicated lists remain available).

## Bugs and support

The **Windows, Linux and iOS** releases are in testing: they may contain issues that
have not been detected yet (the Android build is the most battle-tested one).

Found a bug or unexpected behaviour? Open an **issue** on the repository:
<https://github.com/FedeRio-Biscotto/Film_Picker_public/issues>

In the issue, include:

- your device and OS (e.g. Oppo ColorOS 14, Windows 11, Ubuntu 24.04);
- the app version (Settings → Info / Credits);
- the steps to reproduce.

No personal data is needed: issues use your GitHub account and require no email or
other contact details.
