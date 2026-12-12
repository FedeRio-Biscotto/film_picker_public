import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/app_controller.dart';
import '../utils/api_key.dart';
import '../widgets/state_views.dart';

/// Schermata guidata per configurare la chiave API TMDB.
///
/// Guida l'utente passo passo: come registrarsi, come ottenere la chiave,
/// e dove incollarla. La chiave viene salvata in secure storage (non in
/// chiaro nel DB locale).
///
/// NOTA: il servizio è TMDB (themoviedb.org), non IMDb — IMDb non offre
/// registrazione pubblica gratuita per le API.
class ApiKeyScreen extends StatefulWidget {
  /// Se fornito, la schermata mostra il pulsante "Continua in modalità demo":
  /// usato dal gate di primo avvio (app.dart) per non intrappolare chi vuole
  /// solo provare l'app con i dati demo locali.
  final VoidCallback? onSkipDemo;

  const ApiKeyScreen({super.key, this.onSkipDemo});

  @override
  State<ApiKeyScreen> createState() => _ApiKeyScreenState();
}

class _ApiKeyScreenState extends State<ApiKeyScreen> {
  final _keyCtrl = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  bool _saved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _keyCtrl.text = context.read<AppController>().apiKey;
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _openSite(String url) async {
    final uri = Uri.parse(url);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossibile aprire $url')),
      );
    }
  }

  Future<void> _save() async {
    final ctx = context;
    final app = ctx.read<AppController>();
    setState(() {
      _saving = true;
      _error = null;
      _saved = false;
    });

    final trimmed = _keyCtrl.text.trim();
    final error = validateTmdbApiKey(trimmed);
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }

    try {
      await app.setApiKey(trimmed);
      if (!ctx.mounted) return;
      setState(() {
        _saving = false;
        _saved = true;
      });
      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(content: Text('Chiave API salvata')),
      );
    } catch (e) {
      if (!ctx.mounted) return;
      setState(() {
        _saving = false;
        _error = e is FormatException ? e.message : 'Salvataggio non riuscito.';
      });
    }
  }

  Future<void> _remove() async {
    final ctx = context;
    final app = ctx.read<AppController>();
    try {
      await app.clearApiKey();
    } catch (_) {
      // Secure storage non disponibile: la rimozione logico-app resta
      // valida (apiKey svuotato in memoria), non blocciamo l'utente.
    }
    if (!ctx.mounted) return;
    _keyCtrl.clear();
    setState(() {
      _saved = false;
      _error = null;
    });
    ScaffoldMessenger.of(ctx).showSnackBar(
      const SnackBar(content: Text('Chiave rimossa — l\'app usa i dati demo')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppController>();

    return Scaffold(
      appBar: AppBar(title: const Text('Chiave API TMDB')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Pulsante principale: ottenere la chiave
            FilledButton.icon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 18),
                textStyle: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              onPressed: () => _openSite(kTmdbSiteUrl),
              icon: const Icon(Icons.key_outlined),
              label: const Text('Get your FREE API key'),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(
                'Registrazione gratuita su The Movie Database',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Istruzioni passo passo
            SectionHeader(title: 'Come ottenere la chiave (gratis)'),
            _InstructionCard(
              steps: const [
                'Apri themoviedb.org nel browser (pulsante sopra, o qui sotto).',
                'Crea un account gratuito o accedi con quello esistente.',
                'Vai su Settings → API.',
                'Seleziona “Request an API Key” e scegli il tipo “Developer”.',
                'Accetti i termini e genera la chiave v3.',
                'Copia la chiave (il campo “API Key”, circa 32 caratteri).',
                'Incollala nel campo qui sotto e premi “Salva”.',
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _openSite(kTmdbApiSettingsUrl),
              icon: const Icon(Icons.open_in_browser_outlined),
              label: const Text('Apri themoviedb.org nel browser'),
            ),
            const SizedBox(height: 24),

            // Stato corrente
            _StatusBanner(app: app),
            const SizedBox(height: 16),

            // Campo chiave
            SectionHeader(title: 'Inserisci la chiave'),
            TextField(
              controller: _keyCtrl,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'Chiave API TMDB',
                hintText: 'Incolla la chiave qui…',
                prefixIcon: const Icon(Icons.key_outlined),
                suffixIcon: IconButton(
                  icon: Icon(_obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              onChanged: (_) => setState(() {
                _saved = false;
                _error = null;
              }),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: const Text('Salva'),
                  ),
                ),
                const SizedBox(width: 12),
                IconButton.filledTonal(
                  tooltip: 'Rimuovi chiave',
                  onPressed: _remove,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (_saved) ...[
              const SizedBox(height: 12),
              Text(
                'Chiave salvata in modo sicuro. Servizio attivo: ${app.serviceName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 24),

            // Nota sicurezza
            Text(
              'La chiave viene salvata nel secure storage del dispositivo (keychain/DPAPI), mai in chiaro nel database. '
              'Le chiavi TMDB sono gratuite e non scadono: tienile segrete e non condividerle.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (widget.onSkipDemo != null) ...[
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: widget.onSkipDemo,
                  child: const Text('Continua in modalità demo (senza chiave)'),
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Card con le istruzioni numerate passo passo.
class _InstructionCard extends StatelessWidget {
  final List<String> steps;

  const _InstructionCard({required this.steps});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < steps.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text(
                      '${i + 1}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Banner di stato: chiave configurata o mancante.
class _StatusBanner extends StatelessWidget {
  final AppController app;

  const _StatusBanner({required this.app});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasKey = app.hasApiKey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: hasKey
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            hasKey ? Icons.verified_outlined : Icons.warning_amber_outlined,
            color: hasKey
                ? theme.colorScheme.onPrimaryContainer
                : theme.colorScheme.onErrorContainer,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasKey
                  ? 'Chiave configurata — servizio attivo: ${app.serviceName}'
                  : 'Chiave mancante — l\'app usa i dati demo locali',
              style: theme.textTheme.bodySmall?.copyWith(
                color: hasKey
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
