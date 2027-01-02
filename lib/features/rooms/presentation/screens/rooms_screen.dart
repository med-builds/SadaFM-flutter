import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../models/voice_room_models.dart';
import '../providers/rooms_controller.dart';

const _quickLanguages = <(String?, String)>[
  (null, 'All'),
  ('en', 'English'),
  ('fr', 'French'),
  ('ar', 'Arabic'),
  ('es', 'Spanish'),
];

/// Material 3 Expressive live rooms directory (zero custom button/card wrappers).
final class RoomsScreen extends ConsumerStatefulWidget {
  const RoomsScreen({super.key});

  @override
  ConsumerState<RoomsScreen> createState() => _RoomsScreenState();
}

final class _RoomsScreenState extends ConsumerState<RoomsScreen> {
  String? _joiningRoomId;

  @override
  Widget build(BuildContext context) {
    final selectedLang = ref.watch(selectedLanguageFilterProvider);
    final roomsAsync = ref.watch(roomsControllerProvider);

    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).navRooms)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _joiningRoomId != null
            ? null
            : () => _openStartRoomSheet(context),
        icon: const Icon(Icons.mic_none),
        label: const Text('Start room'),
      ),
      body: Column(
        children: [
          // Intrinsic height so chips scale cleanly under 1.5x-2x system text scaling.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                for (var i = 0; i < _quickLanguages.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  FilterChip(
                    label: Text(_quickLanguages[i].$2),
                    selected: selectedLang == _quickLanguages[i].$1,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      ref
                          .read(selectedLanguageFilterProvider.notifier)
                          .select(_quickLanguages[i].$1);
                    },
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () =>
                  ref.read(roomsControllerProvider.notifier).refresh(),
              child: roomsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) {
                  final failure = describeHttpFailure(
                    error,
                    "Couldn't load live rooms.",
                  );
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 64),
                      Text(
                        failure.message,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 16),
                      Center(
                        child: FilledButton.tonal(
                          onPressed: () => unawaited(
                            ref.read(roomsControllerProvider.notifier).refresh(),
                          ),
                          child: Text(AppLocalizations.of(context).actionTryAgain),
                        ),
                      ),
                    ],
                  );
                },
                data: (rooms) {
                  if (rooms.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      children: [
                        const SizedBox(height: 64),
                        Text(
                          'No live rooms right now. Start one and invite others to speak.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 104),
                    itemCount: rooms.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final room = rooms[index];
                      return _VoiceRoomCard(
                        room: room,
                        joining: _joiningRoomId == room.id,
                        onTap: _joiningRoomId != null
                            ? null
                            : () => _handleJoin(room),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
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

  Future<void> _openStartRoomSheet(BuildContext context) async {
    final titleController = TextEditingController();
    final topicController = TextEditingController();
    var targetLang = 'en';
    var submitting = false;
    String? titleError;
    String? submitError;

    final createdId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsetsDirectional.fromSTEB(20, 8, 20, bottomInset + 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Start a live room',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleController,
                      enabled: !submitting,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        if (titleError != null) {
                          setSheetState(() => titleError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Room title',
                        errorText: titleError,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: topicController,
                      enabled: !submitting,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Discussion topic (optional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final code in const ['en', 'fr', 'ar', 'es'])
                          ChoiceChip(
                            label: Text(code.toUpperCase()),
                            selected: targetLang == code,
                            onSelected: submitting
                                ? null
                                : (_) => setSheetState(() => targetLang = code),
                          ),
                      ],
                    ),
                    if (submitError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        submitError!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                            ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: submitting
                          ? null
                          : () async {
                              final title = titleController.text.trim();
                              if (title.isEmpty) {
                                setSheetState(
                                  () => titleError = 'Enter a room title.',
                                );
                                return;
                              }
                              setSheetState(() {
                                submitting = true;
                                titleError = null;
                                submitError = null;
                              });
                              try {
                                final id = await ref
                                    .read(roomsControllerProvider.notifier)
                                    .createAndJoinRoom(
                                      title: title,
                                      targetLanguage: targetLang,
                                      nativeLanguage: 'en',
                                      topic: topicController.text,
                                    );
                                if (sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop(id);
                                }
                              } catch (error) {
                                if (sheetContext.mounted) {
                                  final failure = describeHttpFailure(
                                    error,
                                    "Couldn't create room.",
                                  );
                                  setSheetState(() {
                                    submitting = false;
                                    submitError = failure.message;
                                  });
                                }
                              }
                            },
                      child: submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Go live'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    titleController.dispose();
    topicController.dispose();

    if (createdId != null && context.mounted) {
      context.push('/room/$createdId');
    }
  }
}

final class _VoiceRoomCard extends StatelessWidget {
  const _VoiceRoomCard({
    required this.room,
    required this.joining,
    required this.onTap,
  });

  final VoiceRoomDto room;
  final bool joining;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final text = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label:
          '${room.title}, ${room.participantCount} live, ${room.targetLanguage.toUpperCase()}, ${room.speakers.length} of ${room.maxStageSeats} on stage',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: sada.positiveContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, size: 8, color: sada.positive),
                          const SizedBox(width: 6),
                          Text(
                            '${room.participantCount} live',
                            style: text.labelMedium?.copyWith(
                              color: sada.onPositiveContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (room.targetLanguage.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          room.targetLanguage.toUpperCase(),
                          style: text.labelMedium?.copyWith(
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    Text(
                      '${room.speakers.length}/${room.maxStageSeats} on stage',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: Text(room.title, style: text.titleMedium)),
                    if (joining)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                if (room.topic != null && room.topic!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    room.topic!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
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
