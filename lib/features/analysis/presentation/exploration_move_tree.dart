import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../../domain/analysis/exploration_session.dart';

/// The learner's own moves as flowing notation, the way a book prints them.
///
/// The first line tried reads as running text and the others are indented
/// below it. Only the move on the board is marked; moves off the selected line
/// are muted. Tapping a move goes there and a long press deletes from it.
/// Authored moves are excluded: the tree starts at the captured origin.
final class ExplorationMoveTree extends StatefulWidget {
  const ExplorationMoveTree({
    required this.session,
    required this.onSelectPath,
    this.onDeleteBranch,
    super.key,
  });

  final ExplorationSession session;
  final ValueChanged<List<int>> onSelectPath;
  final ValueChanged<List<int>>? onDeleteBranch;

  @override
  State<ExplorationMoveTree> createState() => _ExplorationMoveTreeState();
}

/// The numbered name of the move that led to the session's position, such as
/// `2... Nc6`, or null at the origin.
String? currentExplorationMoveLabel(ExplorationSession session) {
  if (session.currentPath.isEmpty) return null;
  return _name(session.previous().position, session.activeLine.last).numbered;
}

final class _ExplorationMoveTreeState extends State<ExplorationMoveTree> {
  static const _maxIndents = 4;

  final GlobalKey _currentMoveKey = GlobalKey();

  @override
  void didUpdateWidget(ExplorationMoveTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_samePath(oldWidget.session.currentPath, widget.session.currentPath)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final context = _currentMoveKey.currentContext;
        if (context != null) {
          unawaited(
            Scrollable.ensureVisible(
              context,
              duration: const Duration(milliseconds: 180),
              alignment: 0.5,
            ),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (session.root.isEmpty) {
      return Text(
        'Play a move on the board to explore it.',
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
    }
    final origin = session.first().position;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Your moves',
      child: _line(_readLine(session.root, 0, const [], origin), [
        for (var index = 1; index < session.root.length; index++)
          _readLine(session.root, index, const [], origin),
      ], 0),
    );
  }

  Widget _line(_Line line, List<_Line> alternatives, int indents) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var index = 0; index < line.moves.length; index++)
              _move(
                line.moves[index],
                startsEngineMoves:
                    line.moves[index].engineOrigin &&
                    (index == 0 || !line.moves[index - 1].engineOrigin),
              ),
          ],
        ),
        for (final variation in [...alternatives, ...line.variations])
          Container(
            margin: EdgeInsetsDirectional.only(
              start: indents < _maxIndents ? 8 : 0,
            ),
            padding: const EdgeInsetsDirectional.only(start: 4),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: _line(
              variation,
              const [],
              math.min(indents + 1, _maxIndents),
            ),
          ),
      ],
    );
  }

  Widget _move(_Move move, {required bool startsEngineMoves}) {
    final theme = Theme.of(context);
    final session = widget.session;
    final current = _samePath(move.path, session.currentPath);
    final onSelectedLine =
        move.path.length <= session.selectedPath.length &&
        _samePath(move.path, session.selectedPath.sublist(0, move.path.length));
    final color = current
        ? theme.colorScheme.onSecondaryContainer
        : onSelectedLine
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant;
    final delete = widget.onDeleteBranch;
    return Semantics(
      key: current ? _currentMoveKey : null,
      button: true,
      selected: current,
      onLongPressHint: delete == null ? null : 'delete from this move',
      child: InkWell(
        key: ValueKey<String>('exploration-move-${move.path.join('.')}'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => widget.onSelectPath(move.path),
        onLongPress: delete == null ? null : () => delete(move.path),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: current
              ? BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(6),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (startsEngineMoves) ...[
                Icon(Icons.memory, size: 14, color: color),
                const SizedBox(width: 2),
              ],
              Text(
                move.text,
                semanticsLabel: move.engineOrigin
                    ? '${move.numbered}, from engine'
                    : move.numbered,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: color,
                  fontWeight: current ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _Move {
  const _Move({
    required this.text,
    required this.numbered,
    required this.path,
    required this.engineOrigin,
  });

  /// As printed: Black's moves are numbered only where a line starts.
  final String text;

  /// Always with the move number, for screen readers.
  final String numbered;
  final List<int> path;
  final bool engineOrigin;
}

/// A run of moves, and the lines that leave it after its first move.
final class _Line {
  const _Line(this.moves, this.variations);

  final List<_Move> moves;
  final List<_Line> variations;
}

_Line _readLine(
  List<ExplorationMoveNode> siblings,
  int start,
  List<int> parent,
  chess.Chess position,
) {
  final moves = <_Move>[];
  final variations = <_Line>[];
  var path = parent;
  var nodes = siblings;
  var index = start;
  while (index < nodes.length) {
    final node = nodes[index];
    final name = _name(position, node);
    if (moves.isNotEmpty) {
      for (var other = 1; other < nodes.length; other++) {
        variations.add(_readLine(nodes, other, path, position));
      }
    }
    path = [...path, index];
    moves.add(
      _Move(
        text: moves.isEmpty || position.turn == chess.Side.white
            ? name.numbered
            : name.san,
        numbered: name.numbered,
        path: path,
        engineOrigin: node.engineOrigin,
      ),
    );
    final move = chess.Move.parse(node.uci);
    if (move != null && position.isLegal(move)) {
      position = position.play(move) as chess.Chess;
    }
    nodes = node.children;
    index = 0;
  }
  return _Line(moves, variations);
}

({String san, String numbered}) _name(
  chess.Chess position,
  ExplorationMoveNode node,
) {
  final move = chess.Move.parse(node.uci);
  if (move == null || !position.isLegal(move)) {
    return (san: node.uci, numbered: node.uci);
  }
  final san = position.makeSan(move).$2;
  final dots = position.turn == chess.Side.white ? '.' : '...';
  return (san: san, numbered: '${position.fullmoves}$dots $san');
}

bool _samePath(List<int> first, List<int> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}
