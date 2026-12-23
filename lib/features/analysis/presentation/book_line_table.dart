import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../../domain/analysis/exploration_session.dart';

/// The authored moves that lead to an exploration's origin, as one
/// wrapping line of numbered moves, the way a game score reads.
///
/// The move that led to the position on the board is marked, and tapping a
/// move goes to the position after it. "Start" goes to the position before
/// the first move. Shows nothing when the origin is the starting position.
final class BookLineTable extends StatelessWidget {
  const BookLineTable({
    required this.origin,
    this.currentPly,
    this.onSelectPly,
    super.key,
  });

  final ExplorationOrigin origin;

  /// Moves played at the marked position. Defaults to the whole line; a
  /// negative value marks nothing.
  final int? currentPly;

  /// Called with the number of moves played at the chosen position.
  final ValueChanged<int>? onSelectPly;

  @override
  Widget build(BuildContext context) {
    final moves = bookLineMoves(origin);
    if (moves.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final numberStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final marked = currentPly ?? moves.length;
    final tokens = <Widget>[
      if (onSelectPly != null)
        _token(theme, text: 'Start', ply: 0, current: marked == 0),
    ];
    for (var i = 0; i < moves.length; i++) {
      final move = moves[i];
      if (move.white || i == 0) {
        tokens.add(
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              '${move.number}${move.white ? '.' : '...'}',
              style: numberStyle,
            ),
          ),
        );
      }
      tokens.add(
        _token(
          theme,
          text: move.san,
          spoken: move.label,
          ply: i + 1,
          current: marked == i + 1,
        ),
      );
    }

    return Semantics(
      container: true,
      label: 'Line to this position',
      value: moves.map((move) => move.label).join(', '),
      explicitChildNodes: onSelectPly != null,
      excludeSemantics: onSelectPly == null,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 4,
          children: tokens,
        ),
      ),
    );
  }

  Widget _token(
    ThemeData theme, {
    required String text,
    required int ply,
    required bool current,
    String? spoken,
  }) {
    final select = onSelectPly;
    final token = Container(
      padding: select == null
          ? const EdgeInsets.symmetric(horizontal: 4, vertical: 2)
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: current
          ? BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(6),
            )
          : null,
      child: Text(
        text,
        semanticsLabel: spoken,
        style: current
            ? theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              )
            : theme.textTheme.bodyMedium,
      ),
    );
    if (select == null) return token;
    return Semantics(
      button: true,
      selected: current,
      child: InkWell(
        key: ValueKey<String>('book-line-ply-$ply'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => select(ply),
        child: token,
      ),
    );
  }
}

/// One authored move on the way to an exploration's origin.
final class BookLineMove {
  const BookLineMove({
    required this.number,
    required this.white,
    required this.san,
  });

  final int number;
  final bool white;
  final String san;

  String get label => '$number${white ? '.' : '...'} $san';
}

/// Replays the origin's authored moves from its starting position.
///
/// Stops at the first move that can't be read or isn't legal, so a damaged
/// line shows as far as it is valid instead of failing.
List<BookLineMove> bookLineMoves(ExplorationOrigin origin) {
  final result = <BookLineMove>[];
  chess.Position position;
  try {
    position = chess.Chess.fromSetup(chess.Setup.parseFen(origin.startingFen));
  } on Object {
    return result;
  }
  for (final uci in origin.authoredMoves) {
    final move = chess.Move.parse(uci);
    if (move == null || !position.isLegal(move)) break;
    final white = position.turn == chess.Side.white;
    final number = position.fullmoves;
    final (next, san) = position.makeSan(move);
    result.add(BookLineMove(number: number, white: white, san: san));
    position = next;
  }
  return result;
}
