import 'package:go_router/go_router.dart';
import 'package:observability_flutter/observability_flutter.dart';

import 'screens/home.dart';
import 'screens/settings.dart';
import '../src/services/injection.dart';
import '../src/services/settings.dart';

final router = GoRouter(
  initialLocation: '/',
  observers: [ObservabilityNavigatorObserver()],
  routes: [
    GoRoute(
      path: '/',
      name: 'home',
      builder: (context, state) => const Home(),
    ),
    GoRoute(
      path: '/settings',
      name: 'settings',
      builder: (context, state) => SettingsScreen(
        settings: getIt<SettingsService>(),
        observability:
            getIt.isRegistered<Observability>() ? getIt<Observability>() : null,
      ),
    ),
  ],
);
