import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/dm_open_button.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/people/presentation/providers/member_directory.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/language_matrix_section.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/match_reason_label.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_details_summary.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/member_identity_header.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/live_notifications_sheet.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_detail_labels.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_share_button.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/public_profile_presentation.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/presentation/providers/dm_providers.dart';
import 'package:sadafm_mobile/features/people/models/member_page.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';

class PublicMemberScreen extends ConsumerStatefulWidget {
  const PublicMemberScreen(this.id, {super.key, this.preview});
  final String id;
  final MemberSummary? preview;

  @override
  ConsumerState<PublicMemberScreen> createState() => _MemberState();
}

class _MemberState extends ConsumerState<PublicMemberScreen> {
  bool busy = false;
  Future<void> change({required bool block, required bool follow}) async {
    if (busy) return;
    final client = ref.read(userClientProvider);
    final memberId = widget.id;
    bool current() {
      if (!mounted || widget.id != memberId) return false;
      try {
        return identical(ref.read(userClientProvider), client);
      } catch (_) {
        return false;
      }
    }

    if (block) {
      final consent = await confirmAction(
        context,
        context.l.blockConfirm,
        description: context.l.blockEffect,
        action: context.l.block,
        isDestructive: true,
      );
      if (!consent || !current() || busy) return;
    }
    setState(() => busy = true);
    try {
      final actions = ref.read(memberRelationshipActionsProvider);
      if (block) {
        await actions.setBlocked(memberId, true);
      } else {
        await actions.setFollowing(memberId, follow);
      }
      if (mounted && current() && block) context.go('/people');
    } catch (e) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(requestMessage(context, e))));
      }
    } finally {
      if (mounted && current()) {
        ref.invalidate(memberPageProvider);
        ref.invalidate(blockedMembersProvider);
        ref.invalidate(publicMemberProvider(memberId));
        ref.invalidate(publicMemberLiveRoomProvider(memberId));
      }
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(publicMemberProvider(widget.id));
    final own = ref.watch(memberProfileProvider).asData?.value?.id == widget.id;
    final confirmed =
        !state.isLoading &&
        !state.hasError &&
        state.asData?.value.member.id == widget.id;
    final canShare = confirmed && canShareProfile(widget.id);
    final imageOrigin = Uri.parse(ref.watch(configurationProvider).userOrigin);
    final preview = widget.preview?.id == widget.id ? widget.preview : null;
    return PublicProfileFrame(
      share: canShare
          ? ProfileShareButton(widget.id, publicProfileActions: true)
          : null,
      onBlock: confirmed && !own
          ? () => change(block: true, follow: false)
          : null,
      busy: busy,
      children: state.when(
        skipLoadingOnRefresh: false,
        skipError: false,
        loading: () => [
          if (preview != null) ...[
            MemberIdentityHeader(
              name: preview.name,
              username: preview.username,
              avatarUrl: preview.avatarUrl,
              imageOrigin: imageOrigin,
              countryCode: preview.countryCode,
              spokenLanguages: preview.nativeLanguages,
              learningLanguages: preview.learningLanguages,
              compactPublic: true,
            ),
            const SizedBox(height: Space.md),
          ],
          const _ProfileSkeleton(),
        ],
        error: (error, _) => [
          RequestFeedback(
            error,
            () => ref.invalidate(publicMemberProvider(widget.id)),
            contextMessage: context.l.profileUnavailable,
          ),
        ],
        data: (value) {
          final member = value.member;
          if (!confirmed) return const <Widget>[];
          final numbers = MaterialLocalizations.of(context);
          final reasons = own
              ? null
              : member.matchExplanation?.reasons.where(
                  (reason) => matchReasonText(context, reason).isNotEmpty,
                );
          final reason =
              reasons
                  ?.where(
                    (reason) =>
                        reason.code == 'SHARED_INTERESTS' ||
                        reason.code == 'SHARED_OBJECTIVES',
                  )
                  .firstOrNull ??
              reasons?.firstOrNull;
          return [
            MemberIdentityHeader(
              name: member.name,
              username: member.username,
              avatarUrl: member.avatarUrl,
              imageOrigin: imageOrigin,
              countryCode: member.countryCode,
              spokenLanguages: member.nativeLanguages.isNotEmpty
                  ? member.nativeLanguages
                  : [
                      if (member.nativeLanguage.isNotEmpty)
                        member.nativeLanguage,
                    ],
              learningLanguages: member.learning,
              compactPublic: true,
              summary: DefaultTextStyle(
                style: context.text.bodySmall!.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
                child: Wrap(
                  spacing: Space.md,
                  runSpacing: Space.xs,
                  children: [
                    Text(
                      '${numbers.formatDecimal(value.followers)} ${context.l.followers}',
                    ),
                    if (member.socialStats case final stats?)
                      Text(
                        '${numbers.formatDecimal(stats.followingCount)} ${context.l.following}',
                      ),
                  ],
                ),
              ),
              actions: own
                  ? null
                  : _actions(
                      context,
                      member.id,
                      member.name,
                      member.nativeLanguages.isNotEmpty
                          ? member.nativeLanguages
                          : [
                              if (member.nativeLanguage.isNotEmpty)
                                member.nativeLanguage,
                            ],
                      value.following,
                      value.followsMe,
                    ),
            ),
            if (!own) _PublicLiveRoom(member.id),
            const SizedBox(height: Space.lg),
            LanguageMatrixSection(
              userId: member.id,
              readOnlyMatrix: member.languageMatrix,
            ),
            if (member.bio.trim().isNotEmpty) ...[
              const SizedBox(height: Space.lg),
              Semantics(
                header: true,
                child: Text(
                  context.l.aboutMe,
                  style: context.text.sectionTitle,
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(member.bio),
            ],
            if (reason != null) ...[
              const SizedBox(height: Space.md),
              MatchReasonLabel(reason),
            ],
            if (member.details.interests.isNotEmpty ||
                member.details.learningObjectives.isNotEmpty ||
                member.details.availability.isNotEmpty) ...[
              const SizedBox(height: Space.lg),
              ProfileDetailsSummary(member.details),
            ],
            if (member.createdAt case final date?) ...[
              const SizedBox(height: Space.xl),
              Text(
                context.l.memberSince(numbers.formatMonthYear(date)),
                textAlign: TextAlign.center,
                style: context.text.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
          ];
        },
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    String memberId,
    String name,
    List<String> spokenLanguages,
    bool following,
    bool followsMe,
  ) {
    final hasKnownChat = DmInboxTab.values.any((tab) {
      final inbox = dmInboxProvider((tab: tab, cursor: null));
      return ref.watch(inbox.exists) &&
          (ref
                  .watch(inbox)
                  .asData
                  ?.value
                  .page
                  .items
                  .any((chat) => chat.peerId == memberId) ??
              false);
    });
    return PublicProfileActions(
      primary: (style) => DmOpenButton(
        key: ValueKey(memberId),
        peerId: memberId,
        peerName: name,
        offerGreeting: true,
        peerSpokenLanguages: spokenLanguages,
        hasKnownChat: hasKnownChat,
        emphasized: true,
        emphasizedStyle: style,
      ),
      following: following,
      followsMe: followsMe,
      busy: busy,
      onToggleFollow: () => change(block: false, follow: !following),
      onLiveAlerts: () => showLiveNotificationsSurface(
        context,
        (_) => LiveNotificationsSheet(memberId: memberId, memberName: name),
      ),
    );
  }
}

class _PublicLiveRoom extends ConsumerWidget {
  const _PublicLiveRoom(this.memberId);

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = publicMemberLiveRoomProvider(memberId);
    final presence = ref.watch(provider);
    final directoryProvider = liveDirectoryProvider(null);
    final directoryState = ref.watch(directoryProvider);
    ref.listen(directoryProvider, (previous, next) {
      if (next.asData?.value.isSnapshot == true &&
          (previous?.hasValue == true || previous?.hasError == true)) {
        ref.invalidate(provider);
      }
    });
    final roomId = presence.isLoading || presence.hasError
        ? null
        : presence.asData?.value;
    if (roomId == null) return const SizedBox.shrink();

    final directory = directoryState.value;
    if (directory?.closedRoomIds.contains(roomId) == true) {
      return const SizedBox.shrink();
    }
    // Room metadata may enrich a visibility-filtered room, never infer presence.
    final room = directory?.rooms
        .where((room) => room.id == roomId)
        .firstOrNull;
    final voice = ref.watch(liveVoiceProvider);
    final location = '/room/${Uri.encodeComponent(roomId)}';

    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final unavailable = voice.unavailableRoom;
        if (unavailable?.roomId == roomId && unavailable?.ended == true) {
          return const SizedBox.shrink();
        }
        final current = voice.roomId == roomId;
        final displayed = room ?? (current ? voice.joined?.room : null);
        return PublicProfileRoomCard(
          title: displayed?.title,
          language: displayed?.language,
          count: displayed?.count,
          current: current,
          onOpen: () async {
            if (current) {
              await context.push(location);
              return;
            }
            try {
              final client = ref.read(roomClientProvider);
              final confirmed = await ref.refresh(provider.future);
              if (!context.mounted ||
                  !identical(ref.read(roomClientProvider), client)) {
                return;
              }
              if (confirmed != roomId ||
                  ref
                          .read(directoryProvider)
                          .value
                          ?.closedRoomIds
                          .contains(roomId) ==
                      true) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.l.roomUnavailable)),
                );
                return;
              }
              await context.push(location);
            } catch (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      requestMessage(
                        context,
                        error,
                        contextMessage: context.l.roomUnavailable,
                      ),
                    ),
                  ),
                );
              }
            }
          },
        );
      },
    );
  }
}

/// Static first-load placeholder shaped like the identity card and language
/// tiles. No shimmer, so Reduce Motion/high contrast need no special case.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget bar(double width, double height) => DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surfaceContainerHighest,
        shape: SadaShapes.pill,
      ),
      child: SizedBox(width: width, height: height),
    );
    return Semantics(
      liveRegion: true,
      label: context.l.loading,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.sm,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                color: colors.surfaceContainerLow,
                shape: SadaShapes.expressiveSurface,
              ),
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 76),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: Space.sm,
                        children: [bar(160, Space.md), bar(104, Space.sm)],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            for (var tile = 0; tile < 2; tile++)
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.surfaceContainerLow,
                  shape: SadaShapes.surface,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: bar(180, Space.sm),
                  ),
                ),
              ),
            Text(
              context.l.loading,
              textAlign: TextAlign.center,
              style: context.text.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
