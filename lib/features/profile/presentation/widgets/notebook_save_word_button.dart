import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/data/notebook_api.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/notebook_api_provider.dart';

class NotebookSaveWordButton extends ConsumerStatefulWidget {
  const NotebookSaveWordButton({
    required this.word,
    required this.clue,
    required this.languageCode,
    super.key,
  });

  final String word, clue, languageCode;

  @override
  ConsumerState<NotebookSaveWordButton> createState() =>
      _NotebookSaveWordButtonState();
}

class _NotebookSaveWordButtonState
    extends ConsumerState<NotebookSaveWordButton> {
  Object? _request;
  bool _saved = false;
  bool _failed = false;

  void _reset() {
    _request = null;
    _saved = false;
    _failed = false;
  }

  @override
  void didUpdateWidget(NotebookSaveWordButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word != widget.word ||
        oldWidget.languageCode != widget.languageCode) {
      _reset();
    }
  }

  Future<void> _save(String subject, NotebookApi api) async {
    if (_request != null) return;
    final request = Object();
    setState(() {
      _request = request;
      _failed = false;
    });
    bool current() {
      if (!mounted || !identical(_request, request)) return false;
      try {
        return ref.read(sessionProvider).asData?.value == subject &&
            identical(ref.read(notebookApiProvider), api);
      } catch (_) {
        return false;
      }
    }

    try {
      await api.saveWordClue(widget.word, widget.clue, widget.languageCode);
      if (current()) setState(() => _saved = true);
    } catch (_) {
      if (current()) setState(() => _failed = true);
    } finally {
      if (current()) setState(() => _request = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subject = ref.watch(sessionProvider).asData?.value;
    ref.listen(sessionProvider, (before, after) {
      if (before?.asData?.value != after.asData?.value) {
        setState(_reset);
      }
    });
    if (subject == null) return const SizedBox.shrink();
    final api = ref.watch(notebookApiProvider);
    ref.listen(notebookApiProvider, (before, after) {
      if (!identical(before, after)) setState(_reset);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_saved)
          Semantics(liveRegion: true, child: Text(context.l.notebookSaved))
        else
          TextButton.icon(
            onPressed: _request != null ? null : () => _save(subject, api),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: Text(context.l.notebookSave),
          ),
        if (_failed)
          Semantics(
            liveRegion: true,
            child: Text(context.l.notebookSaveFailed),
          ),
      ],
    );
  }
}
