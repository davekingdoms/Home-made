import 'package:go_router/go_router.dart';
import 'package:homemade/features/development/development_feature.dart';
import 'package:homemade/features/development/development_gate.dart';
import 'package:homemade/features/pets/condition_screen.dart';
import 'package:homemade/features/pets/pet_care_screen.dart';
import 'package:homemade/features/pets/pet_screen.dart';

/// Animali (M1) with the page of an animal (M2) and the one of a condition
/// (M3), only with the feature on
/// (`docs/spec/impostazioni.md`, I1).
RouteBase petCareRoute() => GoRoute(
  path: 'pets',
  builder: (context, state) => const DevelopmentGate(
    feature: DevelopmentFeature.pets,
    child: PetCareScreen(),
  ),
  routes: [
    GoRoute(
      path: ':petId',
      builder: (context, state) => DevelopmentGate(
        feature: DevelopmentFeature.pets,
        child: PetScreen(petId: state.pathParameters['petId']!),
      ),
      routes: [
        GoRoute(
          path: ':conditionId',
          builder: (context, state) => DevelopmentGate(
            feature: DevelopmentFeature.pets,
            child: ConditionScreen(
              petId: state.pathParameters['petId']!,
              conditionId: state.pathParameters['conditionId']!,
            ),
          ),
        ),
      ],
    ),
  ],
);
