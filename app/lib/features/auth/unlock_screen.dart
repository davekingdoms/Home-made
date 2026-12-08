import 'dart:math' as math;

import 'package:homemade/design/app_logo.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Text of the main button of A1.
const unlockLabel = 'Sblocca';

/// Unlock (A1, `docs/spec/accesso.md`, section 2): logo, name of the app,
/// "Sblocca per continuare"; at the bottom only "Sblocca", which asks the
/// system again. No other action before the unlock: the account is left
/// from the settings (I2), after it.
///
/// It only draws: the unlock shield decides when it shows and what
/// "Sblocca" does. [unlocking] disables it while the request of the system
/// is open.
class UnlockScreen extends StatelessWidget {
  const new({required this.onUnlock, this.unlocking = false, super.key});

  /// Share of the height of the screen above the logo: 200 dp on a phone
  /// 844 dp high, about a quarter.
  static const double topShare = 200 / 844;

  /// Least room between the status bar and the logo, on short screens.
  static const double minTopSpace = 48;

  /// Size of the logo.
  static const double logoSize = 88;

  /// Height of "Sblocca".
  static const double unlockButtonHeight = 56;

  /// Room between "Sblocca" and the gesture bar.
  static const double _bottomMargin = AppSpacing.xl;

  final VoidCallback onUnlock;
  final bool unlocking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final insets = MediaQuery.paddingOf(context);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final top = math.max(
            constraints.maxHeight * topShare,
            insets.top + minTopSpace,
          );
          return CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.screenMargin + insets.left,
                    top,
                    AppSpacing.screenMargin + insets.right,
                    insets.bottom + _bottomMargin,
                  ),
                  child: ContentColumn(
                    child: Column(
                      children: [
                        const AppLogo(size: logoSize),
                        const SizedBox(height: AppSpacing.md),
                        Semantics(
                          header: true,
                          child: Text(
                            'Home-made',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineMedium,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Sblocca per continuare',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        const SizedBox(height: AppSpacing.sectionGap),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: const ButtonStyle(
                              minimumSize: WidgetStatePropertyAll(
                                Size.fromHeight(unlockButtonHeight),
                              ),
                            ),
                            onPressed: unlocking ? null : onUnlock,
                            icon: const Icon(Symbols.fingerprint_rounded),
                            label: const Text(unlockLabel),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
