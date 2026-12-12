import 'package:flutter/material.dart';

import 'app.dart';
import 'controllers/app_controller.dart';
import 'services/database_factory.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inizializza il database locale (SQLite su nativo, memoria volatile su web)
  // prima di avviare l'app, così i controller trovano i dati già pronti.
  final db = createDatabase();
  await db.init();

  final app = AppController(db);
  await app.init();

  runApp(FilmPickerApp(app: app));
}
