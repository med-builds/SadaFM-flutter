import 'dart:async';

import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/data/room_gif_search.dart';
import 'package:sadafm_mobile/features/rooms/models/room_gif.dart';

class RoomGifPicker extends StatefulWidget {
  const RoomGifPicker({
    required this.apiKey,
    required this.customerId,
    required this.language,
    super.key,
  });

  final String apiKey, customerId, language;

  @override
  State<RoomGifPicker> createState() => _RoomGifPickerState();
}

class _RoomGifPickerState extends State<RoomGifPicker> {
  final _query = TextEditingController();
  final _resultsScroll = ScrollController();
  http.Client? _client;
  RoomGifSearch? _search;
  Timer? _debounce;
  List<RoomGif> _results = const [];

  /// Tapping a GIF only selects it for preview; sending needs the
  /// explicit Send GIF confirmation below, so a stray tap never posts.
  RoomGif? _selected;
  bool _loading = false;
  bool _failed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    final client = http.Client();
    _client = client;
    _search = RoomGifSearch(client: client, apiKey: widget.apiKey);
    unawaited(_load(++_request));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search?.cancel();
    _client?.close();
    _query.dispose();
    _resultsScroll.dispose();
    super.dispose();
  }

  void _changed(String _) {
    final request = ++_request;
    _debounce?.cancel();
    _search?.cancel();
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    setState(() {
      _loading = true;
      _failed = false;
      _selected = null;
    });
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(request));
  }

  Future<void> _load(int request) async {
    final search = _search;
    if (search == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final results = await search.search(
        _query.text,
        customerId: widget.customerId,
        locale: RoomGifSearch.localeForLanguage(widget.language),
      );
      if (!mounted || request != _request) return;
      setState(() {
        _results = results;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final query = _query.text.trim().toLowerCase();
    final results = _results;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: keyboard > 0 ? .94 : .70,
          child: Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  controller: _resultsScroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        Space.md,
                        Space.xs,
                        Space.sm,
                        Space.sm,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: Space.sm,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: InputDecorationTheme(
                                    filled: false,
                                    constraints: const BoxConstraints(),
                                    child: SearchBar(
                                      key: const ValueKey('room-gif-search'),
                                      controller: _query,
                                      onChanged: _changed,
                                      textInputAction: TextInputAction.search,
                                      leading: const Icon(Icons.search),
                                      hintText: l.searchGifs,
                                      trailing: [
                                        if (query.isNotEmpty)
                                          IconButton(
                                            tooltip: l.clearSearch,
                                            onPressed: () {
                                              _query.clear();
                                              _changed('');
                                            },
                                            icon: const Icon(Icons.clear),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: l.close,
                                  onPressed: () => Navigator.pop(context),
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: Space.xs,
                              runSpacing: Space.xxs,
                              children: [
                                for (final shortcut in [
                                  l.roomGifLaugh,
                                  l.roomGifThanks,
                                  l.roomGifExcited,
                                ])
                                  ChoiceChip(
                                    label: Text(shortcut),
                                    selected: query == shortcut.toLowerCase(),
                                    showCheckmark: true,
                                    shape: query == shortcut.toLowerCase()
                                        ? SadaShapes.pill
                                        : SadaShapes.small,
                                    chipAnimationStyle:
                                        SadaMotion.shouldReduceMotion(context)
                                        ? ChipAnimationStyle(
                                            enableAnimation:
                                                AnimationStyle.noAnimation,
                                            selectAnimation:
                                                AnimationStyle.noAnimation,
                                            avatarDrawerAnimation:
                                                AnimationStyle.noAnimation,
                                          )
                                        : null,
                                    onSelected: (selected) {
                                      _query.text = selected ? shortcut : '';
                                      _changed(_query.text);
                                    },
                                  ),
                              ],
                            ),
                            if (query.isEmpty && !_loading && !_failed)
                              Text(
                                l.roomGifTrending,
                                style: context.text.labelLarge,
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_loading || _failed || results.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: _loading
                              ? const SadaLoadingIndicator(expressive: true)
                              : _failed
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(l.gifSearchFailed),
                                    TextButton(
                                      onPressed: () => _load(++_request),
                                      child: Text(l.tryAgain),
                                    ),
                                  ],
                                )
                              : Text(l.noGifs),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.md,
                          0,
                          Space.md,
                          Space.md,
                        ),
                        sliver: SliverGrid.builder(
                          key: const ValueKey('room-gif-results'),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                childAspectRatio: 1.6,
                                mainAxisSpacing: Space.sm,
                                crossAxisSpacing: Space.sm,
                              ),
                          itemCount: results.length,
                          itemBuilder: (context, index) =>
                              _tile(context, results[index]),
                        ),
                      ),
                  ],
                ),
              ),
              if (_selected case final selected?)
                _previewBar(context, selected),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewBar(BuildContext context, RoomGif gif) {
    final title = gif.title.isEmpty ? context.l.gif : gif.title;
    return Material(
      key: const ValueKey('room-gif-preview'),
      color: context.colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.sm,
        ),
        child: Row(
          spacing: Space.sm,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(SadaRadii.medium),
              child: SizedBox(
                width: 96,
                height: 64,
                child: Image.network(
                  gif.previewUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: context.colors.surfaceContainer,
                    child: Center(child: Text(context.l.gif)),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodyMedium,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('room-gif-cancel'),
              onPressed: () => setState(() => _selected = null),
              child: Text(context.l.cancel),
            ),
            FilledButton.icon(
              key: const ValueKey('room-gif-send'),
              onPressed: () => Navigator.pop(context, gif),
              icon: const Icon(Icons.send, size: 18),
              label: Text(context.l.sendGif),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, RoomGif gif) {
    final title = gif.title.isEmpty ? context.l.gif : gif.title;
    final poster = gif.stillUrl;
    Widget fallback() => Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.sm),
        child: Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    final selected = _selected?.id == gif.id;
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: Card.filled(
        color: context.colors.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: selected
            ? SadaShapes.medium.copyWith(
                side: BorderSide(color: context.colors.primary, width: 3),
              )
            : SadaShapes.medium,
        child: InkWell(
          key: ValueKey('room-gif-tile-${gif.id}'),
          onTap: () => setState(() => _selected = gif),
          child: ExcludeSemantics(
            child: SizedBox.expand(
              child: poster == null
                  ? fallback()
                  : Image.network(
                      poster,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback(),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
