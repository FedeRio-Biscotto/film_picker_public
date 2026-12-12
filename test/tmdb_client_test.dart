import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/services/movie_service.dart';
import 'package:film_picker/services/tmdb_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  String genresBody() => jsonEncode({
        'genres': [
          {'id': 28, 'name': 'Azione'},
          {'id': 35, 'name': 'Commedia'},
        ],
      });

  String discoverBody(int count, {int start = 0}) => jsonEncode({
        'page': 1,
        'total_pages': 2,
        'results': [
          for (var i = 0; i < count; i++)
            {
              'id': start + i + 1,
              'title': 'Film ${start + i + 1}',
              'release_date': '2020-01-0${(i % 9) + 1}',
              'genre_ids': [28],
              'vote_average': 7.0,
            },
        ],
      });

  test('retry su 500 poi successo', () async {
    var genreCalls = 0;
    var discoverCalls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          genreCalls++;
          return http.Response(genresBody(), 200);
        }
        discoverCalls++;
        if (discoverCalls == 1) {
          // Prima chiamata discover: errore 500 (ritentabile).
          return http.Response('boom', 500);
        }
        return http.Response(discoverBody(5), 200);
      }),
    );
    final movies = await client.discover(genreId: 28, limit: 5);
    expect(movies.length, 5);
    expect(genreCalls, 1);
    // 2 discover: un 500 + un 200 (retry con backoff).
    expect(discoverCalls, 2);
  });

  test('401 non viene ritentato e dà messaggio sulla chiave', () async {
    var calls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        calls++;
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        return http.Response(
            jsonEncode({'status_message': 'Invalid API key'}), 401);
      }),
    );
    await expectLater(
      client.discover(limit: 5),
      throwsA(isA<MovieServiceException>().having(
        (e) => e.message,
        'message',
        contains('Chiave API TMDB non valida'),
      )),
    );
    expect(calls, 2); // genres + una sola discover, nessun retry.
  });

  test('cache in memoria: due discover identici = una sola chiamata rete',
      () async {
    var calls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        calls++;
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        return http.Response(discoverBody(5), 200);
      }),
    );
    await client.discover(genreId: 28, limit: 5);
    await client.discover(genreId: 28, limit: 5);
    expect(calls, 2); // genres + 1 discover (la seconda è in cache).
  });

  test('clearCache forza una nuova chiamata', () async {
    var calls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        calls++;
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        return http.Response(discoverBody(5), 200);
      }),
    );
    await client.discover(genreId: 28, limit: 5);
    client.clearCache();
    await client.discover(genreId: 28, limit: 5);
    expect(calls, 3);
  });

  test('discover con limit > 20 interroga più pagine', () async {
    var discoverCalls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        discoverCalls++;
        final page = int.parse(req.url.queryParameters['page'] ?? '1');
        return http.Response(discoverBody(20, start: (page - 1) * 20), 200);
      }),
    );
    final movies = await client.discover(limit: 30);
    expect(movies.length, 30);
    expect(discoverCalls, 2);
  });

  test('corpo JSON invalido produce errore leggibile', () async {
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response('not json', 200);
        }
        return http.Response('not json', 200);
      }),
    );
    await expectLater(
      client.genres(),
      throwsA(isA<MovieServiceException>().having(
        (e) => e.message,
        'message',
        contains('Risposta TMDB non valida'),
      )),
    );
  });

  test('timeout di rete viene ritentato e poi riportato in italiano', () async {
    var calls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        calls++;
        throw http.ClientException('socket closed');
      }),
    );
    await expectLater(
      client.genres(),
      throwsA(isA<MovieServiceException>().having(
        (e) => e.message,
        'message',
        contains('Connessione TMDB fallita'),
      )),
    );
    expect(calls, 3); // tutti e 3 i tentativi esauriti.
  });

  // ---------------------------------------------------------------------------
  // getDetails: una sola chiamata /movie/{id} con append_to_response
  // 'credits,videos'; il client interroga prima /genre/movie/list per i generi.
  // ---------------------------------------------------------------------------

  String movieDetailBody() => jsonEncode({
        'id': 550,
        'title': 'Fight Club',
        'release_date': '1999-10-15',
        'runtime': 139,
        'vote_average': 8.4,
        'genres': [
          {'id': 28, 'name': 'Azione'},
          {'id': 18, 'name': 'Dramma'},
        ],
        'overview': 'Un dipendente d\'ufficio e un venditore di sapone.',
        'poster_path': '/poster.jpg',
        'homepage': 'https://esempio.it',
        'credits': {
          'cast': [
            {'name': 'Brad Pitt'},
            {'name': ''}, // nome vuoto: va scartato
            {'name': 'Edward Norton'},
            {'name': 'Helena Bonham Carter'},
          ],
        },
        'videos': {
          'results': [
            {
              'site': 'YouTube',
              'key': 'key-it',
              'type': 'Trailer',
              'iso_639_1': 'it'
            },
            {
              'site': 'YouTube',
              'key': 'key-en',
              'type': 'Trailer',
              'iso_639_1': 'en'
            },
            {
              'site': 'YouTube',
              'key': 'key-teaser',
              'type': 'Teaser',
              'iso_639_1': 'en'
            },
            {
              'site': 'Vimeo',
              'key': 'no-youtube',
              'type': 'Trailer',
              'iso_639_1': 'it'
            },
          ],
        },
      });

  test('getDetails: parse completo (movie, cast, trailer, website)', () async {
    var genreCalls = 0;
    var detailCalls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          genreCalls++;
          return http.Response(genresBody(), 200);
        }
        detailCalls++;
        // Una sola chiamata details, con credits e videos allegati.
        expect(req.url.path.endsWith('/movie/550'), isTrue);
        expect(req.url.queryParameters['append_to_response'], 'credits,videos');
        return http.Response(movieDetailBody(), 200);
      }),
    );

    final detail = await client.getDetails(550);

    expect(detail, isNotNull);
    expect(detail!.movie.title, 'Fight Club');
    expect(detail.movie.year, 1999);
    expect(detail.movie.durationMinutes, 139);
    expect(detail.movie.rating, 8.4);
    expect(detail.movie.overview,
        "Un dipendente d'ufficio e un venditore di sapone.");
    expect(detail.movie.posterPath, '/poster.jpg');
    // Generi [{id,name}] normalizzati in genre_ids + nomi via genreMap.
    expect(detail.movie.genreIds, [28, 18]);
    expect(detail.movie.genreNames, contains('Azione'));

    // Cast: ordine TMDB, nomi vuoti scartati, max 10.
    expect(detail.cast, hasLength(3));
    expect(detail.cast, ['Brad Pitt', 'Edward Norton', 'Helena Bonham Carter']);

    // Trailer: preferenza al Trailer in italiano rispetto a quello inglese.
    expect(detail.trailerYouTubeKey, 'key-it');
    expect(detail.trailerUrl, 'https://www.youtube.com/watch?v=key-it');
    expect(detail.websiteUrl, 'https://esempio.it');

    expect(genreCalls, 1);
    expect(detailCalls, 1);
  });

  test('getDetails: senza Trailer, ripiega sul primo video YouTube', () async {
    var detailCalls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        detailCalls++;
        return http.Response(
          jsonEncode({
            'id': 550,
            'title': 'Senza Trailer Ufficiale',
            'release_date': '2005-03-01',
            'vote_average': 6.0,
            'genres': [
              {'id': 28, 'name': 'Azione'},
            ],
            'videos': {
              'results': [
                {
                  'site': 'YouTube',
                  'key': 'key-teaser',
                  'type': 'Teaser',
                  'iso_639_1': 'en'
                },
                {
                  'site': 'Vimeo',
                  'key': 'vimeo-x',
                  'type': 'Trailer',
                  'iso_639_1': 'it'
                },
              ],
            },
            // homepage assente: websiteUrl deve restare null.
          }),
          200,
        );
      }),
    );

    final detail = await client.getDetails(550);

    expect(detail, isNotNull);
    expect(detail!.trailerYouTubeKey, 'key-teaser');
    expect(detail.websiteUrl, isNull);
    expect(detail.cast, isEmpty);
    expect(detailCalls, 1);
  });

  test('getDetails(null) → null senza alcuna chiamata HTTP', () async {
    var calls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );

    expect(await client.getDetails(null), isNull);
    expect(calls, 0); // nemmeno i generi vengono richiesti.
  });

  test('getDetails: genre_ids senza genres funziona lo stesso', () async {
    var detailCalls = 0;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        detailCalls++;
        return http.Response(
          jsonEncode({
            'id': 550,
            'title': 'Solo Genre Ids',
            'release_date': '2010-06-01',
            'vote_average': 7.5,
            'genre_ids': [28],
          }),
          200,
        );
      }),
    );

    final detail = await client.getDetails(550);

    expect(detail, isNotNull);
    expect(detail!.movie.genreIds, [28]);
    expect(detail.movie.genreNames, ['Azione']); // dal genreMap dei generi.
    expect(detail.movie.rating, 7.5);
    expect(detail.trailerYouTubeKey, isNull);
    expect(detail.websiteUrl, isNull);
    expect(detailCalls, 1);
  });

  test('gli errori di rete mascherano la chiave API nel messaggio', () async {
    final client = TmdbClient(
      apiKey: 'SECRET123',
      httpClient: MockClient((req) async {
        throw Exception(
            "ClientException with SocketException: Failed host lookup: 'api.themoviedb.org' (OS Error: No address associated with hostname, errno = 7), uri=https://api.themoviedb.org/3/genre/movie/list?api_key=SECRET123");
      }),
    );
    await expectLater(
      client.genres(),
      throwsA(isA<MovieServiceException>().having(
        (e) => e.message,
        'message',
        allOf(contains('api_key=***'), isNot(contains('SECRET123'))),
      )),
    );
  });

  test('seconda ricerca identica con caratteri extra-latin1 non esplode',
      () async {
    var discoverCalls = 0;
    // Titoli con caratteri fuori da latin1 (İ, ş, ı): esattamente il caso
    // che spaccava quando la cache ricreava un Response da una String
    // senza charset (codificato in latin1 → "Contains invalid characters").
    final body = jsonEncode({
      'page': 1,
      'total_pages': 1,
      'results': [
        {
          'id': 1,
          'title': 'İstanbul şekerlemesi ı',
          'release_date': '2020-01-01',
          'genre_ids': [28],
          'vote_average': 7.0,
        },
      ],
    });
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response.bytes(utf8.encode(genresBody()), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        discoverCalls++;
        return http.Response.bytes(utf8.encode(body), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

    final prima = await client.discover(genreId: 28, limit: 5);
    expect(prima.single.title, 'İstanbul şekerlemesi ı');

    // Seconda chiamata identica: servita dalla cache (bytes), non deve
    // sollevare errori di charset.
    final seconda = await client.discover(genreId: 28, limit: 5);
    expect(seconda.single.title, 'İstanbul şekerlemesi ı');
    expect(discoverCalls, 1); // la seconda è servita dalla cache.
  });

  test('genreIds costruisce with_genres in OR', () async {
    String? withGenres;
    final client = TmdbClient(
      apiKey: 'k',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/genre/movie/list')) {
          return http.Response(genresBody(), 200);
        }
        withGenres = req.url.queryParameters['with_genres'];
        return http.Response(discoverBody(3), 200);
      }),
    );
    await client.discover(genreIds: const [28, 35], limit: 5);
    expect(withGenres, '28,35');
  });
}
