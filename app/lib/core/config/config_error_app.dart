import 'package:homemade/core/config/app_flavor.dart';
import 'package:homemade/theme/app_theme.dart';
import 'package:homemade/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Shown in place of the app when the configuration of the build is not
/// usable: the names of the required keys without a value, or the flavor that
/// `APP_ENV` does not match, and where a build gets its configuration: the
/// workflows of the Actions and the secret of their environment. Names only,
/// never values. It has no router.
class ConfigErrorApp extends StatelessWidget {
  const new({required this.missingKeys, this.mismatchedFlavor, super.key});

  /// Workflows of the Actions that build the app: the only builds that go
  /// on a phone.
  static const buildWorkflows = ['distribute.yml', 'release.yml'];

  /// Secret of the workflow's environment that carries the configuration.
  static const configSecret = 'APP_ENV_JSON_BASE64';

  /// Names (never values) of the keys without a value.
  final List<String> missingKeys;

  /// The flavor of the build (`--flavor`) that `APP_ENV` does not match, if
  /// any: see `AppConfig.matchesFlavor`.
  final String? mismatchedFlavor;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppFlavor.appName(),
      theme: buildAppTheme(AppPalette.teal, Brightness.light),
      darkTheme: buildAppTheme(AppPalette.teal, Brightness.dark),
      home: _ConfigErrorScreen(
        missingKeys: missingKeys,
        mismatchedFlavor: mismatchedFlavor,
      ),
    );
  }
}

class _ConfigErrorScreen extends StatelessWidget {
  const new({required this.missingKeys, required this.mismatchedFlavor});

  final List<String> missingKeys;
  final String? mismatchedFlavor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace');
    final flavor = mismatchedFlavor;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          missingKeys.isEmpty
              ? 'Configurazione non valida'
              : 'Configurazione incompleta',
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (missingKeys.isNotEmpty) ...[
              Text(
                'Questa build non ha un valore per:',
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 8),
              for (final key in missingKeys) Text(key, style: code),
              const SizedBox(height: 24),
            ],
            if (flavor != null) ...[
              Text(
                'APP_ENV non corrisponde al flavor $flavor',
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
            ],
            Text(
              "Costruisci l'app con un workflow delle Actions:",
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 8),
            for (final workflow in ConfigErrorApp.buildWorkflows)
              Text(workflow, style: code),
            const SizedBox(height: 24),
            Text(
              "La configurazione arriva dal secret dell'environment:",
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 8),
            Text(ConfigErrorApp.configSecret, style: code),
          ],
        ),
      ),
    );
  }
}
