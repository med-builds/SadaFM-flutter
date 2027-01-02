import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

/// User-facing copy for a failed request.
///
/// [contextMessage] is the caller's already-localized sentence naming what
/// failed (for example "Couldn't load the listener list. Try again."); it
/// replaces the generic request-failed copy for server/unknown failures.
/// "Check your entries" is only shown when [isForm] is true: a 400/409/422
/// from a non-form action (join, follow, delete…) is not an entry problem,
/// so it falls back to [contextMessage] or the generic copy instead.
String requestMessage(
  BuildContext context,
  Object error, {
  String? contextMessage,
  bool isForm = false,
}) => switch (error) {
  ApiFailure(status: 401) => context.l.sessionExpired,
  ApiFailure(status: 403) => context.l.accessDenied,
  ApiFailure(status: 429) => context.l.tryLater,
  ApiFailure(status: 400 || 409 || 422) when isForm => context.l.checkEntries,
  TimeoutException() ||
  SocketException() ||
  http.ClientException() => context.l.connectionError,
  _ => contextMessage ?? context.l.requestFailed,
};

class RequestFeedback extends StatelessWidget {
  const RequestFeedback(
    this.error,
    this.retry, {
    this.contextMessage,
    this.isForm = false,
    super.key,
  });
  final Object error;
  final VoidCallback retry;
  final String? contextMessage;
  final bool isForm;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Space.xl),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            requestMessage(
              context,
              error,
              contextMessage: contextMessage,
              isForm: isForm,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        TextButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: Text(context.l.tryAgain),
        ),
      ],
    ),
  );
}
