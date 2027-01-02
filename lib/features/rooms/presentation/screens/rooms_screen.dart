import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../models/voice_room_models.dart';
import '../providers/rooms_controller.dart';
import '../widgets/start_room_sheet.dart';

const _quickLanguages = <(String?, String)>[
  (null, 'All'),
  ('en', 'English'),
  ('es', 'Spanish'),
  ('fr', 'French'),
  ('ar', 'Arabic'),
];

const _dailyStarters = <String>[
  "What's a place everyone should visit at least once?",
  'What makes a perfect weekend?',
  'What small thing made you smile this week?',
  'If you could learn any skill overnight, what would it be?',
  "What's the best meal you've ever had?",
  'What song can you listen to on repeat?',
  'What would your ideal day look like?',
];

String _todayQuestion() {
  final now = DateTime.now();
  final dayOfYear = now.difference(DateTime(now.year, 1, 1)).inDays;
  return _dailyStarters[dayOfYear % _dailyStarters.length];
}

/// Web-parity Rooms discovery screen matching SadaFM mobile web.
final class RoomsScreen extends ConsumerStatefulWidget {
  const RoomsScreen({super.key});

  @override
  ConsumerState<RoomsScreen> createState() => _RoomsScreenState();
}

final class _RoomsScreenState extends ConsumerState<RoomsScreen> {
  String? _joiningRoomId;
  final Set<String> _pinnedIds = {};
  final Set<String> _hiddenIds = {};

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final selectedLang = ref.watch(selectedLanguageFilterProvider);
    final roomsAsync = ref.watch(roomsControllerProvider);
    final allRooms = roomsAsync.value ?? const <VoiceRoomDto>[];
    final visibleRooms = _sortedVisibleRooms(allRooms);
    final activeLangLabel =
        selectedLang == null ? 'English' : languageDisplayName(selectedLang);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(roomsControllerProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Hero discovery banner
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: visibleRooms.isNotEmpty
                      ? _DiscoveryBanner.liveWelcome(
                          joining: _joiningRoomId == visibleRooms.first.id,
                          onAction: _joiningRoomId != null
                              ? null
                              : () => _handleJoin(visibleRooms.first),
                        )
                      : _DiscoveryBanner.dailyStarter(
                          languageLabel: activeLangLabel,
                          question: _todayQuestion(),
                          onAction: _joiningRoomId != null
                              ? null
                              : () => _openStartRoomSheet(
                                    context,
                                    targetLang: selectedLang,
                                    initialTopic: _todayQuestion(),
                                  ),
                        ),
                ),
              ),

              // Section heading: "Happening now" + live count
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 22, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        'Happening now',
                        style: text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (visibleRooms.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Text(
                          '${visibleRooms.length} live',
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Language filter chips row + pinned "Languages" pill
              SliverToBoxAdapter(
                child: _LanguageFilterRow(
                  selectedLanguage: selectedLang,
                  onSelect: (code) {
                    HapticFeedback.selectionClick();
                    ref
                        .read(selectedLanguageFilterProvider.notifier)
                        .select(code);
                  },
                  onBrowseLanguages: () => _browseLanguages(context, selectedLang),
                ),
              ),

              // Rooms content states
              roomsAsync.when(
                loading: () => const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
                error: (error, _) {
                  final failure = describeHttpFailure(
                    error,
                    "Couldn't load live rooms.",
                  );
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.wifi_off, color: scheme.onSurfaceVariant),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  failure.message,
                                  style: text.bodyLarge?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonal(
                            onPressed: () => unawaited(
                              ref.read(roomsControllerProvider.notifier).refresh(),
                            ),
                            child: Text(AppLocalizations.of(context).actionTryAgain),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                data: (_) {
                  if (visibleRooms.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 96),
                        child: selectedLang != null
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'No ${languageDisplayName(selectedLang)} rooms right now',
                                    style: text.bodyLarge?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.tonal(
                                    onPressed: () => ref
                                        .read(selectedLanguageFilterProvider
                                            .notifier)
                                        .select(null),
                                    child: const Text('All languages'),
                                  ),
                                ],
                              )
                            : Text(
                                'No rooms live right now',
                                style: text.bodyLarge?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                    );
                  }

                  return SliverPadding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 108),
                    sliver: SliverList.separated(
                      itemCount: visibleRooms.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final room = visibleRooms[index];
                        return _VoiceRoomCard(
                          room: room,
                          pinned: _pinnedIds.contains(room.id),
                          joining: _joiningRoomId == room.id,
                          onJoin: _joiningRoomId != null
                              ? null
                              : () => _handleJoin(room),
                          onTogglePin: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (!_pinnedIds.add(room.id)) {
                                _pinnedIds.remove(room.id);
                              }
                            });
                          },
                          onHide: () {
                            HapticFeedback.selectionClick();
                            setState(() => _hiddenIds.add(room.id));
                          },
                          onOpenProfile: (userId) {
                            context.push('/people/$userId');
                          },
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<VoiceRoomDto> _sortedVisibleRooms(List<VoiceRoomDto> rooms) {
    final filtered = rooms.where((r) => !_hiddenIds.contains(r.id)).toList();
    filtered.sort((a, b) {
      final aPinned = _pinnedIds.contains(a.id) ? 0 : 1;
      final bPinned = _pinnedIds.contains(b.id) ? 0 : 1;
      return aPinned.compareTo(bPinned);
    });
    return filtered;
  }

  Future<void> _browseLanguages(
    BuildContext context,
    String? currentLang,
  ) async {
    final picked = await showLanguagePickerSheet(
      context,
      title: 'Browse languages',
      selectedCode: currentLang ?? '',
    );
    if (picked == null || !mounted) return;
    ref.read(selectedLanguageFilterProvider.notifier).select(picked);
  }

  Future<void> _handleJoin(VoiceRoomDto room) async {
    HapticFeedback.lightImpact();
    setState(() => _joiningRoomId = room.id);
    try {
      await ref.read(roomsControllerProvider.notifier).joinRoom(room);
      if (mounted) {
        context.push('/room/${room.id}');
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't join this room.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _joiningRoomId = null);
    }
  }

  Future<void> _openStartRoomSheet(
    BuildContext context, {
    String? targetLang,
    String? initialTopic,
  }) async {
    final createdId = await showStartRoomSheet(
      context,
      initialTargetLanguage: targetLang ?? 'es',
      initialTopic: initialTopic,
    );
    if (createdId != null && context.mounted) {
      context.push('/room/$createdId');
    }
  }
}

final class _DiscoveryBanner extends StatelessWidget {
  const _DiscoveryBanner._({
    required this.isLiveWelcome,
    required this.icon,
    required this.eyebrow,
    required this.headline,
    required this.ctaLabel,
    required this.onAction,
    this.meta,
    this.joining = false,
  });

  factory _DiscoveryBanner.dailyStarter({
    required String languageLabel,
    required String question,
    required VoidCallback? onAction,
  }) {
    return _DiscoveryBanner._(
      isLiveWelcome: false,
      icon: Icons.chat_bubble_outline,
      eyebrow: 'Today · $languageLabel',
      headline: question,
      ctaLabel: 'Start a room',
      onAction: onAction,
    );
  }

  factory _DiscoveryBanner.liveWelcome({
    required bool joining,
    required VoidCallback? onAction,
  }) {
    return _DiscoveryBanner._(
      isLiveWelcome: true,
      icon: Icons.waving_hand_outlined,
      eyebrow: 'Welcome',
      headline: 'Your first conversation',
      meta: 'Listen in first',
      ctaLabel: 'Join room',
      joining: joining,
      onAction: onAction,
    );
  }

  final bool isLiveWelcome;
  final IconData icon;
  final String eyebrow;
  final String headline;
  final String? meta;
  final String ctaLabel;
  final bool joining;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final text = Theme.of(context).textTheme;

    final accentContainer = isLiveWelcome
        ? sada.roomsLiveOrangeContainer
        : sada.roomsDailyBlueContainer;
    final accentTone =
        isLiveWelcome ? sada.roomsLiveOrange : sada.roomsDailyBlue;
    final washBase = Color.lerp(accentContainer, scheme.surfaceContainerLow, 0.35)!;
    final washEnd = Color.lerp(accentContainer, accentTone, 0.28)!;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            washBase,
            accentContainer,
            washEnd,
          ],
          stops: const [0.0, 0.58, 1.0],
        ),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: accentContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: scheme.onSurface),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  eyebrow,
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            headline,
            style: text.titleLarge?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
          if (meta != null) ...[
            const SizedBox(height: 6),
            Text(
              meta!,
              style: text.bodyMedium?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.85),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
              shape: const StadiumBorder(),
              minimumSize: const Size(0, 48),
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 22),
            ),
            child: joining
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onPrimary,
                    ),
                  )
                : Text(
                    ctaLabel,
                    style: text.labelLarge?.copyWith(
                      color: scheme.onPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

final class _LanguageFilterRow extends StatelessWidget {
  const _LanguageFilterRow({
    required this.selectedLanguage,
    required this.onSelect,
    required this.onBrowseLanguages,
  });

  final String? selectedLanguage;
  final ValueChanged<String?> onSelect;
  final VoidCallback onBrowseLanguages;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final textDirection = Directionality.of(context);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: ShaderMask(
              shaderCallback: (bounds) => LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [
                  scheme.surface,
                  scheme.surface,
                  scheme.surface.withValues(alpha: 0),
                ],
                stops: const [0.0, 0.82, 1.0],
              ).createShader(bounds, textDirection: textDirection),
              blendMode: BlendMode.dstIn,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.only(end: 20),
                child: Row(
                  children: [
                    for (var i = 0; i < _quickLanguages.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _LanguagePillChip(
                        label: _quickLanguages[i].$2,
                        selected: selectedLanguage == _quickLanguages[i].$1,
                        onTap: () => onSelect(_quickLanguages[i].$1),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonalIcon(
            onPressed: onBrowseLanguages,
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primaryContainer,
              foregroundColor: scheme.onPrimaryContainer,
              shape: const StadiumBorder(),
              minimumSize: const Size(0, 48),
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            ),
            icon: const Icon(Icons.translate, size: 18),
            label: Text(
              'Languages',
              style: text.labelLarge?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class _LanguagePillChip extends StatelessWidget {
  const _LanguagePillChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            selected ? 12 : 16,
            9,
            16,
            9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check, size: 16, color: scheme.onPrimaryContainer),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: text.labelLarge?.copyWith(
                  color: selected
                      ? scheme.onPrimaryContainer
                      : scheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _VoiceRoomCard extends StatelessWidget {
  const _VoiceRoomCard({
    required this.room,
    required this.pinned,
    required this.joining,
    required this.onJoin,
    required this.onTogglePin,
    required this.onHide,
    required this.onOpenProfile,
  });

  final VoiceRoomDto room;
  final bool pinned;
  final bool joining;
  final VoidCallback? onJoin;
  final VoidCallback onTogglePin;
  final VoidCallback onHide;
  final ValueChanged<String> onOpenProfile;

  RoomSpeakerSummary? get _hostSummary {
    for (final summary in room.speakerSummaries) {
      if (summary.id == room.hostId) return summary;
    }
    return room.speakerSummaries.isNotEmpty
        ? room.speakerSummaries.first
        : null;
  }

  List<RoomSpeakerSummary> get _otherSpeakers {
    final hostId = _hostSummary?.id ?? room.hostId;
    return room.speakerSummaries.where((s) => s.id != hostId).toList();
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final host = _hostSummary;
    final others = _otherSpeakers;
    final langLabel = room.targetLanguage.isNotEmpty
        ? languageDisplayName(room.targetLanguage)
        : '';
    final extraCount = room.participantCount - 1 - others.length;

    return Semantics(
      button: true,
      label:
          '${room.title}, ${room.participantCount} live, $langLabel, host ${host?.label ?? 'Host'}',
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onJoin,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 8, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Row 1: Title + overflow menu
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(top: 6),
                        child: Text(
                          room.title,
                          style: text.titleLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Room options',
                      icon: Icon(
                        Icons.more_horiz,
                        color: scheme.onSurfaceVariant,
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        unawaited(
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (sheetCtx) => SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    leading: const Icon(Icons.push_pin_outlined),
                                    title: Text(
                                      pinned ? 'Unpin room' : 'Pin room',
                                    ),
                                    onTap: () {
                                      Navigator.of(sheetCtx).pop();
                                      onTogglePin();
                                    },
                                  ),
                                  if (host != null && host.id.isNotEmpty)
                                    ListTile(
                                      leading: const Icon(Icons.person_outline),
                                      title: const Text('View host'),
                                      onTap: () {
                                        Navigator.of(sheetCtx).pop();
                                        onOpenProfile(host.id);
                                      },
                                    ),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.visibility_off_outlined,
                                    ),
                                    title: const Text('Not interested'),
                                    onTap: () {
                                      Navigator.of(sheetCtx).pop();
                                      onHide();
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),

                // Row 2: Language + pinned indicator
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10),
                  child: Row(
                    children: [
                      if (langLabel.isNotEmpty)
                        Text(
                          langLabel,
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      if (pinned) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.push_pin, size: 15, color: scheme.primary),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Row 3: Host avatar + copy + Join pill CTA
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: host != null
                            ? InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: host.id.isNotEmpty
                                    ? () => onOpenProfile(host.id)
                                    : null,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _SpeakerAvatar(
                                      radius: 20,
                                      avatarUrl: host.avatarUrl,
                                      initials: _initials(host.label),
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            host.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: text.titleSmall?.copyWith(
                                              fontWeight: FontWeight.w500,
                                              color: scheme.onSurface,
                                            ),
                                          ),
                                          Text(
                                            room.participantCount > 1
                                                ? 'Host · ${room.participantCount} people'
                                                : 'Host',
                                            style: text.bodySmall?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Text(
                                '${room.participantCount} ${room.participantCount == 1 ? 'person' : 'people'}',
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: onJoin,
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 20,
                          ),
                        ),
                        icon: joining
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : const Icon(Icons.headphones, size: 18),
                        label: Text(
                          joining ? 'Joining…' : 'Join',
                          style: text.labelLarge?.copyWith(
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Optional extra participant avatars preview
                if (others.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final speaker in others.take(4))
                          InkWell(
                            customBorder: const CircleBorder(),
                            onTap: speaker.id.isNotEmpty
                                ? () => onOpenProfile(speaker.id)
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: _SpeakerAvatar(
                                radius: 16,
                                avatarUrl: speaker.avatarUrl,
                                initials: _initials(speaker.label),
                              ),
                            ),
                          ),
                        if (extraCount > 0)
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: scheme.surfaceContainerHigh,
                            foregroundColor: scheme.onSurfaceVariant,
                            child: Text(
                              '+$extraCount',
                              style: text.labelSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _SpeakerAvatar extends StatelessWidget {
  const _SpeakerAvatar({
    required this.radius,
    required this.avatarUrl,
    required this.initials,
  });

  final double radius;
  final String? avatarUrl;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = avatarUrl != null && avatarUrl!.trim().isNotEmpty;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      foregroundImage: hasImage ? CachedNetworkImageProvider(avatarUrl!) : null,
      onForegroundImageError: hasImage
          ? (error, stackTrace) {
              debugPrint('Room avatar load failed: $error');
            }
          : null,
      child: Text(
        initials,
        style: TextStyle(
          fontSize: radius * 0.65,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
