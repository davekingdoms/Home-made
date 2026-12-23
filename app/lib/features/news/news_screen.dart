import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/router/screen_catalog.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/news/news.dart';
import 'package:homemade/features/settings/settings_parts.dart';
import 'package:homemade/features/startup/startup_gate.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_ui/material_ui.dart';

/// Path of the news shown once after an update, a step of the startup. Like
/// the startup screen it is not in the inventory: from Info the news have
/// their own screen (I12.1).
const newsPath = '/news';

/// Texts of the news after an update.
const newsIntro = "Ecco cosa c'è di nuovo in Home-made.";
const newsContinueLabel = 'Continua';
const newsLaterText = 'Le ritrovi in Impostazioni, Info.';

RouteBase newsRoute() => GoRoute(
  path: newsPath,
  builder: (context, state) => const UpdateNewsScreen(),
);

/// The news not seen yet on this device (`docs/spec/novita.md`): the last
/// step of the startup, after an update that brings some. "Continua" and
/// back end the step, and the same news never show again.
class UpdateNewsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<UpdateNewsScreen> createState() => _UpdateNewsScreenState();
}

class _UpdateNewsScreenState extends ConsumerState<UpdateNewsScreen> {
  /// Read once: they stay while the screen goes away.
  late final List<NewsEntry> _entries = unseenNews(
    ref.read(newsProvider),
    seen: ref.read(startupGateProvider).newsSeen,
  );

  void _done() => unawaited(ref.read(startupGateProvider).newsRead());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.screenMargin,
                    AppSpacing.xxl,
                    AppSpacing.screenMargin,
                    AppSpacing.md,
                  ),
                  child: ContentColumn(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xxs,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppSpacing.xs,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  screenByCode('I12.1').title,
                                  style: theme.textTheme.headlineMedium,
                                ),
                              ),
                              Text(
                                newsIntro,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ..._newsByVersion(_entries),
                        const SettingsNote(newsLaterText),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenMargin,
                  AppSpacing.xs,
                  AppSpacing.screenMargin,
                  AppSpacing.md,
                ),
                // As tall as its child: the list takes the rest.
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.maxContentWidth,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _done,
                        child: const Text(newsContinueLabel),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Novità (I12.1), from Info: every news of the app, version by version.
class NewsScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsPage(
    title: screenByCode('I12.1').title,
    children: _newsByVersion(ref.watch(newsProvider)),
  );
}

/// The [entries] in a card for each version, under its title.
List<Widget> _newsByVersion(List<NewsEntry> entries) {
  final versions = <String, List<NewsEntry>>{};
  for (final entry in entries) {
    versions.putIfAbsent(entry.version, () => []).add(entry);
  }
  return [
    for (final MapEntry(key: version, value: entries) in versions.entries) ...[
      SettingsGroupTitle('Versione $version'),
      SettingsCard(
        children: [
          for (final entry in entries)
            SettingsTile(
              icon: entry.icon,
              title: entry.title,
              subtitle: entry.text,
            ),
        ],
      ),
    ],
  ];
}
