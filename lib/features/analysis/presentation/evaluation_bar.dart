import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/training/puzzle_evaluator.dart';

/// An engine score for the bar beside the board, from White's perspective.
@immutable
final class EngineScore {
  const EngineScore({this.centipawns, this.mate, required this.whiteToMove});

  final int? centipawns;
  final int? mate;

  /// Decides who won when [mate] is 0: the side to move has been mated.
  final bool whiteToMove;

  bool get hasValue => centipawns != null || mate != null;

  bool get _whiteMates => switch (mate!) {
    0 => !whiteToMove,
    final moves => moves > 0,
  };

  /// White's share of the bar, from 0 to 1.
  ///
  /// Uses Lichess's winning-chances curve, so early advantages move the bar
  /// more than extra material in a won position.
  double get whiteShare {
    if (mate != null) return _whiteMates ? 1 : 0;
    final value = (centipawns ?? 0).clamp(-1000, 1000);
    return 1 / (1 + math.exp(-0.00368208 * value));
  }

  /// Short text that fits the bar, such as `+0.4`, `−1.2` or `M3`.
  String get label {
    if (mate case final moves?) {
      if (moves == 0) return '#';
      return '${moves < 0 ? '−' : ''}M${moves.abs()}';
    }
    final value = centipawns;
    if (value == null) return '';
    final text = (value.abs() / 100).toStringAsFixed(1);
    if (text == '0.0') return text;
    return '${value > 0 ? '+' : '−'}$text';
  }

  String get spoken {
    if (mate case final moves?) {
      final side = _whiteMates ? 'White' : 'Black';
      if (moves == 0) return 'Checkmate, $side wins';
      return 'Mate in ${moves.abs()} for $side';
    }
    final value = centipawns;
    if (value == null) return 'Not available';
    if (value == 0) return 'Equal';
    return '${(value.abs() / 100).toStringAsFixed(1)} '
        'in favor of ${value > 0 ? 'White' : 'Black'}';
  }

  @override
  bool operator ==(Object other) =>
      other is EngineScore &&
      other.centipawns == centipawns &&
      other.mate == mate &&
      other.whiteToMove == whiteToMove;

  @override
  int get hashCode => Object.hash(centipawns, mate, whiteToMove);
}

/// A vertical evaluation bar, meant to stand beside a board of equal height.
///
/// White's share grows from White's side of the board. While a new position
/// is searched, [score] is null: the fill stays where it was, so the bar
/// doesn't jump on every move, but the old number is never shown.
final class EvaluationBar extends StatefulWidget {
  const EvaluationBar({
    required this.score,
    required this.orientation,
    super.key,
  });

  static const double width = 24;

  final EngineScore? score;
  final PuzzleSide orientation;

  @override
  State<EvaluationBar> createState() => _EvaluationBarState();
}

final class _EvaluationBarState extends State<EvaluationBar> {
  static const _white = Color(0xFFF2F2F2);
  static const _black = Color(0xFF3A3A3A);

  double _share = 0.5;

  @override
  void initState() {
    super.initState();
    _updateShare();
  }

  @override
  void didUpdateWidget(covariant EvaluationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateShare();
  }

  void _updateShare() {
    final score = widget.score;
    if (score != null && score.hasValue) _share = score.whiteShare;
  }

  @override
  Widget build(BuildContext context) {
    final score = widget.score;
    final whiteAtBottom = widget.orientation == PuzzleSide.white;
    final whiteEnd = whiteAtBottom
        ? Alignment.bottomCenter
        : Alignment.topCenter;
    // The number sits at the leading side's end, always on its own color.
    final whiteLeads = _share >= 0.5;
    return Semantics(
      container: true,
      label: 'Engine evaluation',
      value: score?.spoken ?? 'Analyzing',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: _black),
            AnimatedFractionallySizedBox(
              key: const ValueKey<String>('evaluation-bar-white'),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              alignment: whiteEnd,
              widthFactor: 1,
              heightFactor: _share,
              child: const ColoredBox(color: _white),
            ),
            if (score != null && score.hasValue)
              Align(
                alignment: whiteLeads ? whiteEnd : -whiteEnd,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 1,
                    vertical: 4,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      score.label,
                      key: const ValueKey<String>('evaluation-bar-score'),
                      maxLines: 1,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: whiteLeads ? _black : _white,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
