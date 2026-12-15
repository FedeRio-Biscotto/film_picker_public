import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../tutorial/tutorial_controller.dart';
import '../tutorial/tutorial_targets.dart';
import '../widgets/state_views.dart';
import 'api_key_screen.dart';
import 'info_screen.dart';

/// Schermata Impostazioni: accesso alla guida API key, modalità demo e info.
///
/// La gestione della chiave API (istruzioni, inserimento, salvataggio sicuro)
/// vive nella schermata dedicata [ApiKeyScreen]. Qui restano la modalità demo
/// e le informazioni.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppController>();

    return Scaffold(
      appBar: AppBar(title: const Text('Impostazioni')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Tutorial passo 8: le sezioni citate nel testo (chiave API,
            // modalità demo, tema, cache) sono target con GlobalKey proprie;
            // l'overlay le unisce in un unico ritaglio.
            KeyedSubtree(
              key: tutorialSettingsTmdbKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: 'Connessione TMDB'),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ApiKeyScreen()),
                    ),
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('Configura la chiave API (guida)'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _StatusChip(app: app),
            if (app.secureStorageError != null) ...[
              const SizedBox(height: 8),
              Text(
                'Attenzione: ${app.secureStorageError}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 24),
            KeyedSubtree(
              key: tutorialSettingsDemoKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: 'Modalità demo'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Forza dati demo'),
                    subtitle: const Text(
                      'Usa i dati demo locali anche con una chiave API inserita.',
                    ),
                    value: app.forceMock,
                    onChanged: (v) async {
                      try {
                        await app.setForceMock(v);
                      } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Errore: $e')),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SectionHeader(title: 'Tutorial'),
            SwitchListTile(
              key: tutorialSettingsToggleKey,
              contentPadding: EdgeInsets.zero,
              title: const Text('Guida introduttiva'),
              subtitle: const Text(
                'Visita guidata delle funzioni base. Riattivandola riparte '
                'dal primo passo.',
              ),
              value: app.tutorialEnabled,
              onChanged: (v) async {
                try {
                  await app.setTutorialEnabled(v);
                  if (v && context.mounted) {
                    // Riattivazione manuale: il tutorial riparte dall'inizio.
                    await context.read<TutorialController>().start();
                  }
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Errore: $e')),
                  );
                }
              },
            ),
            const SizedBox(height: 24),
            KeyedSubtree(
              key: tutorialSettingsThemeKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: 'Aspetto'),
                  SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('Sistema'),
                        icon: Icon(Icons.brightness_auto_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Chiaro'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Scuro'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    selected: {app.themeMode},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) async {
                      if (selection.isEmpty) return;
                      try {
                        await app.setThemeMode(selection.first);
                      } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Errore: $e')),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            KeyedSubtree(
              key: tutorialSettingsCacheKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: 'Manutenzione'),
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        app.service.clearCache();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Cache svuotata')),
                        );
                      } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Errore: $e')),
                        );
                      }
                    },
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Svuota cache film'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            SectionHeader(title: 'Informazioni'),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const InfoScreen()),
              ),
              icon: const Icon(Icons.info_outline),
              label: const Text('Info / Crediti'),
            ),
            const SizedBox(height: 12),
            Text(
              'Film Picker — l\'app per scegliere quale film guardare la sera.\n\n'
              'Servizio attivo: ${app.serviceName}\n'
              'Persistenza: ${app.db.name}\n\n'
              'TMDB (The Movie Database) è un servizio terzo: ottieni una chiave gratuita su themoviedb.org. '
              'I dati demo mostrati senza chiave sono approssimativi e servono solo per testare l\'interfaccia.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Chip di stato della chiave API.
class _StatusChip extends StatelessWidget {
  final AppController app;

  const _StatusChip({required this.app});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasKey = app.hasApiKey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: hasKey
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            hasKey ? Icons.verified_outlined : Icons.key_off_outlined,
            size: 18,
            color: hasKey
                ? theme.colorScheme.onPrimaryContainer
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hasKey ? 'Chiave API configurata' : 'Chiave API mancante',
              style: theme.textTheme.bodySmall?.copyWith(
                color: hasKey
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
