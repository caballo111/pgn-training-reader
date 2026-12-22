import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../../domain/analysis/exploration_session.dart';

/// The authored moves that lead to an exploration's origin, as a numbered
/// table: move number, then White's and Black's move.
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
    final rows = <_BookRow>[];
    for (final move in moves) {
      if (move.white || rows.isEmpty) {
        rows.add(_BookRow(move.number));
      }
      if (move.white) {
        rows.last.white = move;
      } else {
        rows.last.black = move;
      }
    }
    Widget cell(BookLineMove? move) {
      if (move == null) return const SizedBox.shrink();
      final current = identical(move, moves.last);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: current
            ? BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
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
      );
    }

    return Semantics(
      container: true,
      label: 'Line to this position',
      value: moves.map((move) => move.label).join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Line to here', style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            for (final row in rows)
              Row(
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      '${row.number}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(child: cell(row.white)),
                  Expanded(child: cell(row.black)),
                ],
              ),
          ],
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

final class _BookRow {
  _BookRow(this.number);

  final int number;
  BookLineMove? white;
  BookLineMove? black;
}
