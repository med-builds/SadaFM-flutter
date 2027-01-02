import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_session_sheet.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_mention_controller.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_member_actions.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_member_details.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_participant_tile.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_participant_quick_sheet.dart';

class RoomAudienceSheet extends StatefulWidget {
  const RoomAudienceSheet({
    required this.voice,
    required this.room,
    required this.currentUserId,
    required this.imageOrigin,
    this.pickingMention = false,
    this.initialQuery = '',
    super.key,
  });

  final LiveVoice voice;
  final JoinedRoom room;
  final String currentUserId;
  final Uri? imageOrigin;
  final bool pickingMention;
  final String initialQuery;

  @override
  State<RoomAudienceSheet> createState() => _RoomAudienceSheetState();
}

class _RoomAudienceSheetState extends State<RoomAudienceSheet> {
  late JoinedRoom _snapshot;
  final _loadedMembers = <String, RoomSpeaker>{};
  final _removedMembers = <String>{};
  List<RoomSpeaker>? _pagePreview;
  final _seenCursors = <String>{};
  int _generation = 0;
  late int _audienceRevision;
  bool _needsReload = false;
  bool _hideAudience = false;
  late bool _hasMoreMembers;
  late ({bool connected, bool fresh, bool busy}) _availability;
  String? _nextCursor;
  String? _failedCursor;
  Object? _loadError;
  bool _isLoading = false;
  late bool _showSearch;
  late final _search = TextEditingController(text: widget.initialQuery);

  ({bool connected, bool fresh, bool busy}) get _currentAvailability => (
    connected: widget.voice.connected,
    fresh: widget.voice.fresh,
    busy: widget.voice.busy,
  );

  bool get _canLoad =>
      widget.voice.roomId == widget.room.room.id &&
      widget.voice.connected &&
      widget.voice.fresh;

  List<RoomSpeaker> get _audienceMembers {
    if (_hideAudience || widget.voice.roomId != widget.room.room.id) return [];
    final onStage = _snapshot.speakers.map((speaker) => speaker.id).toSet();
    final combined = {
      for (final member in _pagePreview ?? _snapshot.audience)
        member.id: member,
    };
    for (final member in _loadedMembers.values) {
      combined.putIfAbsent(member.id, () => member);
    }
    return combined.values
        .where(
          (member) =>
              !onStage.contains(member.id) &&
              !_removedMembers.contains(member.id),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _snapshot = widget.room;
    _availability = _currentAvailability;
    _showSearch =
        widget.pickingMention ||
        _snapshot.audienceCount >= 8 ||
        _snapshot.hasMoreAudience;
    _audienceRevision = widget.voice.audienceRevision;
    _resetPages();
    widget.voice.addListener(_onRoomChanged);
    if (_audienceMembers.isEmpty && _snapshot.audienceCount > 0) {
      unawaited(_loadPage(null));
    }
  }

  void _resetPages() {
    _generation++;
    _loadedMembers.clear();
    _pagePreview = null;
    _seenCursors.clear();
    _hasMoreMembers = _snapshot.hasMoreAudience;
    _nextCursor = _snapshot.nextAudienceCursor;
    if (_nextCursor case final cursor?) _seenCursors.add(cursor);
    _loadError = null;
    _failedCursor = null;
    _needsReload = false;
  }

  bool _sameRoster(JoinedRoom previous, JoinedRoom next) =>
      previous.audienceCount == next.audienceCount &&
      previous.hasMoreAudience == next.hasMoreAudience &&
      previous.nextAudienceCursor == next.nextAudienceCursor &&
      listEquals(
        previous.audience.map((m) => m.id).toList(),
        next.audience.map((m) => m.id).toList(),
      ) &&
      listEquals(
        previous.speakers.map((m) => m.id).toList(),
        next.speakers.map((m) => m.id).toList(),
      );

  void _onRoomChanged() {
    final next = widget.voice.joined;
    final availability = _currentAvailability;
    final revision = widget.voice.audienceRevision;
    if (next == null ||
        next.room.id != widget.room.room.id ||
        widget.voice.roomId != widget.room.room.id) {
      if (!_hideAudience) {
        setState(() {
          _hideAudience = true;
          _resetPages();
        });
      }
      return;
    }
    if (identical(next, _snapshot) &&
        availability == _availability &&
        revision == _audienceRevision) {
      return;
    }
    setState(() {
      final wasFresh = _availability.connected && _availability.fresh;
      final isFresh = availability.connected && availability.fresh;
      final snapshotChanged = !identical(_snapshot.snapshot, next.snapshot);
      final restoredAccess = _hideAudience && isFresh && snapshotChanged;
      final rosterChanged =
          (snapshotChanged && !_sameRoster(_snapshot, next)) ||
          revision != _audienceRevision ||
          (wasFresh && !isFresh);
      _availability = availability;
      _audienceRevision = revision;
      _snapshot = next;
      _showSearch =
          _showSearch || next.audienceCount >= 8 || next.hasMoreAudience;
      // Cursor rank is based on a mutable presence set. A new membership
      // snapshot invalidates the additional pages, not the user's search.
      // Routine comment/activity snapshots leave the page chain untouched.
      if (restoredAccess) _hideAudience = false;
      if (rosterChanged ||
          restoredAccess ||
          (snapshotChanged && !next.hasMoreAudience)) {
        _resetPages();
      }
    });
  }

  @override
  void dispose() {
    widget.voice.removeListener(_onRoomChanged);
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadPage(String? cursor) async {
    if (_isLoading || !_canLoad) return;
    if (cursor == null) {
      _resetPages();
      _seenCursors.clear();
    }
    final generation = _generation;
    bool current() => mounted && _canLoad && generation == _generation;
    setState(() {
      _isLoading = true;
      _loadError = null;
      _failedCursor = cursor;
    });

    try {
      final response = await widget.voice.api.audience(
        widget.room.room.id,
        cursor: cursor,
      );
      final page = RoomAudiencePage.fromJson(
        response.data as Map<String, dynamic>,
      );
      if (!current()) return;

      final nextCursor = page.nextCursor;
      final invalidCursor =
          page.hasMoreAudience &&
          (nextCursor == null ||
              nextCursor.isEmpty ||
              _seenCursors.contains(nextCursor) ||
              page.audiencePreview.isEmpty ||
              nextCursor != page.audiencePreview.last.id);
      setState(() {
        if (invalidCursor) {
          _needsReload = true;
          _hasMoreMembers = false;
          return;
        }
        _hideAudience = false;
        final onStage = _snapshot.speakers.map((member) => member.id).toSet();
        final people = page.audiencePreview.where(
          (member) =>
              !onStage.contains(member.id) &&
              !_removedMembers.contains(member.id),
        );
        if (cursor == null) {
          _pagePreview = people.toList();
        } else {
          for (final member in people) {
            _loadedMembers[member.id] = member;
          }
        }
        _hasMoreMembers = page.hasMoreAudience;
        _nextCursor = nextCursor;
        if (nextCursor != null) _seenCursors.add(nextCursor);
        _failedCursor = null;
        // The service returns an empty terminal page when the presence
        // cursor has disappeared. Never present an incomplete list as full.
        _needsReload =
            !_hasMoreMembers &&
            _audienceMembers.length < _snapshot.audienceCount;
      });
    } catch (error) {
      if (!current()) return;
      final accessLost =
          error is ApiFailure && [401, 403, 404].contains(error.status);
      setState(() {
        _loadError = error;
        if (accessLost) {
          _hideAudience = true;
          _loadedMembers.clear();
          _pagePreview = null;
          _failedCursor = null;
        }
      });
      if (accessLost) unawaited(widget.voice.refreshAfterCurrent());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight =
        MediaQuery.sizeOf(context).height - bottomInset - 24;
    final sheetHeight = (availableHeight * .86).clamp(0.0, 720.0).toDouble();
    final members = _audienceMembers;
    // One lazy scrolling surface keeps field focus and the native sheet
    // controller stable across keyboard, width and text-scale changes.
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, bounds) => Padding(
          // A resized parent already excludes the keyboard. Modal sheets on
          // Android may instead receive the full height and need this inset.
          padding: EdgeInsets.only(
            bottom: bounds.maxHeight <= availableHeight + 24 ? 0 : bottomInset,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SizedBox(
                height: sheetHeight,
                child: _buildAudienceList(
                  context,
                  members,
                  leading: [
                    Semantics(
                      header: true,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          Space.md,
                          Space.sm,
                          Space.md,
                          Space.sm,
                        ),
                        child: Text(
                          widget.pickingMention
                              ? context.l.roomMentionParticipant
                              : context.l.listeners,
                          style: context.text.roomSheetTitle,
                        ),
                      ),
                    ),
                    if (_showSearch)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          Space.md,
                          0,
                          Space.md,
                          Space.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextFormField(
                              controller: _search,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: context.l.roomMentionSearchListeners,
                                prefixIcon: const Icon(Icons.search),
                              ),
                            ),
                            if (_hasMoreMembers || _needsReload) ...[
                              const SizedBox(height: Space.xxs),
                              Text(
                                context.l.audienceLoadedOnlyHint,
                                style: context.text.bodySmall?.copyWith(
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                  trailing: [
                    if (_loadError != null) _buildLoadError(context),
                    if (_loadError != null || _hasMoreMembers || _needsReload)
                      _buildPaginationControl(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAudienceList(
    BuildContext context,
    List<RoomSpeaker> members, {
    required List<Widget> leading,
    required List<Widget> trailing,
  }) {
    final query = _search.text.trim().toLowerCase();
    final visible = members.where((member) {
      if (widget.pickingMention &&
          (member.id == widget.currentUserId ||
              roomMentionName(member).isEmpty)) {
        return false;
      }
      return query.isEmpty ||
          roomMentionName(member).toLowerCase().contains(query) ||
          (member.name?.toLowerCase().contains(query) ?? false);
    }).toList();
    final empty = visible.isEmpty && (_isLoading || _loadError == null);
    final emptyContent = _isLoading
        ? const Center(child: SadaLoadingIndicator(showLabel: true))
        : EmptyContent(
            icon: Icons.groups_outlined,
            text: query.isNotEmpty
                ? context.l.audienceNoLoadedMatches
                : widget.pickingMention
                ? (_hasMoreMembers || _needsReload
                      ? context.l.audienceNoLoadedMatches
                      : context.l.roomMentionNoMatches)
                : (_hasMoreMembers || _needsReload
                      ? context.l.audienceListChanged
                      : context.l.noListeners),
          );

    return ListView.builder(
      controller: roomSheetScrollController(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount:
          leading.length + (empty ? 1 : visible.length) + trailing.length,
      itemBuilder: (context, index) {
        if (index < leading.length) return leading[index];
        index -= leading.length;
        if (empty) {
          return index == 0 ? emptyContent : trailing[index - 1];
        }
        if (index >= visible.length) return trailing[index - visible.length];
        final member = visible[index];
        final loaded =
            _loadedMembers.containsKey(member.id) ||
            (_pagePreview?.any((item) => item.id == member.id) ?? false);
        return RoomParticipantTile(
          key: ValueKey('room-audience-member-${member.id}'),
          participant: member,
          imageOrigin: widget.imageOrigin,
          subtitle: roomMemberNativeLanguageSubtitle(context, member),
          onTap: !_canLoad
              ? null
              : widget.pickingMention
              ? () => Navigator.of(context).pop(member)
              : () => showRoomParticipantQuickSheet(
                  context,
                  voice: widget.voice,
                  room: _snapshot,
                  participant: member,
                  currentUserId: widget.currentUserId,
                  imageOrigin: widget.imageOrigin,
                  loadedAudienceMember: loaded,
                  onKicked: _removeMember,
                ),
          trailing: widget.pickingMention
              ? null
              : RoomMemberActions(
                  voice: widget.voice,
                  room: _snapshot,
                  currentUserId: widget.currentUserId,
                  member: member,
                  loadedAudienceMember: loaded,
                  onKicked: _removeMember,
                ),
        );
      },
    );
  }

  Widget _buildLoadError(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
    child: Semantics(
      liveRegion: true,
      child: Text(context.l.audienceLoadFailed),
    ),
  );

  Widget _buildPaginationControl(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Center(
      child: TextButton.icon(
        onPressed: _isLoading || !_canLoad
            ? null
            : () => _loadPage(
                _needsReload
                    ? null
                    : _loadError == null
                    ? _nextCursor
                    : _failedCursor,
              ),
        icon: _isLoading
            ? const SizedBox.square(
                dimension: 18,
                child: SadaLoadingIndicator(strokeWidth: 2),
              )
            : Icon(
                _loadError == null && !_needsReload
                    ? Icons.expand_more
                    : Icons.refresh,
              ),
        label: Text(
          _loadError != null
              ? context.l.tryAgain
              : _needsReload
              ? context.l.audienceRefresh
              : context.l.loadMoreListeners,
        ),
      ),
    ),
  );

  void _removeMember(String userId) {
    if (mounted) {
      setState(() {
        _loadedMembers.remove(userId);
        _removedMembers.add(userId);
      });
    }
  }
}
