import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test del recupero dal secure storage corrotto (bug del 15/12/2026:
/// BadPaddingException in decrypt dopo disinstallazione/ripristino — i dati
/// ripristinati dal backup sono cifrati con la vecchia chiave RSA
/// dell'AndroidKeyStore, che non sopravvive al reinstall).
///
/// Il plugin Android espone un MethodChannel con questi metodi; lo mockiamo
/// per simulare lettura/cancellazione riuscita o fallita.
const MethodChannel secureChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// Chiave di test conforme a [validateTmdbApiKey] (20-64 caratteri, no spazi).
const String kTestKey = 'a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> secureCalls;

  /// Se true, 'read' lancia come il BadPaddingException reale del telefono.
  var readFails = false;

  /// Se true, anche 'delete' lancia (bonifica impossibile).
  var deleteFails = false;

  setUp(() {
    secureCalls = [];
    readFails = false;
    deleteFails = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, (call) async {
      secureCalls.add(call);
      switch (call.method) {
        case 'read':
          if (readFails) {
            throw PlatformException(
              code: 'read',
              message: 'javax.crypto.BadPaddingException: BAD_DECRYPT',
            );
          }
          return null; // nessuna chiave salvata
        case 'write':
          // Il salvataggio non dipende dallo stato della lettura: riesce.
          return null;
        case 'delete':
          if (deleteFails) {
            throw PlatformException(code: 'delete', message: 'boom');
          }
          return null;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, null);
  });

  test('secure storage corrotto: init non crasha e bonifica la voce', () async {
    readFails = true;
    final app = AppController(MemoryDatabase());
    await app.init();

    expect(app.initialized, isTrue);
    expect(app.apiKey, '');
    expect(app.secureStorageError, isNotNull);
    expect(app.secureStorageError, contains('Impossibile leggere'));
    // Messaggio utile, non stack trace grezzo: spiega la causa e l'azione.
    expect(app.secureStorageError, contains('corrotti'));
    expect(app.secureStorageError, contains('salva di nuovo'));
    // Self-heal: ha provato a cancellare la voce illeggibile.
    final deletes = secureCalls.where((c) => c.method == 'delete').toList();
    expect(deletes, isNotEmpty);
    expect((deletes.single.arguments as Map)['key'], 'tmdb_api_key');
  });

  test('dopo corruzione secure storage: setApiKey azzera il warning', () async {
    readFails = true;
    final app = AppController(MemoryDatabase());
    await app.init();
    expect(app.secureStorageError, isNotNull);

    await app.setApiKey(kTestKey);
    expect(app.apiKey, kTestKey);
    // Il salvataggio è riuscito: il warning vecchio non deve restare.
    expect(app.secureStorageError, isNull);
    expect(
      secureCalls.where((c) => c.method == 'write'),
      isNotEmpty,
    );
  });

  test('clearApiKey azzera il warning', () async {
    readFails = true;
    final app = AppController(MemoryDatabase());
    await app.init();
    expect(app.secureStorageError, isNotNull);

    await app.clearApiKey();
    expect(app.secureStorageError, isNull);
  });

  test('neppure la bonifica funziona: errore grezzo ma nessun crash', () async {
    readFails = true;
    deleteFails = true;
    final app = AppController(MemoryDatabase());
    await app.init();

    expect(app.initialized, isTrue);
    expect(app.apiKey, '');
    expect(app.secureStorageError, isNotNull);
    expect(app.secureStorageError, contains('BadPaddingException'));
  });

  test('secure storage sano: nessun errore, nessun delete', () async {
    final app = AppController(MemoryDatabase());
    await app.init();

    expect(app.apiKey, '');
    expect(app.secureStorageError, isNull);
    expect(
      secureCalls.where((c) => c.method == 'delete'),
      isEmpty,
    );
  });

  test('chiave presente e leggibile: caricata senza errori', () async {
    // read ritorna la chiave salvata.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, (call) async {
      secureCalls.add(call);
      if (call.method == 'read') return kTestKey;
      return null;
    });

    final app = AppController(MemoryDatabase());
    await app.init();

    expect(app.apiKey, kTestKey);
    expect(app.hasApiKey, isTrue);
    expect(app.secureStorageError, isNull);
  });
}
