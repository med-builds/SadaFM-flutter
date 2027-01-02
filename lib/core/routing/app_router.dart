import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/dpop_auth_service.dart';
import '../config/app_config.dart';
import '../../features/auth/presentation/screens/sign_in_screen.dart';
import '../../features/dm/presentation/screens/chats_screen.dart';
import '../../features/dm/presentation/screens/conversation_screen.dart';
import '../../features/notifications/presentation/screens/notifications_screen.dart';
import '../../features/people/data/users_api.dart';
import '../../features/people/presentation/screens/people_screen.dart';
import '../../features/people/presentation/screens/public_profile_screen.dart';
import '../../features/profile/presentation/screens/account_settings_screen.dart';
import '../../features/profile/presentation/screens/achievements_screen.dart';
import '../../features/profile/presentation/screens/connections_screen.dart';
import '../../features/profile/presentation/screens/edit_profile_screen.dart';
import '../../features/profile/presentation/screens/notebook_screen.dart';
import '../../features/profile/presentation/screens/onboarding_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/public/presentation/screens/about_screen.dart';
import '../../features/public/presentation/screens/privacy_policy_screen.dart';
import '../../features/room/presentation/screens/live_room_screen.dart';
import '../../features/rooms/presentation/screens/rooms_screen.dart';
import '../../features/shell/presentation/screens/app_shell_screen.dart';

/// Holds the active LiveKit room ID so `/room` resumes it (mirrors `LiveRoomStore.resumeRoomId()`).
final class ActiveRoomIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setRoomId(String? roomId) => state = roomId;
}

final activeRoomIdProvider = NotifierProvider<ActiveRoomIdNotifier, String?>(
  ActiveRoomIdNotifier.new,
);

final class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

/// 1:1 route tree matching `SadaFM-frontend/src/app/app.routes.ts` for Universal Links.
/// Zero `PlaceholderScreen` routes remain.
final appRouterProvider = Provider<GoRouter>((ref) {
  final config = ref.watch(appConfigProvider);
  final refreshNotifier = _RouterRefreshNotifier();

  ref
    ..listen<AuthSessionState>(authSessionProvider, (_, __) {
      refreshNotifier.trigger();
    })
    ..listen<bool>(needsOnboardingProvider, (_, __) {
      refreshNotifier.trigger();
    })
    ..onDispose(refreshNotifier.dispose);

  final router = GoRouter(
    initialLocation: '/rooms',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final session = ref.read(authSessionProvider);
      final path = state.uri.path;
      final isAuthRoute = path == '/sign-in';
      final isPublicRoute = path == '/about' || path == '/privacy';
      final isOnboardingRoute = path == '/onboarding';
      final needsOnboarding = ref.read(needsOnboardingProvider);

      if (!session.isAuthenticated && !isAuthRoute && !isPublicRoute) {
        return '/sign-in?redirect=${Uri.encodeComponent(state.uri.toString())}';
      }
      if (session.isAuthenticated &&
          needsOnboarding &&
          !isOnboardingRoute &&
          !isPublicRoute) {
        return '/onboarding';
      }
      if (session.isAuthenticated && !needsOnboarding && isOnboardingRoute) {
        return '/rooms';
      }
      if (session.isAuthenticated && isAuthRoute) {
        final target = state.uri.queryParameters['redirect'];
        final uri = target == null ? null : Uri.tryParse(target);
        return (uri != null &&
                !uri.hasScheme &&
                !uri.hasAuthority &&
                uri.path.startsWith('/') &&
                uri.path != '/sign-in')
            ? target!
            : '/rooms';
      }
      if (!config.messagingEnabled && path.startsWith('/chats')) {
        return '/rooms';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/sign-in',
        builder: (context, state) => const SignInScreen(),
      ),
      GoRoute(path: '/about', builder: (context, state) => const AboutScreen()),
      GoRoute(
        path: '/privacy',
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/rooms/:id',
        redirect: (context, state) => '/room/${state.pathParameters['id']}',
      ),
      GoRoute(
        path: '/room',
        redirect: (context, state) {
          final resumeId = ref.read(activeRoomIdProvider);
          return resumeId != null ? '/room/$resumeId' : '/rooms';
        },
      ),
      GoRoute(
        path: '/room/:id',
        builder: (context, state) =>
            LiveRoomScreen(roomId: state.pathParameters['id']!),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShellScreen(
            navigationShell: navigationShell,
            messagingEnabled: config.messagingEnabled,
          );
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/rooms',
                builder: (context, state) => const RoomsScreen(),
              ),
            ],
          ),
          if (config.messagingEnabled)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/chats',
                  builder: (context, state) => const ChatsScreen(),
                  routes: [
                    GoRoute(
                      path: ':conversationId',
                      builder: (context, state) => ConversationScreen(
                        conversationId: state.pathParameters['conversationId']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/people',
                builder: (context, state) => const PeopleScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (context, state) => PublicProfileScreen(
                      userId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/notifications',
                builder: (context, state) => const NotificationsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (context, state) => const EditProfileScreen(),
                  ),
                  GoRoute(
                    path: 'achievements',
                    builder: (context, state) => const AchievementsScreen(),
                  ),
                  GoRoute(
                    path: 'notebook',
                    builder: (context, state) => const NotebookScreen(),
                  ),
                  GoRoute(
                    path: 'connections',
                    builder: (context, state) => ConnectionsScreen(
                      initialList: ConnectionListType.fromWire(
                        state.uri.queryParameters['list'],
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'account',
                    builder: (context, state) => const AccountSettingsScreen(),
                    routes: [
                      GoRoute(
                        path: ':section',
                        builder: (context, state) => AccountSectionScreen(
                          section: state.pathParameters['section'] ?? 'account',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
