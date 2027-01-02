import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../models/live_room_models.dart';
import '../providers/live_room_controller.dart';

/// Live Poll & Room Activity card using SadaFM semantic activity palettes.
final class RoomEngagementCard extends ConsumerStatefulWidget {
  const RoomEngagementCard({required this.state, super.key});

  final LiveRoomUiState state;

  @override
  ConsumerState<RoomEngagementCard> createState() => _RoomEngagementCardState();
}

final class _RoomEngagementCardState extends ConsumerState<RoomEngagementCard> {
  final _wordController = TextEditingController();
  final _storyController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _wordController.dispose();
    _storyController.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String fallback) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, fallback);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.state.snapshot?.activePoll;
    final activity = widget.state.snapshot?.activeActivity;
    if (poll == null && activity == null) return const SizedBox.shrink();

    return Column(
      children: [
        if (poll != null) ...[
          _buildPollCard(context, poll),
          const SizedBox(height: 12),
        ],
        if (activity != null) ...[
          _buildActivityCard(context, activity),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildPollCard(BuildContext context, RoomPoll poll) {
    final sada = context.sadaColors;
    final textTheme = Theme.of(context).textTheme;
    final total = poll.totalVotes;
    final ratioA = total > 0 ? poll.countA / total : 0.0;
    final ratioB = total > 0 ? poll.countB / total : 0.0;
    final myChoice = widget.state.myPollChoice;

    return Card.filled(
      color: sada.poll.container,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.poll_outlined, size: 18, color: sada.poll.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    poll.isOpen ? 'Live poll' : 'Poll results',
                    style: textTheme.labelLarge?.copyWith(
                      color: sada.poll.onContainer,
                    ),
                  ),
                ),
                if (widget.state.canModerate && poll.isOpen)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .closePoll(poll.id),
                              "Couldn't close poll.",
                            ),
                    child: const Text('Close'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              poll.question,
              style: textTheme.titleMedium?.copyWith(
                color: sada.poll.onContainer,
              ),
            ),
            const SizedBox(height: 12),
            _PollOptionButton(
              label: poll.optionA,
              count: poll.countA,
              ratio: ratioA,
              selected: myChoice == 'A',
              showCounts: !poll.resultsHidden || !poll.isOpen,
              accent: sada.poll.accent,
              onContainer: sada.poll.onContainer,
              onTap: poll.isOpen && !_busy
                  ? () {
                      HapticFeedback.selectionClick();
                      unawaited(
                        _run(
                          () => ref
                              .read(liveRoomControllerProvider.notifier)
                              .votePoll(poll.id, 'A'),
                          "Couldn't submit vote.",
                        ),
                      );
                    }
                  : null,
            ),
            const SizedBox(height: 8),
            _PollOptionButton(
              label: poll.optionB,
              count: poll.countB,
              ratio: ratioB,
              selected: myChoice == 'B',
              showCounts: !poll.resultsHidden || !poll.isOpen,
              accent: sada.poll.accent,
              onContainer: sada.poll.onContainer,
              onTap: poll.isOpen && !_busy
                  ? () {
                      HapticFeedback.selectionClick();
                      unawaited(
                        _run(
                          () => ref
                              .read(liveRoomControllerProvider.notifier)
                              .votePoll(poll.id, 'B'),
                          "Couldn't submit vote.",
                        ),
                      );
                    }
                  : null,
            ),
            if (!poll.resultsHidden || !poll.isOpen) ...[
              const SizedBox(height: 8),
              Text(
                '$total ${total == 1 ? 'vote' : 'votes'}',
                style: textTheme.labelSmall?.copyWith(
                  color: sada.poll.onContainer,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActivityCard(BuildContext context, RoomActivity activity) {
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final textTheme = Theme.of(context).textTheme;
    final choices =
        activity.options.isNotEmpty ? activity.options : activity.statements;
    final isWordChallenge = activity.type == 'WORD_CHALLENGE';
    final isStoryChain =
        activity.type == 'STORY_CHAIN' || activity.type == 'FINISH_SENTENCE';

    final (containerColor, onContainerColor, accentColor) =
        switch (activity.type) {
      'TWO_TRUTHS' => (
          sada.twoTruths.container,
          sada.twoTruths.onContainer,
          sada.twoTruths.accent,
        ),
      'STORY_CHAIN' || 'FINISH_SENTENCE' => (
          sada.storyChain.container,
          sada.storyChain.onContainer,
          sada.storyChain.accent,
        ),
      'WORD_CHALLENGE' => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          scheme.primary,
        ),
      'HOT_SEAT' => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          scheme.secondary,
        ),
      _ => (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
          scheme.tertiary,
        ),
    };

    return Card.filled(
      color: containerColor,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_outlined, size: 18, color: accentColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    activity.categoryLabel ??
                        activity.type.replaceAll('_', ' '),
                    style: textTheme.labelLarge?.copyWith(
                      color: onContainerColor,
                    ),
                  ),
                ),
                if (widget.state.canModerate) ...[
                  if (isWordChallenge && !activity.revealed)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                                () => ref
                                    .read(liveRoomControllerProvider.notifier)
                                    .revealWordHint(activity.id),
                                "Couldn't reveal hint.",
                              ),
                      child: const Text('Hint'),
                    ),
                  if (!activity.revealed)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                                () => ref
                                    .read(liveRoomControllerProvider.notifier)
                                    .revealActivity(activity.id),
                                "Couldn't reveal answer.",
                              ),
                      child: const Text('Reveal'),
                    ),
                  IconButton(
                    tooltip: 'Clear activity',
                    icon: Icon(Icons.close, size: 18, color: onContainerColor),
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .clearActivity(),
                              "Couldn't clear activity.",
                            ),
                  ),
                ],
              ],
            ),
            if (activity.prompt != null && activity.prompt!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                activity.prompt!,
                style: textTheme.titleMedium?.copyWith(color: onContainerColor),
              ),
            ],
            if (choices.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (var i = 0; i < choices.length; i++) ...[
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: activity.revealed || _busy
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              unawaited(
                                _run(
                                  () => ref
                                      .read(liveRoomControllerProvider.notifier)
                                      .guessActivity(activity.id, i),
                                  "Couldn't submit guess.",
                                ),
                              );
                            },
                      style: OutlinedButton.styleFrom(
                        alignment: AlignmentDirectional.centerStart,
                        backgroundColor: activity.revealed &&
                                activity.answerIndex == i
                            ? sada.positiveContainer
                            : widget.state.myActivityChoice == i
                                ? scheme.surface.withValues(alpha: 0.7)
                                : null,
                      ),
                      child: Text(choices[i]),
                    ),
                  ),
                ),
              ],
            ] else if (isWordChallenge && !activity.revealed) ...[
              if (activity.wordMask != null && activity.wordMask!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  activity.wordMask!,
                  style: textTheme.headlineSmall?.copyWith(
                    letterSpacing: 3,
                    color: onContainerColor,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _wordController,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                        hintText: 'Type your guess…',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submitWord(activity.id),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _busy ? null : () => _submitWord(activity.id),
                    child: const Text('Guess'),
                  ),
                ],
              ),
              if (widget.state.wordGuessSubmitted) ...[
                const SizedBox(height: 6),
                Text(
                  'Guess submitted',
                  style: textTheme.labelSmall?.copyWith(color: onContainerColor),
                ),
              ],
            ] else if (isStoryChain && !activity.revealed) ...[
              if (activity.storyLines.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final line in activity.storyLines)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(bottom: 4),
                    child: Text(
                      line,
                      style: textTheme.bodyMedium?.copyWith(
                        color: onContainerColor,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _storyController,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                        hintText: 'Add the next line…',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submitStory(activity.id),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _busy ? null : () => _submitStory(activity.id),
                    child: const Text('Add'),
                  ),
                ],
              ),
            ],
            if (widget.state.canModerate &&
                isWordChallenge &&
                activity.isWordChain) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .advanceWordChain(activity.id),
                              "Couldn't advance word chain.",
                            ),
                    child: const Text('Next word'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .stopWordChain(activity.id),
                              "Couldn't stop word chain.",
                            ),
                    child: const Text('Stop chain'),
                  ),
                ],
              ),
            ],
            if (widget.state.canModerate && isStoryChain && !activity.revealed) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .nextActivityTurn(activity.id),
                              "Couldn't advance turn.",
                            ),
                    child: const Text('Next turn'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .completeStory(activity.id),
                              "Couldn't complete story.",
                            ),
                    child: const Text('Complete story'),
                  ),
                ],
              ),
            ],
            if (activity.revealed &&
                (activity.answerText != null ||
                    activity.explanation != null)) ...[
              const SizedBox(height: 8),
              if (activity.answerText != null)
                Text(
                  'Answer: ${activity.answerText}',
                  style: textTheme.labelLarge?.copyWith(color: onContainerColor),
                ),
              if (activity.explanation != null)
                Text(
                  activity.explanation!,
                  style: textTheme.bodySmall?.copyWith(color: onContainerColor),
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _submitWord(String activityId) {
    final text = _wordController.text.trim();
    if (text.isEmpty) return;
    _wordController.clear();
    unawaited(
      _run(
        () => ref
            .read(liveRoomControllerProvider.notifier)
            .submitWordGuess(text, activityId: activityId),
        "Couldn't submit word guess.",
      ),
    );
  }

  void _submitStory(String activityId) {
    final text = _storyController.text.trim();
    if (text.isEmpty) return;
    _storyController.clear();
    unawaited(
      _run(
        () => ref
            .read(liveRoomControllerProvider.notifier)
            .submitStoryLine(text, activityId: activityId),
        "Couldn't submit story line.",
      ),
    );
  }
}

final class _PollOptionButton extends StatelessWidget {
  const _PollOptionButton({
    required this.label,
    required this.count,
    required this.ratio,
    required this.selected,
    required this.showCounts,
    required this.accent,
    required this.onContainer,
    required this.onTap,
  });

  final String label;
  final int count;
  final double ratio;
  final bool selected;
  final bool showCounts;
  final Color accent;
  final Color onContainer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = (ratio * 100).round();

    return Material(
      color: scheme.surface.withValues(alpha: selected ? 0.92 : 0.65),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                    ),
                  ),
                  if (showCounts)
                    Text(
                      '$percent% ($count)',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: onContainer,
                          ),
                    ),
                ],
              ),
              if (showCounts) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 5,
                    color: accent,
                    backgroundColor: accent.withValues(alpha: 0.16),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


/// Modal bottom sheet allowing hosts/moderators to launch a quick 2-option poll.
final class RoomPollComposerSheet extends ConsumerStatefulWidget {
  const RoomPollComposerSheet({super.key});

  @override
  ConsumerState<RoomPollComposerSheet> createState() =>
      _RoomPollComposerSheetState();
}

final class _RoomPollComposerSheetState
    extends ConsumerState<RoomPollComposerSheet> {
  final _formKey = GlobalKey<FormState>();
  final _question = TextEditingController();
  final _optionA = TextEditingController();
  final _optionB = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _question.dispose();
    _optionA.dispose();
    _optionB.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false) || _submitting) return;
    setState(() => _submitting = true);
    try {
      await ref.read(liveRoomControllerProvider.notifier).openPoll(
            question: _question.text,
            optionA: _optionA.text,
            optionB: _optionB.text,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't open poll.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Start a quick poll',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _question,
                  decoration: const InputDecoration(
                    labelText: 'Question',
                    hintText: 'Which topic next?',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter a question'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _optionA,
                  decoration: const InputDecoration(labelText: 'Option A'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter option A'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _optionB,
                  decoration: const InputDecoration(labelText: 'Option B'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter option B'
                      : null,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: Text(_submitting ? 'Starting…' : 'Launch poll'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal bottom sheet allowing hosts/moderators to launch a room engagement activity.
final class RoomActivityComposerSheet extends ConsumerStatefulWidget {
  const RoomActivityComposerSheet({super.key});

  @override
  ConsumerState<RoomActivityComposerSheet> createState() =>
      _RoomActivityComposerSheetState();
}

final class _RoomActivityComposerSheetState
    extends ConsumerState<RoomActivityComposerSheet> {
  final _formKey = GlobalKey<FormState>();
  final _prompt = TextEditingController();
  final _answer = TextEditingController();
  String _type = 'HOT_SEAT';
  bool _submitting = false;

  @override
  void dispose() {
    _prompt.dispose();
    _answer.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false) || _submitting) return;
    setState(() => _submitting = true);
    try {
      await ref.read(liveRoomControllerProvider.notifier).startActivity(
            type: _type,
            prompt: _prompt.text,
            answerText: _type == 'WORD_CHALLENGE' ? _answer.text : null,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't launch activity.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Start an activity',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in const [
                      ('HOT_SEAT', 'Hot seat'),
                      ('WORD_CHALLENGE', 'Word clue'),
                      ('TWO_TRUTHS', 'Two truths'),
                      ('FINISH_SENTENCE', 'Story chain'),
                    ])
                      ChoiceChip(
                        label: Text(entry.$2),
                        selected: _type == entry.$1,
                        onSelected: (_) => setState(() => _type = entry.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _prompt,
                  decoration: InputDecoration(
                    labelText: _type == 'WORD_CHALLENGE' ? 'Clue' : 'Prompt',
                    hintText: _type == 'WORD_CHALLENGE'
                        ? 'A morning hot drink'
                        : 'What surprised you this week?',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter a prompt'
                      : null,
                ),
                if (_type == 'WORD_CHALLENGE') ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _answer,
                    decoration: const InputDecoration(
                      labelText: 'Secret word',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter the answer word'
                        : null,
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: Text(_submitting ? 'Starting…' : 'Launch activity'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
