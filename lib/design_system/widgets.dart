import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoDialogAction;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

extension LocalizedContext on BuildContext {
  AppLocalizations get l => AppLocalizations.of(this)!;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;

  // Material's default tonal buttons use the secondary role. SadaFM reserves
  // that role for social accents, so actionable tonal controls use Ocean.
  ButtonStyle get tonalActionStyle => FilledButton.styleFrom(
    backgroundColor: colors.primaryContainer,
    foregroundColor: colors.onPrimaryContainer,
  );
}

/// Non-interactive state cue; the label remains visible without color or motion.
class SadaStatusCue extends StatelessWidget {
  const SadaStatusCue({
    required this.icon,
    required this.label,
    this.color,
    this.maxLines,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color? color;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.colors.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 16, color: ink)),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(
            label,
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
            style: context.text.labelMedium?.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

/// Small, non-interactive event/feature mark; never replaces the event text.
class SadaAccentIcon extends StatelessWidget {
  const SadaAccentIcon({
    required this.icon,
    required this.accent,
    this.extent = 40,
    this.shape = SadaShapes.large,
    super.key,
  });

  final IconData icon;
  final SadaAccent accent;
  final double extent;
  final ShapeBorder shape;

  @override
  Widget build(BuildContext context) {
    final tone = accent.colors(context.colors);
    final wash = accent.wash(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: extent,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: wash == null ? tone.container : null,
            gradient: wash,
            shape: shape,
          ),
          child: Icon(icon, size: extent * 0.5, color: tone.onContainer),
        ),
      ),
    );
  }
}

/// One localized color cue tied to the time of a confirmed event. Rebuilding
/// or scrolling back never restarts its countdown.
class SadaEnergyMark extends StatelessWidget {
  const SadaEnergyMark({
    required this.eventAt,
    required this.accent,
    required this.child,
    this.radius,
    super.key,
  });

  final DateTime? eventAt;
  final Color accent;
  final BorderRadiusGeometry? radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final created = eventAt;
    final age = created == null ? null : DateTime.now().difference(created);
    final fresh = age != null && !age.isNegative && age < SadaMotion.extended;
    return SadaEnergySweep(
      active: fresh,
      age: age ?? Duration.zero,
      eventKey: created == null ? null : ValueKey(created),
      accent: accent,
      radius: radius,
      child: child,
    );
  }
}

/// Emphasizes a newly confirmed state while preserving its static label.
/// Already-ready widgets start quietly, including recycled list rows.
class SadaStateArrival extends StatefulWidget {
  const SadaStateArrival({
    required this.identity,
    required this.ready,
    required this.accent,
    required this.child,
    this.eventAt,
    super.key,
  });

  final Object identity;
  final bool ready;
  final Color accent;
  final Widget child;

  /// A separately timestamped fresh event can qualify even on first display.
  final DateTime? eventAt;

  @override
  State<SadaStateArrival> createState() => _SadaStateArrivalState();
}

class _SadaStateArrivalState extends State<SadaStateArrival> {
  DateTime? _confirmedAt;

  @override
  void didUpdateWidget(SadaStateArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity || !widget.ready) {
      _confirmedAt = null;
    } else if (!oldWidget.ready) {
      _confirmedAt = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) => SadaEnergyMark(
    eventAt: widget.ready ? (_confirmedAt ?? widget.eventAt) : null,
    accent: widget.accent,
    radius: SadaShapes.small.borderRadius,
    child: widget.child,
  );
}

/// A short accent that travels from the leading edge to the trailing edge.
/// The child and its hit target stay fixed; this never carries state by itself.
class SadaEnergySweep extends StatelessWidget {
  const SadaEnergySweep({
    required this.active,
    required this.accent,
    required this.child,
    this.age = Duration.zero,
    this.eventKey,
    this.radius,
    this.strokeWidth = 0,
    super.key,
  });

  final bool active;
  final Color accent;
  final Widget child;
  final Duration age;
  final Key? eventKey;
  final BorderRadiusGeometry? radius;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    const lifetime = SadaMotion.extended;
    final direction = Directionality.of(context);
    final show =
        active &&
        age < lifetime &&
        !MediaQuery.highContrastOf(context) &&
        !SadaMotion.shouldReduceMotion(context);
    final sweep = show
        ? Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  key: eventKey,
                  duration: lifetime - age,
                  tween: Tween(
                    begin: age.inMicroseconds / lifetime.inMicroseconds,
                    end: 1,
                  ),
                  builder: (context, progress, _) {
                    if (progress >= 1) return const SizedBox.shrink();
                    final head = progress * 1.34 - .04;
                    final strength =
                        (progress * 8).clamp(0.0, 1.0) *
                        ((1 - progress) * 4).clamp(0.0, 1.0);
                    final gradient = LinearGradient(
                      begin: AlignmentDirectional(head * 2 - 1.78, 0),
                      end: AlignmentDirectional(head * 2 - .93, 0),
                      stops: const [0, .35, .9, 1],
                      colors: [
                        accent.withValues(alpha: 0),
                        accent.withValues(alpha: .12 * strength),
                        accent.withValues(
                          alpha: (strokeWidth > 0 ? .60 : .38) * strength,
                        ),
                        accent.withValues(alpha: 0),
                      ],
                    );
                    return CustomPaint(
                      painter: _EnergySweepPainter(
                        gradient: gradient,
                        direction: direction,
                        radius: radius?.resolve(direction),
                        strokeWidth: strokeWidth,
                      ),
                    );
                  },
                ),
              ),
            ),
          )
        : null;
    return Stack(
      children: [
        if (sweep != null && strokeWidth == 0) sweep,
        // Keep the icon ahead of its wash and keep its element mounted as the
        // optional painter comes and goes during live audio updates.
        KeyedSubtree(key: const ValueKey('energy-content'), child: child),
        if (sweep != null && strokeWidth > 0) sweep,
      ],
    );
  }
}

class _EnergySweepPainter extends CustomPainter {
  const _EnergySweepPainter({
    required this.gradient,
    required this.direction,
    required this.radius,
    required this.strokeWidth,
  });

  final LinearGradient gradient;
  final TextDirection direction;
  final BorderRadius? radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bounds = strokeWidth == 0 ? rect : rect.deflate(strokeWidth / 2);
    final paint = Paint()
      ..shader = gradient.createShader(rect, textDirection: direction);
    if (strokeWidth > 0) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
    }
    final corners = radius;
    if (corners == null) {
      canvas.drawOval(bounds, paint);
    } else {
      canvas.drawRRect(corners.toRRect(bounds), paint);
    }
  }

  @override
  bool shouldRepaint(_EnergySweepPainter oldDelegate) =>
      gradient != oldDelegate.gradient ||
      direction != oldDelegate.direction ||
      radius != oldDelegate.radius ||
      strokeWidth != oldDelegate.strokeWidth;
}

/// The one avatar cache policy, owned by the design system.
///
/// - URLs are versioned by the server; a changed avatar is a new URL, so
///   entries are keyed by the full resolved URL ([cacheKey]) and never
///   revalidated in place.
/// - Only https images load ([resolve]); relative paths resolve against
///   the configured image origin and must still land on https.
/// - Decode at display size; initials show while loading and on error.
/// - Implementations that cache bytes (memory or disk) stay within the
///   bounds below and refresh entries older than [maxAge].
///
/// PersonAvatar is the reference implementation. CachedAvatar
/// (features/notifications, used by chats/alerts) still carries its own
/// copy of these bounds/resolution; migrate it to this policy and delete
/// its constants — values already match.
abstract final class SadaAvatarCachePolicy {
  static const maxAge = Duration(days: 7);
  static const maxEntryBytes = 512 * 1024;
  static const maxEntries = 100;
  static const maxTotalBytes = 10 * 1024 * 1024;

  static Uri? resolve(String? imageUrl, Uri? imageOrigin) {
    if (imageUrl == null || imageUrl.isEmpty) return null;
    final uri = Uri.tryParse(imageUrl);
    if (uri == null) return null;
    if (uri.hasScheme) return uri.scheme == 'https' ? uri : null;
    if (uri.hasAuthority || imageOrigin == null) return null;
    final resolved = imageOrigin.resolveUri(uri);
    return resolved.scheme == 'https' ? resolved : null;
  }

  /// Preset avatars are SVG (`/avatars/preset-N.svg`); raster decoders
  /// cannot render them, so they need the SVG renderer.
  static bool isSvg(Uri uri) => uri.path.toLowerCase().endsWith('.svg');

  /// Stable file/memory key for a resolved avatar URL (FNV-1a).
  static String cacheKey(Uri uri) {
    var hash = 0x811c9dc5;
    for (final unit in uri.toString().codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return 'avatar_${hash.toRadixString(16)}';
  }
}

class PersonAvatar extends StatelessWidget {
  const PersonAvatar(
    this.name, {
    super.key,
    this.radius = 24,
    this.imageUrl,
    this.imageOrigin,
  });
  final String name;
  final double radius;
  final String? imageUrl;
  final Uri? imageOrigin;

  Uri? get resolvedImage =>
      SadaAvatarCachePolicy.resolve(imageUrl, imageOrigin);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tones = [
      (c.tertiaryContainer, c.onTertiaryContainer),
      (c.primaryContainer, c.onPrimaryContainer),
      (c.secondaryContainer, c.onSecondaryContainer),
    ];
    final (bg, fg) =
        tones[name.codeUnits.fold<int>(0, (sum, n) => sum + n) % tones.length];
    // The initial follows the system text scaler, fitted inside the circle
    // so enlarged text never clips or pushes the avatar wider.
    final initials = SizedBox.square(
      dimension: radius * 2,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(radius * 0.18),
          child: Text(
            name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: TextStyle(fontSize: radius, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
    final uri = resolvedImage;
    // Decode at display size instead of the uploaded original.
    final cacheSize = (radius * 2 * MediaQuery.devicePixelRatioOf(context))
        .round();
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        foregroundColor: fg,
        child: uri == null
            ? initials
            : SadaAvatarCachePolicy.isSvg(uri)
            ? ClipOval(
                child: SvgPicture.network(
                  uri.toString(),
                  width: radius * 2,
                  height: radius * 2,
                  fit: BoxFit.cover,
                  placeholderBuilder: (context) => Center(child: initials),
                  errorBuilder: (context, error, stackTrace) =>
                      Center(child: initials),
                ),
              )
            : ClipOval(
                child: Image.network(
                  uri.toString(),
                  width: radius * 2,
                  height: radius * 2,
                  cacheWidth: cacheSize,
                  cacheHeight: cacheSize,
                  fit: BoxFit.cover,
                  // Keep the previous picture while a changed avatar loads
                  // instead of flashing initials.
                  gaplessPlayback: true,
                  loadingBuilder: (context, child, progress) =>
                      progress == null ? child : Center(child: initials),
                  errorBuilder: (context, error, stackTrace) =>
                      Center(child: initials),
                ),
              ),
      ),
    );
  }
}

/// A compact exclusive-filter strip; larger system text wraps naturally.
class SadaFilterRow extends StatelessWidget {
  const SadaFilterRow({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (SadaLayout.stacksForLargeText(context, at: 14)) {
      return Wrap(spacing: Space.sm, runSpacing: Space.xs, children: children);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(spacing: Space.sm, children: children),
    );
  }
}

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.scrollController,
    this.topPadding = Space.md,
    this.bottomPadding = Space.xl,
  }) : itemCount = null,
       itemBuilder = null;

  const PageBody.builder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.scrollController,
    this.topPadding = Space.md,
    this.bottomPadding = Space.xl,
  }) : children = const [];

  final List<Widget> children;
  final int? itemCount;
  final IndexedWidgetBuilder? itemBuilder;
  final ScrollController? scrollController;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final horizontalPadding = SadaLayout.pageInset(bounds.maxWidth);
      final padding = EdgeInsets.fromLTRB(
        horizontalPadding,
        topPadding,
        horizontalPadding,
        bottomPadding,
      );
      if (itemBuilder case final builder?) {
        return ListView.builder(
          controller: scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: padding,
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: itemCount,
          itemBuilder: builder,
        );
      }
      return ListView(
        controller: scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: padding,
        children: children,
      );
    },
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {this.subtitle, this.trailing, super.key});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: context.text.sectionTitle),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
        ],
      ),
      if (subtitle != null) ...[
        const SizedBox(height: Space.xs),
        Text(subtitle!, style: context.text.bodyMedium),
      ],
    ],
  );
}

class EmptyContent extends StatelessWidget {
  const EmptyContent({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });
  final IconData icon;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: Space.xxxxl + Space.sm,
            height: Space.xxxxl + Space.sm,
            decoration: ShapeDecoration(
              color: context.colors.primaryContainer,
              shape: SadaShapes.expressiveSurface,
            ),
            child: Icon(
              icon,
              size: Space.xl,
              color: context.colors.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: Space.lg),
          Text(
            text,
            textAlign: TextAlign.center,
            style: context.text.titleMedium,
          ),
          if (action != null) ...[const SizedBox(height: Space.md), action!],
        ],
      ),
    ),
  );
}

Future<bool> confirmAction(
  BuildContext context,
  String title, {
  String? description,
  required String action,
  bool isDestructive = false,
  IconData? icon,
  String? cancelLabel,
}) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => actionConfirmationDialog(
        context,
        title,
        description: description,
        action: action,
        isDestructive: isDestructive,
        icon: icon,
        cancelLabel: cancelLabel,
      ),
    ) ??
    false;

Widget actionConfirmationDialog(
  BuildContext c,
  String title, {
  String? description,
  required String action,
  bool isDestructive = false,
  IconData? icon,
  String? cancelLabel,
}) {
  final platform = Theme.of(c).platform;
  final isCupertino =
      platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  final cancel = isCupertino
      ? CupertinoDialogAction(
          onPressed: () => Navigator.pop(c, false),
          child: Text(cancelLabel ?? c.l.cancel),
        )
      : TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(cancelLabel ?? c.l.cancel),
        );
  final confirm = isCupertino
      ? CupertinoDialogAction(
          isDestructiveAction: isDestructive,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        )
      : FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(
                  backgroundColor: c.colors.error,
                  foregroundColor: c.colors.onError,
                )
              : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        );

  return AlertDialog.adaptive(
    icon: icon == null ? null : Icon(icon),
    title: Text(title),
    content: description == null ? null : Text(description),
    actions: [cancel, confirm],
  );
}
