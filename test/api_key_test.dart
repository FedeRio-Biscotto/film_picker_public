import 'package:flutter_test/flutter_test.dart';

import 'package:film_picker/utils/api_key.dart';

void main() {
  group('validateTmdbApiKey', () {
    test('chiave vuota → errore "Inserisci"', () {
      expect(validateTmdbApiKey(''), isNotNull);
      expect(validateTmdbApiKey('   '), isNotNull);
    });

    test('chiave troppo corta → errore', () {
      expect(validateTmdbApiKey('short'), isNotNull);
    });

    test('chiave troppo lunga → errore', () {
      final long = 'a' * 65;
      expect(validateTmdbApiKey(long), isNotNull);
    });

    test('chiave con spazi → errore', () {
      expect(validateTmdbApiKey('abc def ghi jkl mno pqr stu vwx'), isNotNull);
    });

    test('chiave valida (32 caratteri) → null', () {
      final key = 'a' * 32;
      expect(validateTmdbApiKey(key), isNull);
    });

    test('chiave valida con spazi ai bordi → trimmed, null', () {
      final key = '  ${'b' * 32}  ';
      expect(validateTmdbApiKey(key), isNull);
    });
  });

  group('costanti', () {
    test('URLs punta a themoviedb.org', () {
      expect(kTmdbSiteUrl, startsWith('https://www.themoviedb.org'));
      expect(kTmdbApiSettingsUrl, contains('themoviedb.org'));
    });
  });
}
