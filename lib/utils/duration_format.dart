/// Formattazione condivisa del riepilogo di un range di durata (in minuti).
///
/// Usata ovunque compaia la durata di un filtro (filtri salvati, card "Dalla
/// mia lista", card "Filtri", ecc.) così il testo è coerente in tutta l'app.
///
/// Regole (trattino lungo `–` U+2013, senza spazi intorno ai numeri):
/// - minimo e massimo: "60–120 min"
/// - solo minimo:      "da 60 min"
/// - solo massimo:     "fino a 120 min"
/// - nessun limite:    `null` → la parte "Durata" non compare
///
/// `min`/`max` a `null` o `<= 0` valgono come "nessun limite".
String? formatDurationRange(int? min, int? max) {
  final hasMin = min != null && min > 0;
  final hasMax = max != null && max > 0;
  if (!hasMin && !hasMax) return null;
  if (hasMin && hasMax) return '$min–$max min';
  if (hasMin) return 'da $min min';
  return 'fino a $max min';
}
