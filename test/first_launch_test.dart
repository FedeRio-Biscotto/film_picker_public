// Test di regressione "primo avvio": verifica che SqliteDatabase crei la
// cartella del database se non esiste ancora (macchina pulita) e che il DB
// sia funzionante subito dopo. Simula un avvio senza cartella dati mockando
// il channel di path_provider verso una directory inesistente.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_picker/services/database_sqlite.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('primo avvio: cartella DB mancante viene creata e il DB funziona',
      () async {
    final tempRoot = await Directory.systemTemp.createTemp('fp_first_launch_');
    addTearDown(() => tempRoot.delete(recursive: true));

    // Cartella dati che NON esiste ancora (come su una macchina pulita).
    final dbDir =
        Directory(p.join(tempRoot.path, 'com.example', 'film_picker'));
    expect(dbDir.existsSync(), isFalse);

    const channel = 'plugins.flutter.io/path_provider';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(channel),
      (MethodCall call) async => dbDir.path,
    );

    final db = SqliteDatabase();
    await db.init();

    // L'app ha creato la cartella e il file del database.
    expect(dbDir.existsSync(), isTrue);
    expect(
      File(p.join(dbDir.path, 'film_picker.db')).existsSync(),
      isTrue,
    );

    // Il DB è funzionante: scrivo e rileggo.
    await db.setSetting('first_launch_probe', 'ok');
    expect(await db.getSetting('first_launch_probe'), 'ok');

    await db.close();
  });
}
