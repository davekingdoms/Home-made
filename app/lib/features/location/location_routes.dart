import 'package:go_router/go_router.dart';
import 'package:homemade/features/location/location_screen.dart';

/// Location (A11): the last step of the first start, once per device. A
/// screen of the startup gate, never a destination.
RouteBase locationRoute() => GoRoute(
  path: '/location',
  builder: (context, state) => const LocationScreen(),
);
