import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/http/api_error.dart';
import '../../data/word_notebook_api.dart';

/// M3 Expressive Word Notebook screen (`/profile/notebook`).
final class NotebookScreen extends ConsumerStatefulWidget {
  const NotebookScreen({super.key});

  @override
  ConsumerState<NotebookScreen> createState() => _NotebookScreenState();
}

final class _NotebookScreenState extends ConsumerState<NotebookScreen> {
  final Set<String> _reviewingIds = {};

  Future<void> _markReviewed(String entryId) async {
    if (_reviewingIds.contains(entryId)) return;
    HapticFeedback.selectionClick();
    setState(() => _reviewingIds.add(entryId));
    try {
      await ref.read(notebookWordsProvider.notifier).markReviewed(entryId);
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(
        error,
        "Couldn't mark word as reviewed.",
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _reviewingIds.remove(entryId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wordsAsync = ref.watch(notebookWordsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('My notebook')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(notebookWordsProvider.notifier).refresh(),
        child: wordsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) {
            final failure =
                describeHttpFailure(error, "Couldn't load your notebook.");
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 64),
                Text(failure.message, textAlign: TextAlign.center),
              ],
            );
          },
          data: (words) {
            if (words.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(24),
                children: const [
                  SizedBox(height: 64),
                  Text(
                    'Words you save in rooms and chats appear here.',
                    textAlign: TextAlign.center,
                  ),
                ],
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
              itemCount: words.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final entry = words[index];
                final busy = _reviewingIds.contains(entry.id);
                return Card(
                  child: ListTile(
                    minVerticalPadding: 12,
                    title: Text(entry.word),
                    subtitle: Text(entry.personalNote ?? entry.clue),
                    trailing: IconButton(
                      tooltip: 'Mark reviewed',
                      icon: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              entry.reviewedAt != null
                                  ? Icons.check_circle
                                  : Icons.check_circle_outline,
                            ),
                      onPressed: busy ? null : () => _markReviewed(entry.id),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
