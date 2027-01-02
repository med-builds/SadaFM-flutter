import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/expressive_navigation.dart';
import 'package:sadafm_mobile/design_system/keyboard_visibility.dart';
import 'package:sadafm_mobile/design_system/platform_navigation.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

/// Common native tab composition. Routes own navigation and account/session
/// state; this widget only adapts the shell and positions the active room bar.
///
/// Shell behaviour owned here:
/// - Re-tapping the selected tab pops that branch to its root, or scrolls
///   it to the top when already at the root.
/// - The keyboard hides the Create action only (DESIGN: "Hide the FAB
///   while the keyboard is open"); the tab bar itself stays.
/// - Badge counts keep their last known value while a count is unknown
///   (loading/error), instead of flashing to zero. Callers pass
///   [chatBadgeKnown]/[alertBadgeKnown] false in that state; the router
///   still owns building destination icons from the same counts.
class SadaTabScaffold extends StatefulWidget {
  const SadaTabScaffold({
    required this.body,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    required this.createLabel,
    required this.onCreate,
    required this.roomBar,
    required this.chatBadge,
    required this.alertBadge,
    this.chatBadgeKnown = true,
    this.alertBadgeKnown = true,
    this.extendDiscovery = false,
    this.capsuleTucked = false,
    this.onCapsuleFocusChanged,
    super.key,
  });

  final Widget body;
  final List<SadaTabDestination> destinations;
  final int selectedIndex, chatBadge, alertBadge;
  final bool chatBadgeKnown, alertBadgeKnown;
  final ValueChanged<int> onSelect;
  final String createLabel;
  final VoidCallback? onCreate;
  final Widget Function(bool compact, bool includeBottomInset) roomBar;
  final bool extendDiscovery, capsuleTucked;
  final ValueChanged<bool>? onCapsuleFocusChanged;

  @override
  State<SadaTabScaffold> createState() => _SadaTabScaffoldState();
}

class _SadaTabScaffoldState extends State<SadaTabScaffold> {
  final _contentKey = GlobalKey();
  late int _chatBadge = widget.chatBadge;
  late int _alertBadge = widget.alertBadge;

  @override
  void didUpdateWidget(SadaTabScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.chatBadgeKnown) _chatBadge = widget.chatBadge;
    if (widget.alertBadgeKnown) _alertBadge = widget.alertBadge;
  }

  void _select(int index) {
    if (index != widget.selectedIndex) {
      widget.onSelect(index);
      return;
    }
    _popToRootOrScrollTop();
  }

  /// Branch navigators sit under the shell body in destination order
  /// (StatefulShellRoute keeps every branch mounted). Only the selected
  /// branch is popped/scrolled; other tabs keep their stacks.
  void _popToRootOrScrollTop() {
    final root = _contentKey.currentContext;
    if (root == null) return;
    final navigators = <NavigatorState>[];
    void collect(Element element) {
      if (element is StatefulElement && element.state is NavigatorState) {
        navigators.add(element.state as NavigatorState);
        return; // Branch content is handled through its navigator.
      }
      element.visitChildElements(collect);
    }

    root.visitChildElements(collect);
    final branch =
        navigators.length == widget.destinations.length &&
            widget.selectedIndex < navigators.length
        ? navigators[widget.selectedIndex]
        : navigators.firstOrNull;
    if (branch != null && branch.canPop()) {
      branch.popUntil((route) => route.isFirst);
      return;
    }
    // Already at the root: scroll the branch's scrollables to the top.
    final scope = branch?.context ?? root;
    final positions = <ScrollPosition>[];
    void collectScroll(Element element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final position = (element.state as ScrollableState).position;
        if (position.hasPixels && position.pixels > 0) {
          positions.add(position);
        }
      }
      element.visitChildElements(collectScroll);
    }

    scope.visitChildElements(collectScroll);
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    for (final position in positions) {
      if (reduceMotion) {
        position.jumpTo(0);
      } else {
        unawaited(
          position.animateTo(
            0,
            duration: SadaMotion.standard,
            curve: SadaMotion.effectsCurve,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final wide = bounds.maxWidth >= SadaBreakpoints.navigationRail;
      final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
      final behindAppleTabs =
          !wide &&
          !keyboard &&
          widget.selectedIndex != 0 &&
          SadaPlatformNavigation.usesAppleBar(context);
      final floatingDiscovery =
          widget.extendDiscovery &&
          !wide &&
          !keyboard &&
          widget.selectedIndex == 0 &&
          !SadaPlatformNavigation.usesMobileBar(context);

      return Scaffold(
        extendBody: behindAppleTabs || floatingDiscovery,
        body: Row(
          children: [
            if (wide)
              SafeArea(
                child: NavigationRail(
                  selectedIndex: widget.selectedIndex,
                  onDestinationSelected: _select,
                  labelType: NavigationRailLabelType.all,
                  scrollable: true,
                  // Keyboard hides Create only, never the destinations.
                  leading: keyboard
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(bottom: Space.lg),
                          child: IconButton.filled(
                            tooltip: widget.createLabel,
                            onPressed: widget.onCreate,
                            style: SadaExpressiveNavigation.createButtonStyle(
                              context,
                            ),
                            icon: const Icon(Icons.add),
                          ),
                        ),
                  destinations: [
                    for (final item in widget.destinations)
                      NavigationRailDestination(
                        icon: item.icon,
                        selectedIcon: item.selectedIcon,
                        label: Semantics(
                          hint: item.hint,
                          child: Text(item.label),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              key: const ValueKey('sada-tab-content'),
              child: KeyedSubtree(
                key: _contentKey,
                child: Column(
                  children: [
                    Expanded(
                      child: SadaKeyboardVisibility(
                        visible: keyboard,
                        child: widget.body,
                      ),
                    ),
                    widget.roomBar(
                      keyboard || widget.selectedIndex == 2,
                      wide || keyboard || behindAppleTabs,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        // The tab bar stays while typing; only Create (the FAB role)
        // hides, per DESIGN.
        bottomNavigationBar: wide
            ? null
            : SadaPlatformNavigation(
                chatBadge: _chatBadge,
                alertBadge: _alertBadge,
                showCreate: widget.selectedIndex != 2 && !keyboard,
                capsuleTucked: widget.capsuleTucked,
                onCapsuleFocusChanged: widget.onCapsuleFocusChanged,
                createLabel: widget.createLabel,
                onCreate: widget.onCreate,
                selectedIndex: widget.selectedIndex,
                onSelect: _select,
                destinations: widget.destinations,
              ),
      );
    },
  );
}
