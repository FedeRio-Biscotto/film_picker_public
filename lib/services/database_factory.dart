// Export condizionale: le piattaforme native (dart.library.io == true)
// usano SQLite persistente; il web, dove SQLite non esiste, usa la memoria
// volatile. ATTENZIONE: la condizione si legge "database_memory di default,
// database_sqlite SE dart.library.io". La versione precedente era invertita
// e su desktop/mobile l'app usava il database in memoria: i dati sparivano
// a ogni riavvio.
// Le due implementazioni condividono il contratto di [AppDatabase].
export 'database_memory.dart' if (dart.library.io) 'database_sqlite.dart';

export 'database.dart';
