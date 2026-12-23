import '../chess_content/move_node.dart';

/// Author-defined calculation endpoint, independent of book identity.
enum PuzzleCompletionPolicy { keyMoves, allMoves }

/// Whether a comment on [node] contains [marker] as a standalone token.
///
/// Closing punctuation may follow the token, as in `✔.`. An empty [marker]
/// means the source does not mark its solutions, so nothing matches.
bool isCompletionMarker(MoveNode node, String marker) {
  if (marker.isEmpty) return false;
  final token = RegExp('(^|\\s)${RegExp.escape(marker)}(?=[.,;:)]*(\\s|\$))');
  return node.comments.any(token.hasMatch);
}

bool hasCompletionMarker(List<MoveNode> nodes, String marker) => nodes.any(
  (node) =>
      isCompletionMarker(node, marker) ||
      hasCompletionMarker(node.children, marker),
);

/// Whether [node] is an authored line that is not the authored answer.
///
/// Books also use variations to show why a move fails. When the main
/// continuation of [choices] leads to a [marker], an alternative is an answer
/// only if it leads to one too. Without that evidence every authored
/// alternative remains an answer.
bool isUnmarkedSideLine(List<MoveNode> choices, MoveNode node, String marker) =>
    !identical(node, choices.first) &&
    hasCompletionMarker([choices.first], marker) &&
    !hasCompletionMarker([node], marker);
