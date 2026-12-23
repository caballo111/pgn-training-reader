import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Actions supplied by the book that owns a reading surface.
final class StudyBlockActions {
  const StudyBlockActions({
    this.onPrevious,
    this.onToggleMode,
    this.onNext,
    this.nextLabel = 'Next block',
    this.solving = false,
    this.extraMenuItems = const [],
  });

  final VoidCallback? onPrevious;
  final VoidCallback? onToggleMode;
  final VoidCallback? onNext;
  final String nextLabel;
  final bool solving;
  final List<StudyMenuAction> extraMenuItems;
}

/// The bottom bar shared by reading, solving and review boards.
///
/// Slots always come in the same order: the overflow menu first, then up to
/// two labelled actions, then previous and next grouped at the trailing edge.
/// Navigation is left out on screens that never move between blocks, rather
/// than shown disabled. Every other secondary action lives in the overflow
/// menu.
final class StudyActionToolbar extends StatelessWidget {
  const StudyActionToolbar({
    this.onPreviousBlock,
    this.onToggleMode,
    this.solving = false,
    this.onReset,
    this.onAnalyze,
    this.onNextBlock,
    this.nextLabel = 'Next block',
    this.onFlip,
    this.onToggleBoardSize,
    this.compactBoard = false,
    this.primaryActions = const [],
    this.extraMenuItems = const [],
    this.showBlockNavigation,
    this.labelNextBlock = false,
    super.key,
  });

  final VoidCallback? onPreviousBlock;
  final VoidCallback? onToggleMode;
  final bool solving;
  final VoidCallback? onReset;
  final VoidCallback? onAnalyze;
  final VoidCallback? onNextBlock;
  final String nextLabel;
  final VoidCallback? onFlip;
  final VoidCallback? onToggleBoardSize;
  final bool compactBoard;

  /// Actions used often on this screen. They take the labelled slots before
  /// the mode, reset and analysis actions, and overflow when space runs out.
  final List<StudyMenuAction> primaryActions;
  final List<StudyMenuAction> extraMenuItems;

  /// Whether this screen navigates between blocks. When true, both slots
  /// show, disabled while a callback is null. When false, they are left out.
  /// When null, they show only if either callback is set, so screens that
  /// never move between blocks don't show controls that can't work.
  final bool? showBlockNavigation;

  /// Shows Next as a labelled button, for screens where moving on is the main
  /// action, such as review. Previous then shows only when it can be used.
  final bool labelNextBlock;

  /// Kept free for a labelled Next when deciding which actions fit.
  static const double _minLabelledNextWidth = 148;
  static const double _nextIconSize = 18;
  static const double _nextIconGap = 4;
  static const double _nextEndMargin = 4;
  static const EdgeInsetsDirectional _nextPadding = EdgeInsetsDirectional.only(
    start: 14,
    end: 12,
  );

  static const double _slotWidth = 72;
  static const double _iconSlot = 48;

  @override
  Widget build(BuildContext context) {
    final labelled = <_BarAction>[
      for (final action in primaryActions)
        _BarAction(
          label: action.label,
          shortLabel: action.shortLabel ?? action.label,
          icon: Icon(action.icon),
          menuIcon: action.icon,
          onPressed: action.onSelected,
        ),
      if (onToggleMode != null)
        _BarAction(
          label: solving ? 'Switch to read mode' : 'Switch to solve mode',
          shortLabel: solving ? 'Read' : 'Solve',
          icon: solving
              ? const Icon(Icons.menu_book_outlined)
              : const StudySolveIcon(),
          menuIcon: solving
              ? Icons.menu_book_outlined
              : Icons.extension_outlined,
          onPressed: onToggleMode!,
        ),
      if (onReset != null)
        _BarAction(
          label: 'Reset board',
          shortLabel: 'Reset',
          icon: const Icon(Icons.restart_alt),
          menuIcon: Icons.restart_alt,
          onPressed: onReset!,
        ),
      if (onAnalyze != null)
        _BarAction(
          label: 'Analyze position',
          shortLabel: 'Analyze',
          icon: const Icon(Icons.biotech_outlined),
          menuIcon: Icons.biotech_outlined,
          onPressed: onAnalyze!,
        ),
    ];
    final secondary = <StudyMenuAction>[
      if (onFlip != null)
        StudyMenuAction(
          'Flip board',
          Icons.flip_camera_android_outlined,
          onFlip!,
        ),
      if (onToggleBoardSize != null)
        StudyMenuAction(
          compactBoard ? 'Expand board' : 'Compact board',
          compactBoard ? Icons.expand : Icons.compress,
          onToggleBoardSize!,
        ),
      ...extraMenuItems,
    ];
    final navigates =
        showBlockNavigation ?? (onPreviousBlock != null || onNextBlock != null);
    if (!navigates && labelled.isEmpty && secondary.isEmpty) {
      return const SizedBox.shrink();
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showPrevious =
              navigates && (!labelNextBlock || onPreviousBlock != null);
          final previousWidth = showPrevious ? _iconSlot : 0.0;
          var navigationWidth = previousWidth;
          if (navigates) {
            navigationWidth += labelNextBlock
                ? _minLabelledNextWidth
                : _iconSlot;
          }
          final inline = _labelledSlotsThatFit(
            width: constraints.maxWidth,
            candidates: labelled.length,
            hasSecondary: secondary.isNotEmpty,
            navigationWidth: navigationWidth,
          );
          final overflowItems = <StudyMenuAction>[
            for (final action in labelled.skip(inline))
              StudyMenuAction(action.label, action.menuIcon, action.onPressed),
            ...secondary,
          ];
          // Next grows into the room the other actions leave, up to the width
          // of its label. Any label still too long shrinks to fit.
          final nextWidth = math.min(
            _labelledNextWidth(context),
            math.max(
              _iconSlot,
              constraints.maxWidth -
                  8 -
                  (overflowItems.isEmpty ? 0 : _iconSlot) -
                  inline * _slotWidth -
                  previousWidth,
            ),
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                // The overflow menu always takes the first slot, so it never
                // sits beside Next.
                if (overflowItems.isNotEmpty)
                  _OverflowMenu(items: overflowItems),
                for (final action in labelled.take(inline))
                  _LabelledButton(action: action),
                const Spacer(),
                if (showPrevious)
                  IconButton(
                    tooltip: 'Previous block',
                    constraints: const BoxConstraints(
                      minWidth: _iconSlot,
                      minHeight: _iconSlot,
                    ),
                    onPressed: onPreviousBlock,
                    icon: const Icon(Icons.skip_previous),
                  ),
                if (navigates && labelNextBlock)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: _nextEndMargin,
                    ),
                    child: Tooltip(
                      message: nextLabel,
                      excludeFromSemantics: true,
                      child: FilledButton.tonal(
                        onPressed: onNextBlock,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          maximumSize: Size(
                            nextWidth - _nextEndMargin,
                            double.infinity,
                          ),
                          padding: _nextPadding,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(nextLabel, maxLines: 1),
                              ),
                            ),
                            const SizedBox(width: _nextIconGap),
                            Icon(_nextIcon, size: _nextIconSize),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (navigates)
                  IconButton(
                    tooltip: nextLabel,
                    constraints: const BoxConstraints(
                      minWidth: _iconSlot,
                      minHeight: _iconSlot,
                    ),
                    onPressed: onNextBlock,
                    icon: Icon(_nextIcon),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  IconData get _nextIcon => nextLabel == 'Back to book'
      ? Icons.library_books_outlined
      : Icons.skip_next;

  /// The width the labelled Next needs to show its whole label.
  double _labelledNextWidth(BuildContext context) {
    if (!labelNextBlock) return 0;
    final painter = TextPainter(
      text: TextSpan(
        text: nextLabel,
        style: DefaultTextStyle.of(context).style
            .merge(Theme.of(context).textTheme.labelLarge),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final label = painter.width.ceilToDouble();
    painter.dispose();
    return _nextPadding.horizontal +
        label +
        _nextIconGap +
        _nextIconSize +
        _nextEndMargin;
  }

  static int _labelledSlotsThatFit({
    required double width,
    required int candidates,
    required bool hasSecondary,
    required double navigationWidth,
  }) {
    final cap = candidates < 2 ? candidates : 2;
    for (var slots = cap; slots >= 0; slots--) {
      final needsMenu = hasSecondary || slots < candidates;
      final used =
          8 +
          (needsMenu ? _iconSlot : 0) +
          navigationWidth +
          slots * _slotWidth;
      if (used <= width) return slots;
    }
    return 0;
  }
}

/// One action that can sit in a labelled slot or in the overflow menu.
final class _BarAction {
  const _BarAction({
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.menuIcon,
    required this.onPressed,
  });

  final String label;
  final String shortLabel;
  final Widget icon;
  final IconData menuIcon;
  final VoidCallback onPressed;
}

/// An icon with a short caption, so the bar says what each button does.
final class _LabelledButton extends StatelessWidget {
  const _LabelledButton({required this.action});

  final _BarAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Tooltip(
      message: action.label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: action.label,
        excludeSemantics: true,
        child: SizedBox(
          width: StudyActionToolbar._slotWidth,
          height: 56,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: action.onPressed,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: KeyedSubtree(
                    key: ValueKey(action.label),
                    child: IconTheme.merge(
                      data: IconThemeData(
                        size: 22,
                        color: theme.colorScheme.onSurface,
                      ),
                      child: action.icon,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  action.shortLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _OverflowMenu extends StatelessWidget {
  const _OverflowMenu({required this.items});

  final List<StudyMenuAction> items;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: 'More board actions',
    style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
    position: PopupMenuPosition.over,
    icon: const Icon(Icons.more_vert),
    constraints: const BoxConstraints(minWidth: 200),
    onSelected: (index) => items[index].onSelected(),
    itemBuilder: (context) => [
      for (var i = 0; i < items.length; i++)
        PopupMenuItem(
          value: i,
          child: Row(
            children: [
              Icon(items[i].icon, size: 20),
              const SizedBox(width: 12),
              Flexible(child: Text(items[i].label)),
            ],
          ),
        ),
    ],
  );
}

final class StudyMenuAction {
  const StudyMenuAction(
    this.label,
    this.icon,
    this.onSelected, {
    this.shortLabel,
  });

  /// Full name, used in the overflow menu and as the tooltip.
  final String label;
  final IconData icon;
  final VoidCallback onSelected;

  /// One or two words shown under the icon when the action sits in the bar.
  final String? shortLabel;
}

/// Crossed swords distinguish puzzle solving from passive reading.
final class StudySolveIcon extends StatelessWidget {
  const StudySolveIcon({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 24,
    child: CustomPaint(
      painter: _CrossedSwordsPainter(
        IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

/// Material Symbols Outlined `swords`, scaled from its 960-unit em box into a
/// 24x24 icon box. Glyph geometry © Google LLC, Apache License 2.0; see
/// THIRD_PARTY_NOTICES.md. Source:
/// https://fonts.google.com/icons?selected=Material+Symbols+Outlined:swords
final Path _swordsGlyph = Path()
  ..moveTo(19.05, 21.6)
  ..lineTo(16.125, 18.7)
  ..lineTo(13.925, 20.9)
  ..lineTo(13.225, 20.2)
  ..quadraticBezierTo(12.65, 19.625, 12.65, 18.775)
  ..quadraticBezierTo(12.65, 17.925, 13.225, 17.35)
  ..lineTo(17.45, 13.125)
  ..quadraticBezierTo(18.025, 12.55, 18.875, 12.55)
  ..quadraticBezierTo(19.725, 12.55, 20.3, 13.125)
  ..lineTo(21.0, 13.825)
  ..lineTo(18.8, 16.025)
  ..lineTo(21.7, 18.95)
  ..quadraticBezierTo(22.0, 19.25, 22.0, 19.65)
  ..quadraticBezierTo(22.0, 20.05, 21.7, 20.35)
  ..lineTo(20.45, 21.6)
  ..quadraticBezierTo(20.15, 21.9, 19.75, 21.9)
  ..quadraticBezierTo(19.35, 21.9, 19.05, 21.6)
  ..close()
  ..moveTo(22.0, 5.9)
  ..lineTo(10.65, 17.25)
  ..lineTo(10.775, 17.35)
  ..quadraticBezierTo(11.35, 17.925, 11.35, 18.775)
  ..quadraticBezierTo(11.35, 19.625, 10.775, 20.2)
  ..lineTo(10.075, 20.9)
  ..lineTo(7.875, 18.7)
  ..lineTo(4.95, 21.6)
  ..quadraticBezierTo(4.65, 21.9, 4.25, 21.9)
  ..quadraticBezierTo(3.85, 21.9, 3.55, 21.6)
  ..lineTo(2.3, 20.35)
  ..quadraticBezierTo(2.0, 20.05, 2.0, 19.65)
  ..quadraticBezierTo(2.0, 19.25, 2.3, 18.95)
  ..lineTo(5.2, 16.025)
  ..lineTo(3.0, 13.825)
  ..lineTo(3.7, 13.125)
  ..quadraticBezierTo(4.275, 12.55, 5.125, 12.55)
  ..quadraticBezierTo(5.975, 12.55, 6.55, 13.125)
  ..lineTo(6.65, 13.25)
  ..lineTo(18.0, 1.9)
  ..lineTo(22.0, 1.9)
  ..lineTo(22.0, 5.9)
  ..close()
  ..moveTo(8.35, 9.425)
  ..lineTo(8.95, 8.85)
  ..lineTo(9.525, 8.25)
  ..lineTo(8.95, 8.85)
  ..lineTo(8.35, 9.425)
  ..close()
  ..moveTo(6.95, 10.85)
  ..lineTo(2.0, 5.9)
  ..lineTo(2.0, 1.9)
  ..lineTo(6.0, 1.9)
  ..lineTo(10.95, 6.85)
  ..lineTo(9.525, 8.25)
  ..lineTo(5.175, 3.9)
  ..lineTo(4.0, 3.9)
  ..lineTo(4.0, 5.075)
  ..lineTo(8.35, 9.425)
  ..lineTo(6.95, 10.85)
  ..close()
  ..moveTo(9.25, 15.825)
  ..lineTo(20.0, 5.075)
  ..lineTo(20.0, 3.9)
  ..lineTo(18.825, 3.9)
  ..lineTo(8.075, 14.65)
  ..lineTo(9.25, 15.825)
  ..close()
  ..moveTo(9.25, 15.825)
  ..lineTo(8.65, 15.25)
  ..lineTo(8.075, 14.65)
  ..lineTo(8.65, 15.25)
  ..lineTo(9.25, 15.825)
  ..close();

final class _CrossedSwordsPainter extends CustomPainter {
  const _CrossedSwordsPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(
      _swordsGlyph,
      Paint()
        ..color = color
        ..isAntiAlias = true
        ..style = PaintingStyle.fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CrossedSwordsPainter oldDelegate) =>
      color != oldDelegate.color;
}
