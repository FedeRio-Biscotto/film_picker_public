# Film Picker

> **English version:** [ReadMeENversion.md](ReadMeENversion.md)

App Flutter per decidere **che film vedere**: estrae candidati da [TMDB](https://www.themoviedb.org/)
con filtri, liste salvate e modalità di scelta per una persona, una coppia o un gruppo di amici.

## Funzionalità

### Modalità 1 — Da soli (scelta random)
- **Discover TMDB** con filtri: genere/i (OR), anno, durata, voto minimo.
- **"Quanti film mostrare"** (1–10, default 1): più film in vetrina, ognuno con le proprie
  azioni; se i candidati sono meno di N, l'app avvisa ("Trovati solo X film con questi filtri").
- **Estrazione dalle liste salvate**: due checkbox ("Scegli dai preferiti" / "Scegli dai
  guarda più tardi") fanno estrarre a caso dalle liste locali, filtri applicati senza chiamate
  API. Nessun film riproposto due volte di fila.
- **Filtro automatico "Dalla mia lista"**: calcolato dai dati locali (unione di preferiti +
  da vedere, deduplicato) quando ci sono almeno 3 film; genera genere/durata/anno tipici.
- **"Rigira" senza nuove chiamate TMDB**: i risultati di una discover (20 film) restano in un
  pool in memoria; il pool si completa solo quando è esaurito (pagine casuali 1..500) o se
  cambiano i filtri.
- **Azioni sui film**: preferiti e "da vedere" sono toggle (ricliccare rimuove), "già visto"
  separato. Segnando un film come visto esce subito da "Da vedere" ed entra in "Visti", con
  contatori aggiornati. Lo stato delle icone viene letto dal database/provider: nessuna
  conferma inopportuna (SnackBar) sulle azioni, solo sugli errori.
- **Cronologia automatica**: ogni film estratto finisce nella cronologia (ultimi 5, upsert per
  tmdb_id: se il film ritorna, si aggiorna la data invece di duplicarlo). Le voci sono
  cliccabili e aprono la scheda del film.

### Modalità 2 — Serata tra amici
Ogni partecipante propone un genere o un film; si vota e si stila la classifica. In caso di
parità al primo posto, sorteggio (tiebreak) per decidere il vincitore. Il vincitore può essere
un film (con azioni preferiti/"da vedere"/già visto e scheda cliccabile) o un genere (con
"Vai a estrarre un film", che apre la modalità random con quel genere pre-selezionato).

### Modalità 3 — In coppia
Liste "Lei"/"Lui"/"Entrambi" con estrazione ("Rigira"); il film estratto si può aggiungere
a "Da vedere" (come nella modalità random). Le estrazioni della modalità coppie non alimentano
la cronologia. L'aggiunta di un film vale per **entrambe** le liste (operazione
atomica, senza duplicati), e la rimozione lo elimina per entrambi. Il banner "Stasera tocca
a…" è legato alla selezione attiva.

### Trasversali
- Preferiti, "da vedere", visti e filtri salvati persistenti (SQLite).
- **Filtri salvati**: nome + tutti i parametri (generi, durata, anni, voto, includi visti,
  sorgenti liste, conteggio film).
- **Snapshot film**: alla prima aggiunta a una lista, il film viene arricchito con il runtime
  (via `/movie/{id}`, una sola volta) e salvato nella tabella `movies`; le liste si mostrano
  senza chiamate TMDB.
- **Ricerca e filtri nelle liste**: barra di ricerca per titolo (tempo reale, solo dati
  locali) e pulsante filtri con bottom sheet — ordinamento (A-Z/Z-A/voto), genere (scelta
  multipla) e visti/non visti, combinabili tra loro; indicatore filtri attivi e "Reimposta".
- Temi chiaro/scuro/sistema, chiave API TMDB in secure storage.
- **Tutorial guidato**: guida in-app a spot di 8 passi al primo avvio (riavviabile o
  disattivabile da Impostazioni → Tutorial).
- Cache locale (vedi sotto).

## Cache e uso dell'API TMDB

`CachedMovieService` (cache-aside su DB, TTL espliciti):

| Dato | Chiave | TTL |
|---|---|---|
| Generi | `genres:v1` | 7 giorni |
| Ricerca per titolo | `search:$query` | 24 ore |
| Discover (per combinazione di filtri) | `discover:$generi:$anni:$durata:$voto:$limit:$pagina` | 24 ore |
| Dettagli film | `details:$id` | nessun limite (servono al runtime dello snapshot) |

`TmdbClient` (retrostante) ha inoltre una cache in memoria (30 min) con **bytes grezzi** e
header charset esplicito (niente ricodifiche latin1 sui titoli con caratteri extra-ASCII),
retry con backoff su 429/5xx/timeout e chiave API mascherata nei messaggi d'errore.
I poster usano `cached_network_image` (cache su disco).

## Architettura

```
lib/
├── main.dart                 avvio: DB → AppController → runApp
├── app.dart                  MultiProvider (App, Random, Couples, Friends) + MaterialApp
├── models/                   Movie, Genre, MovieDetail, SavedFilter, HistoryEntry, WatchedItem…
├── services/
│   ├── tmdb_client.dart      client REST TMDB (discover/search/details/genres)
│   ├── mock_service.dart     28 film demo per dev/test senza API key
│   ├── movie_service.dart    interfaccia MovieService + factory createMovieService
│   ├── cached_movie_service.dart  cache-aside su DB (TTL 24h/7gg)
│   ├── database.dart         interfaccia AppDatabase
│   ├── database_sqlite.dart  implementazione SQLite (sqflite; ffi su Windows/Linux)
│   ├── database_memory.dart  implementazione in memoria (web/test)
│   ├── database_factory.dart export-condizionale: nativo→sqlite, web→memoria
│   ├── filter_stats_service.dart  calcolo filtro automatico (puro, testabile)
│   └── secure_storage.dart   chiave API
├── controllers/              AppController, RandomController, CouplesController,
│                             FriendsController (ChangeNotifier + provider)
├── screens/                  RandomScreen, ListsScreen, CouplesScreen, FriendsScreen,
│                             HomeScreen, SettingsScreen, MovieDetailScreen, ApiKeyScreen,
│                             SearchScreen
├── tutorial/                 guida in-app (controller, overlay a spot, passi, bersagli)
└── widgets/                  MovieCard, MovieListActions, WatchedActionButton, state views
                              (loading/empty/error), …
```

### Database (schema v8)

SQLite locale (`film_picker.db`; su Windows in `getApplicationSupportDirectory`).
Migrazioni incrementali non distruttive (v2→v8; la v8 rimuove solo lo stato del veto
delle liste couple, nessun altro dato). Tabelle:

| Tabella | Contenuto |
|---|---|
| `settings` | coppie chiave/valore (es. forceMock, tema) |
| `couple_profiles` / `couple_films` | profili e film della modalità coppie |
| `favorites` / `watchlist` | preferiti e "da vedere" (snapshot del film) |
| `watched` | film visti (tmdb_id, titolo, data) |
| `history` | cronologia: `movie_title`, `mode`, `detail`, `tmdb_id`, `picked_at` |
| `saved_filters` | filtri salvati, incl. `results_count` e checkbox sorgente |
| `movies` | snapshot arricchiti (titolo originale, release_date, runtime, …) |
| `movie_cache` | cache risposte servizio (con TTL applicato in lettura) |

Su **web** il DB è in memoria (i dati non persistono); su **Android** sqflite normale;
su **Windows/Linux** `sqflite_common_ffi`.

## Come ottenere la API key TMDB

L'app funziona anche senza chiave (dati demo locali), ma per i dati reali dei film serve
una API key TMDB **gratuita**, personale (ognuno crea la propria):

1. Crea un account su [themoviedb.org](https://www.themoviedb.org/).
2. Vai su **Settings → API** (link diretto: <https://www.themoviedb.org/settings/api>).
3. Richiedi una API key: tipo **Developer** (uso non commerciale) e accetta i termini.
4. Copia la chiave v3 (circa 32 caratteri).
5. Incollala nell'app: **Impostazioni → Configura la chiave API** (schermata guidata).
   La chiave viene salvata nel secure storage del dispositivo (keychain/DPAPI), mai in
   chiaro nel database.

Al primo avvio senza chiave l'app mostra una schermata guidata per ottenerla e incollarla
(è possibile continuare in modalità demo).

## Attribuzione TMDB

![Logo TMDB](assets/tmbd_logo.svg)

> This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

*Questa applicazione usa TMDB e le API di TMDB, ma non è approvata, certificata o sostenuta da TMDB.*

La stessa attribuzione (logo ufficiale + testo) è visibile nella schermata **Info / Crediti**
dell'app: Impostazioni → Info / Crediti.

## Uso non commerciale

Film Picker è un'app **gratuita** e non è in vendita; l'autore non ne autorizza la vendita.
L'uso delle API TMDB è per scopi **non commerciali**.

## Licenza

Il codice sorgente è pubblicato con licenza **PolyForm Noncommercial License 1.0.0**
([LICENSE](LICENSE)): uso gratuito per scopi non commerciali. **Vendita e uso in prodotti
o servizi a pagamento non sono consentiti** senza permesso dell'autore.

## Test

```
flutter test        # 234 test (unit + widget)
flutter analyze
dart format lib test
```

I test usano `MemoryDatabase` e servizi fake: nessuna chiamata di rete, nessuna API key.

## Installazione

Film Picker non è su Google Play: si installa dal file APK della release.

### Con Obtainium (consigliato — aggiornamenti automatici)

1. Installa [Obtainium](https://github.com/ImranR98/Obtainium/releases) (APK o da F-Droid).
2. Apri Obtainium, tocca **"+"** in basso → **"Aggiungi app da URL"**.
3. Incolla: `https://github.com/FedeRio-Biscotto/Film_Picker_public`
4. Seleziona **Film Picker**, scegli l'ultima release e tocca **Installa**.
5. Da lì in poi Obtainium trova da solo le nuove versioni e propone
   l'aggiornamento (attivabile l'auto-update dalle impostazioni dell'app).

I dati (preferiti, liste, chiave API) si conservano agli aggiornamenti.

### A mano, senza Obtainium

1. Vai su [Releases](https://github.com/FedeRio-Biscotto/Film_Picker_public/releases).
2. Scarica `film-picker-<versione>.apk` (APK universal) dall'ultima release.
3. Aprilo dal file manager e conferma.

Per installare APK fuori dal Play Store serve consentire **"Installa app
sconosciute"** all'app da cui apri il file (browser o file manager); la
dicitura cambia secondo il produttore.

## Esecuzione

```
git clone https://github.com/FedeRio-Biscotto/Film_Picker_public
cd Film_Picker_public
flutter pub get
flutter run                 # dispositivo/emulatore collegato
flutter run -d windows      # desktop (richiede Visual Studio C++ workload)
```

La chiave API TMDB (gratuita, v3 key) si inserisce da **Impostazioni → Chiave API TMDB**
(alla prima apertura l'app mostra le istruzioni). Senza chiave è disponibile la modalità
demo (`forceMock`, 28 film).

### Build Android

```
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Il manifest include `android.permission.INTERNET`. Sul dispositivo serve il Debug USB
attivo per `adb install`.

Per installare un APK fuori dal Play Store (sideloading) bisogna abilitare **"Installa
app sconosciute"** — la dicitura cambia secondo il produttore ("Origini sconosciute",
"Installa app da fonti esterne", …) — per l'app da cui si apre il file, di solito il
browser o il file manager.

## Note

- I film "demo" hanno id negativi: non vengono arricchiti né cacheati come reali.
- La cronologia della Modalità 1 tiene gli ultimi 5 film estratti; le estrazioni delle altre
  modalità non la alimentano (restano disponibili le liste dedicated).

## Segnalazioni e supporto

Le release per **Windows, Linux e iOS** sono in fase di test: potrebbero contenere
problemi non ancora rilevati (la build Android è quella più collaudata).

Hai trovato un bug o un comportamento anomalo? Apri una **issue** sulla repository:
<https://github.com/FedeRio-Biscotto/Film_Picker_public/issues>

Nell'issue indica:

- dispositivo e sistema operativo (es. Oppo ColorOS 14, Windows 11, Ubuntu 24.04);
- versione dell'app (Impostazioni → Info / Crediti);
- passi per riprodurre il problema.

Non serve alcun dato personale: le issue usano il tuo account GitHub e non richiedono
email o altri contatti.
