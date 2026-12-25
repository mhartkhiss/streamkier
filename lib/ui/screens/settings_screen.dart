import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/streaming_source.dart';
import '../../providers/media_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/tmdb_service.dart';
import '../app_navigation.dart';
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _apiKeyController;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    _apiKeyController = TextEditingController(text: settings.apiKey);
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: EdgeInsets.symmetric(
          horizontal: isWideLayout(context)
              ? ((MediaQuery.sizeOf(context).width - 84 - 760) / 2).clamp(16.0, double.infinity)
              : 16,
          vertical: 16,
        ),
        children: [
          // ── AdBlock Shield Banner ───────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.green.shade900.withValues(alpha: 0.5),
                  AppTheme.surface,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.shield, color: Colors.greenAccent, size: 40),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AdBlock Active',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${settings.adsBlocked} ads & trackers blocked during playback',
                        style: const TextStyle(fontSize: 13, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // ── Streaming Server Preference ─────────────────────────────
          const Text(
            'STREAMING SETTINGS',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppTheme.textSecondary,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: RadioGroup<String>(
              groupValue: StreamingSource.byId(settings.defaultSource).id,
              onChanged: (id) {
                if (id != null) settings.setDefaultSource(id);
              },
              child: Column(
                children: [
                  for (final s in StreamingSource.allSources.where((s) => !s.isAnimeOnly))
                    RadioListTile<String>(
                      value: s.id,
                      activeColor: AppTheme.primary,
                      title: Text(
                        s.name,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        s.description,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // ── TMDB API Key ────────────────────────────────────────────
          const Text(
            'METADATA (TMDB)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppTheme.textSecondary,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TMDB API Key / Access Token',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Optional. Adds TMDB trending lists, artwork and cast to the built-in sources.',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _apiKeyController,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Enter TMDB v3 API Key or v4 Read Token',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton(
                      onPressed: () async {
                        await settings.setApiKey(_apiKeyController.text);
                        if (context.mounted) {
                          // The running service has to learn the key too, not just storage.
                          context.read<TmdbService>().apiKey = settings.apiKey;
                          context.read<MediaProvider>().fetchHomeContent();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('API Key saved and refreshed!')),
                          );
                        }
                      },
                      child: const Text('Save & Refresh'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isDesktopPlatform) ...[
            const SizedBox(height: 24),
            const Text(
              'KEYBOARD SHORTCUTS',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: AppTheme.textSecondary,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 8),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Ctrl + F   Search\nCtrl + 1 to 5   Switch tabs\nF5   Refresh Home',
                  style: TextStyle(fontSize: 13, height: 1.8, color: Colors.white70),
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),

          // ── About ───────────────────────────────────────────────────
          const Text(
            'ABOUT',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppTheme.textSecondary,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.info_outline, color: AppTheme.primary),
                  title: Text('streamkier'),
                  subtitle: Text('For Windows and Android • v1.0.0'),
                ),
                const Divider(height: 1, color: Colors.white10),
                const ListTile(
                  leading: Icon(Icons.code, color: AppTheme.secondary),
                  title: Text('Open Source Software'),
                  subtitle: Text('Licensed under GNU GPL v3.0'),
                ),
                const Divider(height: 1, color: Colors.white10),
                ListTile(
                  leading: const Icon(Icons.security, color: Colors.greenAccent),
                  title: const Text('Zero Ads & Tracking'),
                  subtitle: const Text('Built-in network filter and content blocking'),
                  onTap: () {},
                ),
              ],
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
