import 'dart:async';

import 'package:flutter/services.dart';
import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';

import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/content_sheet.dart';
import 'package:sadafm_mobile/design_system/text_selection_menu.dart';
import 'package:sadafm_mobile/design_system/context_menu.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/resume_gate.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/data/notebook_api.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/notebook_api_provider.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

class NotebookScreen extends ConsumerWidget {
  const NotebookScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).asData?.value;
    if (session == null) return const SizedBox.shrink();
    final api = ref.watch(notebookApiProvider);
    return _NotebookPage(
      key: ValueKey((session, api)),
      subject: session,
      api: api,
    );
  }
}

class _NotebookPage extends StatefulWidget {
  const _NotebookPage({required this.api, required this.subject, super.key});

  final NotebookApi api;
  final String subject;

  @override
  State<_NotebookPage> createState() => _NotebookPageState();
}

class _NotebookPageState extends State<_NotebookPage> {
  late Future<List<NotebookEntry>> _entries = widget.api.list();
  final _searchController = TextEditingController();
  String _search = '';
  String? _source, _language;
  late final AppLifecycleListener _lifecycle;
  // Resume refetch is gated: brief backgroundings do not reload the list.
  final _resumeGate = SadaResumeGate(minInterval: const Duration(seconds: 60));
  Future<void>? _refreshTask;
  bool _refreshRequested = false;

  @override
  void initState() {
    super.initState();
    _resumeGate.markRefreshed();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_resumeGate.shouldRefresh()) unawaited(_refresh());
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _search = '';
      _source = null;
      _language = null;
    });
  }

  String? _revealed;
  bool _busy = false;
  bool _hidePrevious = false;
  bool get _locked => _busy || _refreshTask != null;

  void _reconcileFilters(List<NotebookEntry> entries) {
    if (!entries.any((entry) => entry.categoryLabel == _source)) _source = null;
    if (!entries.any((entry) => entry.languageCode == _language)) {
      _language = null;
    }
    if (!entries.any((entry) => entry.id == _revealed)) _revealed = null;
  }

  Future<void> _refresh({bool hidePrevious = false}) {
    if (_busy) {
      _refreshRequested = true;
      return Future.value();
    }
    if (_refreshTask case final task?) return task;
    _resumeGate.markRefreshed();
    final request = widget.api.list();
    setState(() {
      _entries = request;
      _hidePrevious = hidePrevious;
      _revealed = null;
    });
    return _refreshTask = request
        .then<void>(
          (entries) {
            if (mounted) setState(() => _reconcileFilters(entries));
          },
          onError: (Object _, StackTrace _) {
            // FutureBuilder displays the authoritative error and retry.
          },
        )
        .whenComplete(() {
          if (mounted) {
            setState(() {
              _refreshTask = null;
              _hidePrevious = false;
            });
          }
        });
  }

  void _finishBusy({bool recheck = false, bool hidePrevious = false}) {
    if (!mounted) return;
    setState(() => _busy = false);
    if (recheck || _refreshRequested) {
      _refreshRequested = false;
      unawaited(_refresh(hidePrevious: hidePrevious));
    }
  }

  Future<void> _mutate(
    List<NotebookEntry> entries,
    String id,
    Future<NotebookEntry?> Function() update,
  ) async {
    if (_locked) return;
    setState(() => _busy = true);
    var recheck = false, hidePrevious = false;
    try {
      final changed = await update();
      if (!mounted) return;
      setState(() {
        final updated = [
          for (final entry in entries)
            if (entry.id != id) entry else ?changed,
        ];
        _entries = Future.value(updated);
        _reconcileFilters(updated);
        _revealed = null;
      });
    } catch (error) {
      hidePrevious =
          error is ApiFailure && (error.status == 401 || error.status == 403);
      recheck =
          hidePrevious ||
          error is FormatException ||
          (error is ApiFailure && error.status == 404) ||
          transientReadRetryDelay(0, error) != null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              requestMessage(
                context,
                error,
                contextMessage: context.l.notebookSaveFailed,
              ),
            ),
          ),
        );
      }
    } finally {
      _finishBusy(recheck: recheck, hidePrevious: hidePrevious);
    }
  }

  Future<void> _remove(List<NotebookEntry> entries, NotebookEntry entry) async {
    if (_locked) return;
    final request = _entries;
    final confirm = await confirmAction(
      context,
      context.l.notebookRemove,
      action: context.l.remove,
      isDestructive: true,
    );
    if (!mounted || !confirm || !identical(request, _entries)) return;
    await _mutate(entries, entry.id, () async {
      await widget.api.remove(entry.id);
      return null;
    });
  }

  Future<void> _edit(List<NotebookEntry> entries, NotebookEntry entry) async {
    if (_locked) return;
    setState(() => _busy = true);
    try {
      final changed = await showSadaContentSheet<NotebookEntry>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _NotebookEditor(
          entry: entry,
          api: widget.api,
          subject: widget.subject,
          onConflict: () => _refreshRequested = true,
        ),
      );
      if (!mounted || changed == null) return;
      setState(() {
        final updated = [
          for (final previous in entries)
            if (previous.id == entry.id) changed else previous,
        ];
        _entries = Future.value(updated);
        _reconcileFilters(updated);
      });
    } finally {
      _finishBusy();
    }
  }

  String _sourceLabel(BuildContext context, String source) =>
      source == 'Word Clue' ? context.l.wordClue : source;

  Widget _filterChip(
    BuildContext context,
    String label,
    bool selected,
    ValueChanged<bool> onSelected, {
    SadaAccent accent = SadaAccent.ocean,
  }) {
    final tone = accent.colors(context.colors);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: tone.container,
      checkmarkColor: tone.onContainer,
      labelStyle: context.text.labelLarge?.copyWith(
        color: selected ? tone.onContainer : context.colors.onSurfaceVariant,
      ),
      showCheckmark: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      chipAnimationStyle: SadaMotion.shouldReduceMotion(context)
          ? ChipAnimationStyle(
              enableAnimation: AnimationStyle.noAnimation,
              selectAnimation: AnimationStyle.noAnimation,
              avatarDrawerAnimation: AnimationStyle.noAnimation,
            )
          : null,
      onSelected: onSelected,
    );
  }

  Widget _filters(BuildContext context, List<NotebookEntry> entries) {
    final sources = entries
        .map((entry) => entry.categoryLabel)
        .nonNulls
        .where((value) => value.isNotEmpty)
        .toSet();
    final languages = entries
        .map((entry) => entry.languageCode)
        .nonNulls
        .where((value) => value.isNotEmpty)
        .toSet();
    return Column(
      spacing: Space.sm,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorationTheme(
          filled: false,
          constraints: const BoxConstraints(),
          child: SearchBar(
            controller: _searchController,
            hintText: context.l.notebookSearch,
            leading: const Icon(Icons.search),
            textInputAction: TextInputAction.search,
            trailing: [
              if (_search.isNotEmpty)
                IconButton(
                  tooltip: context.l.clearSearch,
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _search = '');
                  },
                  icon: const Icon(Icons.clear),
                ),
            ],
            onChanged: (value) => setState(() => _search = value),
          ),
        ),
        if (sources.isNotEmpty)
          Semantics(
            label: context.l.notebookFilterSource,
            container: true,
            child: Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                _filterChip(
                  context,
                  context.l.notebookAllItems,
                  _source == null,
                  (_) => setState(() => _source = null),
                ),
                for (final source in sources)
                  _filterChip(
                    context,
                    _sourceLabel(context, source),
                    _source == source,
                    (selected) =>
                        setState(() => _source = selected ? source : null),
                  ),
              ],
            ),
          ),
        if (languages.isNotEmpty)
          Semantics(
            label: context.l.notebookFilterLanguage,
            container: true,
            child: Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                _filterChip(
                  context,
                  context.l.allLanguages,
                  _language == null,
                  (_) => setState(() => _language = null),
                  accent: SadaAccent.lavender,
                ),
                for (final language in languages)
                  _filterChip(
                    context,
                    languageLabel(context, language),
                    _language == language,
                    (selected) =>
                        setState(() => _language = selected ? language : null),
                    accent: SadaAccent.lavender,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l.myNotebook)),
    body: SafeArea(
      child: FutureBuilder<List<NotebookEntry>>(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: RequestFeedback(snapshot.error!, () {
                unawaited(_refresh(hidePrevious: true));
              }),
            );
          }
          final entries = snapshot.data;
          if (entries == null ||
              (_hidePrevious &&
                  snapshot.connectionState == ConnectionState.waiting)) {
            return const Center(child: SadaLoadingIndicator(showLabel: true));
          }
          if (entries.isEmpty) {
            return RefreshIndicator.adaptive(
              onRefresh: _refresh,
              child: PageBody.builder(
                itemCount: 1,
                itemBuilder: (context, _) => EmptyContent(
                  icon: Icons.bookmark_border,
                  text: context.l.notebookEmpty,
                  action: Column(
                    spacing: Space.sm,
                    children: [
                      Text(
                        context.l.notebookEmptyHint,
                        textAlign: TextAlign.center,
                      ),
                      FilledButton.tonal(
                        onPressed: () => context.go('/rooms'),
                        child: Text(context.l.rooms),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          final query = _search.trim().toLowerCase();
          final filtered = entries.where((entry) {
            if (_source != null && entry.categoryLabel != _source) return false;
            if (_language != null && entry.languageCode != _language) {
              return false;
            }
            return [
              entry.word,
              entry.clue,
              entry.categoryLabel,
              entry.personalNote,
              entry.languageCode,
            ].any((text) => text?.toLowerCase().contains(query) ?? false);
          }).toList();
          return LayoutBuilder(
            builder: (context, bounds) {
              final inset = SadaLayout.pageInset(bounds.maxWidth);
              return RefreshIndicator.adaptive(
                onRefresh: _refresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        Space.sm,
                        inset,
                        Space.md,
                      ),
                      sliver: SliverList.list(
                        children: [
                          Text(
                            context.l.notebookSavedCount(entries.length),
                            style: context.text.bodyMedium?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: Space.sm),
                          _reviewCard(context, entries),
                          const SizedBox(height: Space.md),
                          _filters(context, entries),
                          if (filtered.isEmpty)
                            EmptyContent(
                              icon: Icons.search_off,
                              text: context.l.notebookNoMatches,
                              action: TextButton(
                                onPressed: _clearFilters,
                                child: Text(context.l.clearFilters),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 0, inset, Space.xl),
                      sliver: SliverList.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final entry = filtered[index];
                          final muted = context.text.labelMedium?.copyWith(
                            color: context.colors.onSurfaceVariant,
                          );
                          return Column(
                            children: [
                              if (index > 0)
                                Divider(
                                  height: 1,
                                  color: context.colors.outlineVariant,
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: Space.md,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: Space.xs,
                                        children: [
                                          Wrap(
                                            spacing: Space.sm,
                                            runSpacing: Space.xs,
                                            children: [
                                              if (entry.categoryLabel
                                                  case final source?
                                                  when source.isNotEmpty)
                                                Text(
                                                  _sourceLabel(context, source),
                                                  style: context
                                                      .text
                                                      .labelMedium
                                                      ?.copyWith(
                                                        color: context
                                                            .colors
                                                            .primary,
                                                      ),
                                                ),
                                              if (entry.languageCode
                                                  case final language?
                                                  when language.isNotEmpty)
                                                Text(
                                                  languageLabel(
                                                    context,
                                                    language,
                                                  ),
                                                  style: muted,
                                                ),
                                              Text(
                                                MaterialLocalizations.of(
                                                  context,
                                                ).formatShortMonthDay(
                                                  DateTime.fromMillisecondsSinceEpoch(
                                                    entry.savedAt,
                                                  ),
                                                ),
                                                style: muted,
                                              ),
                                            ],
                                          ),
                                          Text(
                                            entry.word,
                                            style: context.text.titleMedium,
                                          ),
                                          if (entry.clue.isNotEmpty)
                                            Text(
                                              entry.clue,
                                              style: context.text.bodyMedium
                                                  ?.copyWith(
                                                    color: context
                                                        .colors
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          if (entry.personalNote
                                              case final note?
                                              when note.isNotEmpty)
                                            Text.rich(
                                              TextSpan(
                                                children: [
                                                  TextSpan(
                                                    text:
                                                        '${context.l.notebookNoteLabel}: ',
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                  TextSpan(text: note),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    SadaContextMenu(
                                      enabled: !_locked,
                                      items: [
                                        SadaMenuAction(
                                          icon: Icons.edit_outlined,
                                          label: context.l.notebookEdit,
                                          onPressed: () =>
                                              _edit(entries, entry),
                                        ),
                                        SadaMenuAction(
                                          icon: Icons.delete_outline,
                                          label: context.l.remove,
                                          onPressed: () =>
                                              _remove(entries, entry),
                                          destructive: true,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    ),
  );

  Widget _reviewCard(BuildContext context, List<NotebookEntry> entries) {
    final now = DateTime.now();
    final target = entries.length < 3 ? entries.length : 3;
    final pending =
        entries.where((entry) {
          final ms = entry.reviewedAt;
          return ms == null ||
              !DateUtils.isSameDay(
                now,
                DateTime.fromMillisecondsSinceEpoch(ms),
              );
        }).toList()..sort(
          (a, b) =>
              (a.reviewedAt ?? a.savedAt).compareTo(b.reviewedAt ?? b.savedAt),
        );
    final reviewed = (entries.length - pending.length).clamp(0, target);
    final entry = reviewed == target ? null : pending.first;
    final revealed = entry != null && entry.id == _revealed;
    return Card.filled(
      margin: EdgeInsets.zero,
      color: context.colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l.notebookTodayReview,
              style: context.text.titleMedium,
            ),
            Text(
              context.l.notebookReviewProgress(reviewed, target),
              style: context.text.bodySmall,
            ),
            const SizedBox(height: Space.sm),
            LinearProgressIndicator(
              value: reviewed / target,
              minHeight: 8,
              trackGap: 4,
              color: context.colors.tertiary,
              semanticsLabel: context.l.notebookTodayReview,
            ),
            const SizedBox(height: Space.sm),
            if (entry == null)
              Text(context.l.notebookReviewComplete)
            else ...[
              Text(entry.word, style: context.text.headlineSmall),
              if (!revealed)
                Text(
                  context.l.notebookThinkContext,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              if (revealed) ...[
                if (entry.clue.isNotEmpty) Text(entry.clue),
                if (entry.personalNote case final note? when note.isNotEmpty)
                  Text(note),
                if (entry.clue.isEmpty && (entry.personalNote?.isEmpty ?? true))
                  Text(context.l.notebookMissingContext),
              ],
              const SizedBox(height: Space.sm),
              if (revealed)
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 56),
                    sizeVariant: ButtonSizeVariant.medium,
                    shapeVariant: ButtonShapeVariant.round,
                    animationDuration: SadaMotion.shouldReduceMotion(context)
                        ? Duration.zero
                        : null,
                    shape: SadaMotion.shouldReduceMotion(context)
                        ? SadaShapes.pill
                        : null,
                  ),
                  onPressed: _locked
                      ? null
                      : () => _mutate(
                          entries,
                          entry.id,
                          () => widget.api.review(
                            entry.id,
                            previousReviewedAt: entry.reviewedAt,
                          ),
                        ),
                  child: Text(context.l.notebookMarkReviewed),
                )
              else
                FilledButton.tonal(
                  style: context.tonalActionStyle,
                  onPressed: _locked
                      ? null
                      : () => setState(() => _revealed = entry.id),
                  child: Text(context.l.notebookShowContext),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NotebookEditor extends ConsumerStatefulWidget {
  const _NotebookEditor({
    required this.entry,
    required this.api,
    required this.subject,
    required this.onConflict,
  });

  final NotebookEntry entry;
  final NotebookApi api;
  final String subject;
  final VoidCallback onConflict;

  @override
  ConsumerState<_NotebookEditor> createState() => _NotebookEditorState();
}

class _NotebookEditorState extends ConsumerState<_NotebookEditor> {
  late final _word = TextEditingController(text: widget.entry.word);
  late final _clue = TextEditingController(text: widget.entry.clue);
  late final _note = TextEditingController(text: widget.entry.personalNote);
  bool _busy = false;
  Object? _error;

  bool _valid(
    TextEditingController controller,
    int limit, {
    bool optional = false,
  }) {
    final value = controller.value;
    return !(value.isComposingRangeValid && !value.composing.isCollapsed) &&
        validNotebookText(value.text.trim(), limit, optional: optional);
  }

  bool get _canSave =>
      !_busy &&
      _error is! NotebookEditConflict &&
      _valid(_word, notebookWordLimit) &&
      _valid(_clue, notebookContextLimit, optional: true) &&
      _valid(_note, notebookNoteLimit, optional: true);

  @override
  void initState() {
    super.initState();
    for (final controller in [_word, _clue, _note]) {
      controller.addListener(_inputChanged);
    }
  }

  void _inputChanged() {
    if (mounted) setState(() {});
  }

  String? _inputError(
    TextEditingController controller,
    int limit, {
    bool optional = false,
  }) {
    final value = controller.value;
    if (value.isComposingRangeValid && !value.composing.isCollapsed) {
      return null;
    }
    final text = value.text.trim();
    if (text.length > limit) return context.l.roomTextTooLong;
    if (text.isNotEmpty &&
        !validNotebookText(text, limit, optional: optional)) {
      return optional
          ? context.l.roomTextOptionalVisible
          : context.l.profileVisibleText;
    }
    return null;
  }

  @override
  void dispose() {
    _word.dispose();
    _clue.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_canSave) return;
    if (ref.read(sessionProvider).asData?.value != widget.subject ||
        !identical(ref.read(notebookApiProvider), widget.api)) {
      return;
    }
    final old = widget.entry;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final edited = await widget.api.edit(
        old,
        word: _word.text.trim(),
        clue: _clue.text.trim(),
        note: _note.text.trim(),
      );
      if (mounted &&
          ref.read(sessionProvider).asData?.value == widget.subject &&
          identical(ref.read(notebookApiProvider), widget.api)) {
        Navigator.pop(context, edited);
      }
    } catch (error) {
      if (mounted) {
        if (error is ApiFailure &&
            (error.status == 401 || error.status == 403)) {
          widget.onConflict();
          Navigator.pop(context);
          return;
        }
        if (error is NotebookEditConflict) widget.onConflict();
        setState(() {
          _busy = false;
          _error = error;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(sessionProvider).asData?.value != widget.subject ||
        !identical(ref.watch(notebookApiProvider), widget.api)) {
      // This route does not belong to the newly displayed account.
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route?.isCurrent == true) Navigator.pop(context);
      });
      return const SizedBox.shrink();
    }
    return SafeArea(
      top: false,
      child: ListView(
        controller: sadaSheetScrollController(context),
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
          Space.lg,
          0,
          Space.lg,
          Space.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Text(context.l.notebookEdit, style: context.text.sheetTitle),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _word,
            contextMenuBuilder: sadaTextSelectionMenu,
            enabled: !_busy,
            maxLength: notebookWordLimit,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            inputFormatters: const [Utf16LengthFormatter(notebookWordLimit)],
            buildCounter: utf16Counter(_word, notebookWordLimit),
            decoration: InputDecoration(
              labelText: context.l.notebookWord,
              errorText: _inputError(_word, notebookWordLimit),
            ),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _clue,
            contextMenuBuilder: sadaTextSelectionMenu,
            enabled: !_busy,
            maxLength: notebookContextLimit,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            inputFormatters: const [Utf16LengthFormatter(notebookContextLimit)],
            buildCounter: utf16Counter(_clue, notebookContextLimit),
            maxLines: 2,
            decoration: InputDecoration(
              labelText: context.l.notebookContext,
              errorText: _inputError(
                _clue,
                notebookContextLimit,
                optional: true,
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            controller: _note,
            contextMenuBuilder: sadaTextSelectionMenu,
            enabled: !_busy,
            maxLength: notebookNoteLimit,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            inputFormatters: const [Utf16LengthFormatter(notebookNoteLimit)],
            buildCounter: utf16Counter(_note, notebookNoteLimit),
            maxLines: 2,
            decoration: InputDecoration(
              labelText: context.l.notebookNote,
              errorText: _inputError(_note, notebookNoteLimit, optional: true),
            ),
          ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error is NotebookEditConflict
                    ? context.l.notebookEditConflict
                    : requestMessage(context, error, isForm: true),
                style: TextStyle(color: context.colors.error),
              ),
            ),
          const SizedBox(height: Space.sm),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 56),
              sizeVariant: ButtonSizeVariant.medium,
              shapeVariant: ButtonShapeVariant.round,
              animationDuration: SadaMotion.shouldReduceMotion(context)
                  ? Duration.zero
                  : null,
              shape: SadaMotion.shouldReduceMotion(context)
                  ? SadaShapes.pill
                  : null,
            ),
            onPressed: _canSave ? _save : null,
            child: Text(context.l.save),
          ),
        ],
      ),
    );
  }
}
