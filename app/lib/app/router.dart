import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/broadcast/presentation/pages/broadcast_channels_page.dart';
import '../features/broadcast/presentation/pages/broadcast_room_page.dart';
import '../features/call/presentation/pages/call_page.dart';
import '../features/call/presentation/pages/dial_page.dart';
import '../features/call/presentation/pages/incoming_page.dart';
import '../features/contacts/presentation/pages/add_contact_page.dart';
import '../features/debug/presentation/pages/debug_page.dart';
import '../features/home/presentation/pages/home_page.dart';
import '../features/onboarding/presentation/pages/onboarding_page.dart';
import '../features/settings/presentation/pages/settings_page.dart';
import 'config/app_config.dart';

/// Application router factory with flavor guards and route definitions.
GoRouter createRouter(AppConfig config) {
  return GoRouter(
    initialLocation: '/home',
    routes: <RouteBase>[
      GoRoute(
        path: '/onboarding',
        builder: (BuildContext context, GoRouterState state) =>
            const OnboardingPage(),
      ),
      GoRoute(
        path: '/home',
        builder: (BuildContext context, GoRouterState state) =>
            const HomePage(),
      ),
      GoRoute(
        path: '/contacts/add',
        builder: (BuildContext context, GoRouterState state) =>
            const AddContactPage(),
      ),
      GoRoute(
        path: '/broadcast',
        builder: (BuildContext context, GoRouterState state) =>
            const BroadcastChannelsPage(),
      ),
      GoRoute(
        path: '/broadcast/room',
        builder: (BuildContext context, GoRouterState state) =>
            const BroadcastRoomPage(),
      ),
      GoRoute(
        path: '/dial/:contactId',
        builder: (BuildContext context, GoRouterState state) {
          final String contactId = state.pathParameters['contactId'] ?? '';
          return DialPage(contactId: contactId);
        },
      ),
      GoRoute(
        path: '/incoming',
        builder: (BuildContext context, GoRouterState state) =>
            const IncomingPage(),
      ),
      GoRoute(
        path: '/call',
        builder: (BuildContext context, GoRouterState state) =>
            const CallPage(),
      ),
      GoRoute(
        path: '/settings',
        builder: (BuildContext context, GoRouterState state) =>
            const SettingsPage(),
      ),
      GoRoute(
        path: '/debug',
        redirect: (BuildContext context, GoRouterState state) {
          // Debug page is accessible in dev flavor only.
          if (!config.flavor.isDev) {
            return '/home';
          }
          return null;
        },
        builder: (BuildContext context, GoRouterState state) =>
            const DebugPage(),
      ),
    ],
  );
}
