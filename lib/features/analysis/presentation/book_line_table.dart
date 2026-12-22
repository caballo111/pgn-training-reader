import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../../domain/analysis/exploration_session.dart';

/// The authored moves that lead to an exploration's origin, as one
/// wrapping line of numbered moves, the way a game score reads.
///
/// The last move is the position the analysis starts from, so it is marked.
/// Shows nothing when the origin is the block's starting position.
final class BookLineTable extends StatelessWidget {
  const BookLineTable({required this.origin, super.key});

  final ExplorationOrigin origin;

  @override
  Widget build(BuildContext context) {
    final moves = bookLineMoves(origin);
    if (moves.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final numberStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tokens = <Widget>[];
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
      final current = i == moves.length - 1;
      tokens.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: current
              ? BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(6),
                )
              : null,
          child: Text(
            move.san,
            style: current
                ? theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  )
                : theme.textTheme.bodyMedium,
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label: 'Line to this position',
      value: moves.map((move) => move.label).join(', '),
      excludeSemantics: true,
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
