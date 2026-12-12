import 'package:film_picker/controllers/app_controller.dart';
import 'package:film_picker/services/database_memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// DB i cui write sulle impostazioni falliscono: serve a verificare il
/// rollback di [AppController.setThemeMode]. La lettura funziona, così
/// init() si comporta da normale.
class _FailingWriteDb extends MemoryDatabase {
  @override
  Future<String?> getSetting(String key) async {
    if (key == 'theme_mode') return 'dark';
    return super.getSetting(key);
  }

  @override
  Future<void> setSetting(String key, String value) async {
    throw Exception('persistenza KO');
  }
}

void main() {
  // Nota: AppController.init() tocca FlutterSecureStorage; in ambiente di
  // test la lettura fallisce (MissingPluginException) ma il controller la
  // gestisce già con secureStorageError, quindi init() non crasha e questi
  // test non dipendono dalla chiave API.

  test('init() legge un tema scuro persistito', () async {
    final db = MemoryDatabase();
    await db.setSetting('theme_mode', 'dark');
    final app = AppController(db);
    await app.init();
    expect(app.themeMode, ThemeMode.dark);
  });

  test('init() legge un tema chiaro persistito', () async {
    final db = MemoryDatabase();
    await db.setSetting('theme_mode', 'light');
    final app = AppController(db);
    await app.init();
    expect(app.themeMode, ThemeMode.light);
  });

  test('init() con valore sconosciuto ripiega su sistema', () async {
    final db = MemoryDatabase();
    await db.setSetting('theme_mode', 'rosa');
    final app = AppController(db);
    await app.init();
    expect(app.themeMode, ThemeMode.system);
  });

  test('init() senza impostazione theme_mode usa sistema', () async {
    final app = AppController(MemoryDatabase());
    await app.init();
    expect(app.themeMode, ThemeMode.system);
  });

  test('setThemeMode persiste e un nuovo controller lo rilegge', () async {
    final db = MemoryDatabase();
    final first = AppController(db);
    await first.init();
    expect(first.themeMode, ThemeMode.system);

    await first.setThemeMode(ThemeMode.dark);
    expect(first.themeMode, ThemeMode.dark);

    final second = AppController(db);
    await second.init();
    expect(second.themeMode, ThemeMode.dark);
  });

  test('setThemeMode notifica i listener', () async {
    final app = AppController(MemoryDatabase());
    await app.init();
    var notifications = 0;
    app.addListener(() => notifications++);
    await app.setThemeMode(ThemeMode.light);
    // Cammino felice: un solo notify (aggiornamento ottimistico); il
    // secondo arriva solo in caso di rollback su errore di persistenza.
    expect(notifications, 1);
  });

  test('setThemeMode con DB in errore fa rollback e lancia', () async {
    final app = AppController(_FailingWriteDb());
    await app.init();
    expect(app.themeMode, ThemeMode.dark); // valore precaricato dal fake

    await expectLater(
      app.setThemeMode(ThemeMode.light),
      throwsA(isA<Exception>()),
    );
    // Rollback: il campo torna al valore precedente al fallimento.
    expect(app.themeMode, ThemeMode.dark);
  });
}
