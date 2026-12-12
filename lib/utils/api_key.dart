/// Utility per la gestione della chiave API TMDB.
///
/// La chiave NON viene salvata in chiaro nel database locale: viene
/// persistita in secure storage (keychain/DPAPI) tramite
/// [package:flutter_secure_storage]. Questo file contiene solo costanti
/// e la validazione base — nessuna logica di rete.
library;

/// Sito dove registrarsi e ottenere la chiave gratuita.
/// La chiave si genera poi in Settings → API (richiede l'accesso).
const String kTmdbSiteUrl = 'https://www.themoviedb.org/';

/// Pagina dove si richiede/genera la chiave API (dopo il login).
const String kTmdbApiSettingsUrl = 'https://www.themoviedb.org/settings/api';

/// Chiave usata in secure storage.
const String kSecureKeyName = 'tmdb_api_key';

/// Validazione base della chiave API TMDB.
///
/// Non possiamo chiamare l'API per verificare la chiave senza spendere
/// una richiesta, quindi qui controlliamo solo la forma: non vuota, senza
/// spazi, lunghezza ragionevole (le chiavi v3 reali sono 32 caratteri).
/// Ritorna un messaggio d'errore se non valida, oppure `null` se ok.
String? validateTmdbApiKey(String key) {
  final trimmed = key.trim();
  if (trimmed.isEmpty) {
    return 'Inserisci la chiave API TMDB.';
  }
  if (trimmed.length < 20 || trimmed.length > 64) {
    return 'La chiave sembra non valida: deve avere tra 20 e 64 caratteri (ne ha ${trimmed.length}).';
  }
  if (RegExp(r'\s').hasMatch(trimmed)) {
    return 'La chiave contiene spazi: controlla di averla incollata senza spazi.';
  }
  return null;
}
