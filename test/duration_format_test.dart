import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/utils/duration_format.dart';

void main() {
  group('formatDurationRange', () {
    test('min e max entrambi → "60–120 min"', () {
      expect(formatDurationRange(60, 120), '60–120 min');
    });

    test('solo minimo → "da 60 min"', () {
      expect(formatDurationRange(60, null), 'da 60 min');
    });

    test('solo massimo → "fino a 120 min"', () {
      expect(formatDurationRange(null, 120), 'fino a 120 min');
    });

    test('nessun limite (null, null) → null', () {
      expect(formatDurationRange(null, null), isNull);
    });

    test('0 vale come "nessun limite"', () {
      expect(formatDurationRange(0, null), isNull);
      expect(formatDurationRange(null, 0), isNull);
      expect(formatDurationRange(0, 0), isNull);
    });

    test('valori negativi ignorati', () {
      expect(formatDurationRange(-5, null), isNull);
      expect(formatDurationRange(null, -5), isNull);
      expect(formatDurationRange(-5, 120), 'fino a 120 min');
      expect(formatDurationRange(60, -5), 'da 60 min');
    });

    test('trattino lungo U+2013 senza spazi attorno al trattino', () {
      final s = formatDurationRange(60, 120)!;
      expect(s, '60–120 min');
      expect(s.contains('–'), isTrue);
      // nessun spazio adiacente al trattino (lo spazio prima di "min" è ok)
      expect(RegExp(r'\s–|–\s').hasMatch(s), isFalse);
    });
  });
}
