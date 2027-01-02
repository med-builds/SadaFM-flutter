import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sadafm_mobile/design_system/expressive_navigation.dart';
import 'package:sadafm_mobile/features/chats/presentation/providers/dm_providers.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/presentation/screens/live_dm_inbox_screen.dart';
import 'package:sadafm_mobile/features/chats/presentation/screens/live_dm_thread_screen.dart';
import 'package:sadafm_mobile/features/chats/presentation/screens/dm_message_context_screen.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/live_in_room_banner.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/design_system/resume_gate.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_live_activity_provider.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/leave_live_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_session_sheet.dart';
import 'package:sadafm_mobile/features/auth/presentation/widgets/account_gate.dart';
import 'package:sadafm_mobile/features/discovery/presentation/screens/live_discovery_screen.dart';
import 'package:sadafm_mobile/layout/tab_scaffold.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/create_room_sheet.dart';
import 'package:sadafm_mobile/features/rooms/presentation/screens/live_room_screen.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/people/presentation/screens/member_directory_screen.dart';
import 'package:sadafm_mobile/features/people/presentation/providers/member_directory.dart';
import 'package:sadafm_mobile/features/people/models/member_page.dart';
import 'package:sadafm_mobile/features/profile/presentation/screens/account_profile_screen.dart';
import 'package:sadafm_mobile/features/profile/presentation/screens/notebook_screen.dart';
import 'package:sadafm_mobile/features/achievements/presentation/screens/earned_badges_screen.dart';
import 'package:sadafm_mobile/features/achievements/presentation/providers/earned_badges.dart';
import 'package:sadafm_mobile/features/notifications/presentation/screens/live_alerts_screen.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';
import 'package:sadafm_mobile/features/settings/presentation/screens/account_settings_screen.dart';
import 'package:sadafm_mobile/features/settings/presentation/widgets/account_preferences_form.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';

import 'package:sadafm_mobile/features/connections/presentation/screens/blocked_members_screen.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';
import 'package:sadafm_mobile/features/profile/presentation/screens/public_member_screen.dart';

const _mainTabPaths = {'/rooms', '/people', '/chats', '/alerts', '/profile'};

/// Defense in depth for push taps: pushLocation already builds only these
/// shapes, but the app re-validates before navigating so a future payload
/// change can never route to an arbitrary location.
bool isValidPushLocation(String location) {
  if (location == '/alerts') return true;
  final chat = RegExp(
    r'^/chat/[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );
  return chat.hasMatch(location);
}

final liveRouterProvider = Provider((ref) {
  final router = GoRouter(
    restorationScopeId: 'sadafm_router',
    initialLocation: '/rooms',
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: Text(context.l.pageNotFound)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: Space.md,
            children: [
              const Icon(Icons.explore_off_outlined, size: 48),
              Text(context.l.pageNotFoundBody, textAlign: TextAlign.center),
              FilledButton(
                onPressed: () => context.go('/rooms'),
                child: Text(context.l.backToRooms),
              ),
            ],
          ),
        ),
      ),
    ),
    routes: [
      ShellRoute(
        restorationScopeId: 'live_account_shell',
        pageBuilder: (c, s, child) => MaterialPage<void>(
          restorationId: 'live_account_shell_page',
          child: DisplayFeatureSubScreen(
            child: AccountGate(
              child: _LiveFrame(path: s.uri.path, child: child),
            ),
          ),
        ),
        routes: [
          StatefulShellRoute.indexedStack(
            restorationScopeId: 'live_navigation',
            pageBuilder: (c, s, shell) => MaterialPage<void>(
              restorationId: 'live_navigation_page',
              child: _LiveTabs(shell),
            ),
            branches: [
              for (final (path, screen, restorationScopeId)
                  in <(String, Widget, String)>[
                    ('/rooms', const LiveDiscoveryScreen(), 'rooms_tab'),
                    ('/people', const MemberDirectoryScreen(), 'people_tab'),
                    ('/chats', const LiveDmInboxScreen(), 'chats_tab'),
                    ('/alerts', const LiveAlertsScreen(), 'alerts_tab'),
                    ('/profile', const AccountProfileScreen(), 'profile_tab'),
                  ])
                StatefulShellBranch(
                  restorationScopeId: restorationScopeId,
                  routes: [GoRoute(path: path, builder: (c, s) => screen)],
                ),
            ],
          ),
          GoRoute(
            path: '/chat/:id',
            builder: (_, state) {
              final entry = state.extra;
              return LiveDmThreadScreen(
                state.pathParameters['id']!,
                greeting: entry is DmGreetingEntry ? entry : null,
              );
            },
          ),
          GoRoute(
            path: '/chat/:id/message/:messageId',
            builder: (c, s) => DmMessageContextScreen(
              conversationId: s.pathParameters['id']!,
              messageId: s.pathParameters['messageId']!,
            ),
          ),
          GoRoute(
            path: '/room/:id',
            pageBuilder: (c, s) => sadaRoomPage(
              context: c,
              restorationId: 'room-${s.pathParameters['id']}',
              child: LiveRoomScreen(
                s.pathParameters['id']!,
                resumeOnly:
                    s.uri.queryParameters['resume'] == '1' ||
                    s.extra is _RoomEntry,
                openActivity:
                    s.extra == _RoomEntry.resumeActivity ||
                    s.extra == _RoomEntry.resumePoll,
                openPoll: s.extra == _RoomEntry.resumePoll,
              ),
            ),
          ),
          GoRoute(
            path: '/active-room',
            builder: (c, s) => _LiveActivityEntry(
              token: s.uri.queryParameters['session'],
              leave: s.uri.queryParameters['action'] == 'leave',
              openActivity: const {
                'turn',
                'activity',
              }.contains(s.uri.queryParameters['action']),
              requestedKind: s.uri.queryParameters['action'] == 'activity'
                  ? s.uri.queryParameters['kind'] ?? ''
                  : null,
              key: ValueKey(s.uri),
            ),
          ),
          GoRoute(
            path: '/profile/notebook',
            builder: (c, s) => const NotebookScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (c, s) => const AccountSettingsScreen(),
          ),
          for (final section in SettingsCategory.values)
            GoRoute(
              path: '/settings/${section.name}',
              builder: (c, s) => AccountSettingsScreen(category: section),
            ),
          GoRoute(
            path: '/achievements',
            builder: (c, s) => const EarnedBadgesScreen(),
          ),
          GoRoute(
            path: '/people/:id',
            builder: (_, state) {
              final id = state.pathParameters['id']!;
              final seed = state.extra;
              return PublicMemberScreen(
                id,
                key: ValueKey(id),
                preview: seed is MemberSummary && seed.id == id ? seed : null,
              );
            },
          ),
          GoRoute(
            path: '/blocks',
            builder: (c, s) => const BlockedMembersScreen(),
          ),
          for (final list in ['following', 'followers'])
            GoRoute(
              path: '/$list',
              builder: (c, s) => MemberDirectoryScreen(list: list),
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

enum _RoomEntry { resumeOnly, resumeActivity, resumePoll }

/// Card/banner -> room entry. A Hero/container transform is unsafe here:
/// the room session outlives the route and the same room can be entered
/// from a card, the banner, a push link or Live Activity, so there is no
/// single source element to fly. Instead Android/web get an emphasized
/// fade-through with a slight scale-up (the room grows out of the list),
/// reversing on pop/minimize so back and predictive-back stay consistent
/// (TransitionRoute drives the same animation backwards). Apple
/// platforms keep the native Cupertino transition and interactive
/// swipe-back. Reduce Motion collapses to a short dissolve.
Page<void> sadaRoomPage({
  required BuildContext context,
  required Widget child,
  String? restorationId,
}) {
  final platform = Theme.of(context).platform;
  if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
    return MaterialPage<void>(restorationId: restorationId, child: child);
  }
  final reduceMotion = SadaMotion.shouldReduceMotion(context);
  return CustomTransitionPage<void>(
    restorationId: restorationId,
    transitionDuration: reduceMotion
        ? const Duration(milliseconds: 150)
        : const Duration(milliseconds: 350),
    reverseTransitionDuration: reduceMotion
        ? const Duration(milliseconds: 150)
        : SadaMotion.standard + const Duration(milliseconds: 50),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: SadaMotion.emphasizedDecelerate,
        reverseCurve: SadaMotion.emphasizedAccelerate,
      );
      if (SadaMotion.shouldReduceMotion(context)) {
        return FadeTransition(opacity: curved, child: child);
      }
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          // Fade-through: content arrives after the first beat instead
          // of crossfading two full screens at once.
          curve: const Interval(0.15, 1, curve: SadaMotion.standardDecelerate),
          reverseCurve: const Interval(
            0,
            0.85,
            curve: SadaMotion.standardAccelerate,
          ),
        ),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        ),
      );
    },
    child: child,
  );
}

/// An expired or externally constructed URL can never join, unmute or end a
/// room. The session token resolves only against the currently owned audio.
class _LiveActivityEntry extends ConsumerStatefulWidget {
  const _LiveActivityEntry({
    required this.token,
    required this.leave,
    required this.openActivity,
    this.requestedKind,
    super.key,
  });
  final String? token, requestedKind;
  final bool leave, openActivity;
  @override
  ConsumerState<_LiveActivityEntry> createState() => _LiveActivityEntryState();
}

class _LiveActivityEntryState extends ConsumerState<_LiveActivityEntry> {
  bool _scheduled = false;

  Future<void> _open(LiveVoice voice) async {
    if (!mounted) return;
    final activity = ref.read(roomLiveActivityProvider);
    String? activeId() => voice.connected || voice.reconnecting
        ? activity.resolve(voice, widget.token)
        : null;
    final id = activeId();
    if (id == null) {
      context.go('/rooms');
      return;
    }
    if (widget.leave && voice.fresh && !voice.busy) {
      final me = ref.read(memberProfileProvider).asData?.value?.id;
      if (me != null) {
        final confirmed = await confirmRoomSessionAction(
          context,
          voice,
          context.l.leaveConfirm,
          action: context.l.leave,
        );
        if (!mounted) return;
        if (confirmed && activeId() == id) {
          await leaveLiveRoom(
            context,
            voice,
            me,
            stillCurrent: () => activeId() == id,
          );
        }
      }
    }
    if (!mounted) return;
    if (activeId() == id) {
      final status = voice.roomLiveActivityStatus;
      // Old turn links keep their original behavior. Typed links can only
      // focus the same currently confirmed actionable kind, never mutate it.
      final matches =
          widget.openActivity &&
          status != null &&
          (widget.requestedKind == null
              ? status.phase == RoomLiveActivityPhase.yourTurn
              : (status.phase == RoomLiveActivityPhase.yourTurn ||
                        status.phase ==
                            RoomLiveActivityPhase.activityResponse) &&
                    status.activityKind?.name == widget.requestedKind);
      context.go(
        '/room/${Uri.encodeComponent(id)}?resume=1',
        extra: matches
            ? status.activityKind == RoomLiveActivityKind.poll
                  ? _RoomEntry.resumePoll
                  : _RoomEntry.resumeActivity
            : _RoomEntry.resumeOnly,
      );
    } else {
      context.go('/rooms');
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = ref.watch(liveVoiceProvider);
    if (!_scheduled) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_open(voice)),
      );
    }
    return const Center(child: SadaLoadingIndicator());
  }
}

class _LiveFrame extends ConsumerStatefulWidget {
  const _LiveFrame({required this.path, required this.child});
  final String path;
  final Widget child;
  @override
  ConsumerState<_LiveFrame> createState() => _FrameState();
}

class _FrameState extends ConsumerState<_LiveFrame> {
  late final AppLifecycleListener lifecycle;
  Timer? _alertsRefreshTimer, _profileRefreshTimer;
  // Resume invalidations are elapsed-gated (30s): brief backgroundings
  // (notification shade, app-switcher peek) do not refetch everything.
  // Voice/bluetooth refresh on resume stays ungated.
  final _resumeGate = SadaResumeGate();

  void _queueProfileRefresh() {
    if (widget.path != '/profile') return;
    _profileRefreshTimer ??= Timer(const Duration(milliseconds: 200), () {
      _profileRefreshTimer = null;
      if (mounted && widget.path == '/profile') {
        unawaited(
          ref.read(memberProfileProvider.notifier).refreshSocialStats(),
        );
      }
    });
  }

  void _refreshVisibleProfileContent() {
    _queueProfileRefresh();
    if (widget.path == '/rooms') {
      unawaited(
        ref.read(memberProfileProvider.notifier).refreshDailyDiscovery(),
      );
    }
  }

  void _refreshAlerts() {
    _alertsRefreshTimer?.cancel();
    _alertsRefreshTimer = null;
    ref.invalidate(inboxPageProvider);
    ref.invalidate(unreadCountProvider);
  }

  @override
  void initState() {
    super.initState();
    // The shell mounts on freshly loaded data; a resume right after
    // mount is gated like one right after a refresh.
    _resumeGate.markRefreshed();
    lifecycle = AppLifecycleListener(
      onPause: () => unawaited(ref.read(liveVoiceProvider).suspendMicrophone()),
      onResume: () {
        final voice = ref.read(liveVoiceProvider);
        unawaited(voice.refreshBluetoothPermission());
        unawaited(
          voice.refresh().then((_) {
            if (!mounted || !identical(ref.read(liveVoiceProvider), voice)) {
              return;
            }
            ref.read(roomLiveActivityProvider).resume(voice);
          }),
        );
        if (!_resumeGate.shouldRefresh()) return;
        _resumeGate.markRefreshed();
        ref.invalidate(liveDirectoryProvider);
        ref.invalidate(inboxEventsProvider);
        ref.read(memberRelationshipChangesProvider.notifier).clear();
        ref.invalidate(memberRelationshipProvider);
        _refreshAlerts();
        ref.invalidate(dmUnreadProvider);
        ref.invalidate(dmInboxProvider);
        ref.invalidate(memberPageProvider);
        ref.invalidate(publicMemberLiveRoomProvider);
        ref.invalidate(accountPreferencesProvider);
        ref.invalidate(earnedProgressProvider);
        _refreshVisibleProfileContent();
      },
    );
  }

  @override
  void didUpdateWidget(_LiveFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final path = widget.path;
    if (oldWidget.path == path) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.path == path) _refreshVisibleProfileContent();
    });
    if ((path != '/profile' && path != '/achievements') ||
        !ref.read(earnedProgressProvider.exists)) {
      return;
    }
    // Profile tabs stay mounted. Reconcile the next time progress is visible
    // instead of issuing a request for every room or speaking event.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.path == path &&
          ref.read(earnedProgressProvider.exists) &&
          !ref.read(earnedProgressProvider).isLoading) {
        ref.invalidate(earnedProgressProvider);
      }
    });
  }

  @override
  void dispose() {
    _alertsRefreshTimer?.cancel();
    _profileRefreshTimer?.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    ref.listen(inboxEventsProvider, (_, event) {
      final signal = event.asData?.value;
      if (signal == null) return;
      if (signal.dmEvent case final dm?) {
        if (![
          'DM_TYPING',
          'DM_READ',
          'DM_REACTION_UPDATED',
        ].contains(dm.name)) {
          ref.invalidate(dmUnreadProvider);
          ref.invalidate(dmInboxProvider);
        }
        return;
      }
      final id = signal.actorId;
      if (id != null) {
        ref.read(memberRelationshipChangesProvider.notifier).confirm(id, (
          following: signal.following!,
          followsMe: signal.followsMe!,
        ));
        ref.invalidate(publicMemberProvider(id));
        ref.invalidate(publicMemberLiveRoomProvider(id));
        ref.invalidate(memberPageProvider);
        _queueProfileRefresh();
      } else {
        if (signal.refresh) {
          ref.read(memberRelationshipChangesProvider.notifier).clear();
          ref.invalidate(memberRelationshipProvider);
          ref.invalidate(dmUnreadProvider);
          ref.invalidate(dmInboxProvider);
          _refreshAlerts();
          _queueProfileRefresh();
        } else {
          // Keep the window anchored to the first arrival so a sustained
          // burst cannot postpone reconciliation indefinitely.
          _alertsRefreshTimer ??= Timer(
            const Duration(milliseconds: 200),
            _refreshAlerts,
          );
        }
      }
    });
    final voice = ref.watch(liveVoiceProvider);
    return Scaffold(
      // The tab scaffold owns keyboard insets; a second resize here hides
      // those insets from native tabs and the discovery action.
      resizeToAvoidBottomInset: !_mainTabPaths.contains(widget.path),
      body: Column(
        children: [
          Expanded(child: widget.child),
          if (!_mainTabPaths.contains(widget.path))
            LiveInRoomBanner(
              voice: voice,
              path: widget.path,
              compact:
                  widget.path.startsWith('/chat/') ||
                  MediaQuery.viewInsetsOf(c).bottom > 0,
            ),
        ],
      ),
    );
  }
}

class _LiveTabs extends ConsumerStatefulWidget {
  const _LiveTabs(this.shell);
  final StatefulNavigationShell shell;

  @override
  ConsumerState<_LiveTabs> createState() => _LiveTabsState();
}

class _LiveTabsState extends ConsumerState<_LiveTabs> {
  bool _creating = false;
  bool _voiceBusy = false;
  // Last known badge counts: while a count is unknown (loading/error
  // with no value yet) destinations keep showing these instead of
  // flashing to zero; SadaTabScaffold does the same for the native bar.
  int _lastUnread = 0;
  int _lastUnreadChats = 0;
  LiveVoice? _observedVoice;

  void _observeVoice(LiveVoice voice) {
    if (identical(_observedVoice, voice)) return;
    _observedVoice?.removeListener(_onVoiceChanged);
    _observedVoice = voice;
    _voiceBusy = voice.busy;
    voice.addListener(_onVoiceChanged);
  }

  // Do not repaint all five tab controls for speaking or comment events.
  void _onVoiceChanged() {
    final busy = _observedVoice?.busy ?? false;
    if (!mounted || busy == _voiceBusy) return;
    setState(() => _voiceBusy = busy);
  }

  @override
  void dispose() {
    _observedVoice?.removeListener(_onVoiceChanged);
    super.dispose();
  }

  Future<void> _startRoom(BuildContext context, LiveVoice voice) async {
    if (_creating || voice.busy) return;
    setState(() => _creating = true);
    try {
      final id = await showCreateRoomSheet(
        context,
        allowRoomSwitch: true,
        initialLanguage: ref
            .read(accountPreferencesProvider)
            .asData
            ?.value
            .roomLanguages
            ?.firstOrNull,
      );
      if (id != null && context.mounted) {
        // Restore the original branch underneath the immersive room route.
        unawaited(context.push<void>('/room/${Uri.encodeComponent(id)}'));
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final unreadState = ref.watch(
      unreadCountProvider.select(
        (value) => (known: value.hasValue, count: value.value ?? 0),
      ),
    );
    final unreadChatsState = ref.watch(
      dmUnreadProvider.select(
        (value) => (known: value.hasValue, count: value.value ?? 0),
      ),
    );
    if (unreadState.known) _lastUnread = unreadState.count;
    if (unreadChatsState.known) _lastUnreadChats = unreadChatsState.count;
    final unread = _lastUnread;
    final unreadChats = _lastUnreadChats;
    final voice = ref.watch(liveVoiceProvider);
    _observeVoice(voice);
    final profile = ref.watch(memberProfileProvider).asData?.value;
    final imageOrigin = Uri.tryParse(
      ref.watch(configurationProvider).userOrigin,
    );
    final avatar = profile?.avatarUrl == null
        ? null
        : PersonAvatar(
            profile!.name,
            radius: 12,
            imageOrigin: imageOrigin,
            imageUrl: profile.avatarUrl,
          );
    final alertBadge = unread > 0 ? c.l.navUnreadAlerts(unread) : null;
    Widget alerts(IconData icon) => sadaNavigationBadge(c, icon, unread);
    final items =
        <({String label, String? hint, Widget icon, Widget selectedIcon})>[
          (
            label: c.l.rooms,
            hint: null,
            icon: const Icon(Icons.graphic_eq),
            selectedIcon: const Icon(Icons.graphic_eq),
          ),
          (
            label: c.l.people,
            hint: null,
            icon: const Icon(Icons.people_outline),
            selectedIcon: const Icon(Icons.people),
          ),
          (
            label: c.l.chats,
            hint: unreadChats > 0 ? '${c.l.unread}: $unreadChats' : null,
            icon: sadaNavigationBadge(
              c,
              Icons.chat_bubble_outline,
              unreadChats,
              communication: true,
            ),
            selectedIcon: sadaNavigationBadge(
              c,
              Icons.chat_bubble,
              unreadChats,
              communication: true,
            ),
          ),
          (
            label: c.l.alerts,
            hint: alertBadge,
            icon: alerts(Icons.notifications_none),
            selectedIcon: alerts(Icons.notifications),
          ),
          (
            label: c.l.profile,
            hint: null,
            icon: avatar ?? const Icon(Icons.person_outline),
            selectedIcon: avatar ?? const Icon(Icons.person),
          ),
        ];
    final shell = widget.shell;
    void select(int index) {
      if (index != shell.currentIndex) shell.goBranch(index);
    }

    return SadaTabScaffold(
      body: shell,
      destinations: items,
      selectedIndex: shell.currentIndex,
      onSelect: select,
      chatBadge: unreadChats,
      alertBadge: unread,
      chatBadgeKnown: unreadChatsState.known,
      alertBadgeKnown: unreadState.known,
      createLabel: c.l.createRoom,
      onCreate: _creating || _voiceBusy ? null : () => _startRoom(c, voice),
      roomBar: (compact, includeBottomInset) => LiveInRoomBanner(
        voice: voice,
        compact: compact,
        includeBottomInset: includeBottomInset,
      ),
    );
  }
}
