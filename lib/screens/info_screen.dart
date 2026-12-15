import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/state_views.dart';

/// Schermata "Info / Crediti": nome e versione dell'app, attribuzione TMDB
/// (testo ufficiale + logo, come richiesto dai termini d'uso del servizio),
/// link al repository e alla licenza.
///
/// L'attribuzione TMDB va mostrata così com'è: il testo inglese è la frase
/// ufficiale e non va modificato, né il logo (colori, proporzioni, niente
/// rotazioni). Logo e testo sono un link a themoviedb.org.
class InfoScreen extends StatelessWidget {
  const InfoScreen({super.key});

  static const String _appName = 'Film Picker';

  /// Tenere allineato con `version:` in pubspec.yaml.
  static const String _appVersion = '1.0.0';

  static const String _tmdbUrl = 'https://www.themoviedb.org';

  /// Repo pubblica del progetto (la vecchia `film_picker` privata è stata
  /// sostituita). Tenere allineato con il remote di Film_Picker_public.
  static const String _repoUrl =
      'https://github.com/FedeRio-Biscotto/Film_Picker_public';
  static const String _licenseUrl = '$_repoUrl/blob/main/LICENSE';

  /// Frase di attribuzione ufficiale TMDB — NON modificarla.
  static const String _tmdbAttributionEn =
      'This application uses TMDB and the TMDB APIs but is not endorsed, '
      'certified, or otherwise approved by TMDB.';

  /// Traduzione italiana (in più della frase ufficiale, che resta in inglese).
  static const String _tmdbAttributionIt =
      'Questa applicazione usa TMDB e le API di TMDB, ma non è approvata, '
      'certificata o sostenuta da TMDB.';

  Future<void> _open(BuildContext context, String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossibile aprire $url')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Info / Crediti')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Nome app + versione: il nome è volutamente più prominente del
            // logo TMDB (che deve restare un'attribuzione, non un badge).
            Center(
              child: Column(
                children: [
                  Text(
                    _appName,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Versione $_appVersion',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                'Codice sorgente pubblico, uso non commerciale',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 24),

            // --- Dati e immagini: attribuzione TMDB ---
            SectionHeader(title: 'Dati e immagini'),
            // Logo + testo sono un unico link a themoviedb.org.
            // Il logo è l'SVG ufficiale in assets/: nessuna modifica a colori
            // o proporzioni (fit: contain), niente rotazioni, dimensione
            // inferiore al nome dell'app.
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _open(context, _tmdbUrl),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    SvgPicture.asset(
                      'assets/tmbd_logo.svg',
                      height: 44,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _tmdbAttributionEn,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _tmdbAttributionIt,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontStyle: FontStyle.italic,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: () => _open(context, _tmdbUrl),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('themoviedb.org'),
              ),
            ),
            const SizedBox(height: 24),

            // --- Progetto: repository e licenza ---
            SectionHeader(title: 'Progetto'),
            _LinkTile(
              icon: Icons.code,
              title: 'Repository GitHub',
              subtitle: _repoUrl,
              onTap: () => _open(context, _repoUrl),
            ),
            _LinkTile(
              icon: Icons.gavel_outlined,
              title: 'Licenza — PolyForm Noncommercial 1.0.0',
              subtitle: 'Codice sorgente pubblico, gratuito per usi non '
                  'commerciali. Vendita e uso in prodotti o servizi a '
                  'pagamento non consentiti senza permesso dell\'autore.',
              onTap: () => _open(context, _licenseUrl),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Riga link (icona + titolo + sottotitolo) apribile nel browser esterno.
class _LinkTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _LinkTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Icon(icon, color: theme.colorScheme.primary),
        title: Text(title, style: theme.textTheme.titleSmall),
        subtitle: Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        trailing: const Icon(Icons.open_in_new, size: 18),
      ),
    );
  }
}
