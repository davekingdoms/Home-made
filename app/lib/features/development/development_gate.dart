import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_features.dart';
import 'package:material_ui/material_ui.dart';

/// A screen of a feature still being built: with it off, also when it goes
/// off while the screen is open, the app goes to the hub. A link can open
/// the app straight here, so the choice of the household is read once
/// before leaving.
class DevelopmentGate extends ConsumerStatefulWidget {
  const new({required this.feature, required this.child, super.key});

  final DevelopmentFeature feature;
  final Widget child;

  @override
  ConsumerState<DevelopmentGate> createState() => _DevelopmentGateState();
}

class _DevelopmentGateState extends ConsumerState<DevelopmentGate> {
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider does not change while building.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  Future<void> _check() async {
    if (!mounted) return;
    if (!_on) await ref.read(developmentFeaturesProvider.notifier).refresh();
    if (!mounted) return;
    setState(() => _checking = false);
    _leaveIfOff();
  }

  bool get _on =>
      ref.read(developmentFeaturesProvider).contains(widget.feature);

  void _leaveIfOff() {
    if (mounted && !_checking && !_on) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(developmentFeaturesProvider, (_, _) => _leaveIfOff());
    final on = ref.watch(developmentFeaturesProvider).contains(widget.feature);
    return on ? widget.child : const Scaffold();
  }
}
