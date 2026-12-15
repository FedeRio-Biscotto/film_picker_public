import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../tutorial/tutorial_controller.dart';
import '../tutorial/tutorial_targets.dart';
import 'couples_screen.dart';
import 'friends_screen.dart';
import 'lists_screen.dart';
import 'random_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

/// Home: le tre modalità + liste salvate + impostazioni.
///
/// StatefulWidget solo per l'avvio automatico del tutorial al primo passo
/// (flag `tutorialEnabled` ON): parte dalla home quando l'albero è montato.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // Tutorial: al primo avvio post-installazione (flag ON di default) o se
    // riattivato dalle impostazioni, parte automaticamente. Post-frame così
    // il controller naviga solo quando l'albero è montato.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = context.read<AppController>();
      if (app.tutorialEnabled) {
        context.read<TutorialController>().start();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Film Picker'),
        actions: [
          IconButton(
            tooltip: 'Impostazioni',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _push(context, const SettingsScreen()),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Stato del servizio attivo
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    app.serviceName == 'TMDB'
                        ? Icons.cloud_done_outlined
                        : Icons.science_outlined,
                    size: 18,
                    color: app.serviceName == 'TMDB'
                        ? theme.colorScheme.primary
                        : theme.colorScheme.tertiary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      app.serviceName == 'TMDB'
                          ? 'Connesso a TMDB'
                          : 'Dati demo locali (chiave API non configurata)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            KeyedSubtree(
              key: tutorialHomeSearchKey,
              child: _ModeCard(
                icon: Icons.search,
                title: 'Cerca un film',
                subtitle: 'Ricerca per titolo su TMDB',
                onTap: () => _push(context, const SearchScreen()),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Scegli la serata',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tre modalità per decidere quale film guardare stasera.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            KeyedSubtree(
              key: tutorialHomeRandomKey,
              child: _ModeCard(
                icon: Icons.casino_outlined,
                title: 'Film random',
                subtitle: 'Filtri per genere, durata, anno e voto',
                onTap: () => _push(context, const RandomScreen()),
              ),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              icon: Icons.groups_outlined,
              title: 'Serata tra amici',
              subtitle: 'Proposte e votazione di gruppo',
              onTap: () => _push(context, const FriendsScreen()),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              icon: Icons.favorite_border,
              title: 'Couples film',
              subtitle: 'Due liste, estrazione a caso',
              onTap: () => _push(context, const CouplesScreen()),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              icon: Icons.bookmark_outline,
              title: 'Liste salvate',
              subtitle: 'Preferiti e cronologia',
              onTap: () => _push(context, const ListsScreen()),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: theme.colorScheme.primary, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: theme.colorScheme.outline),
            ],
          ),
        ),
      ),
    );
  }
}
