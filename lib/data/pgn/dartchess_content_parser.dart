import 'package:dartchess/dartchess.dart';

import 'dart:convert';

import '../../core/errors/app_failure.dart';
import '../../domain/chess_content/chess_content.dart';
import '../../domain/chess_content/content_type.dart';
import '../../domain/chess_content/move_node.dart';
import 'pgn_header_reader.dart';
import 'scanner/pgn_boundary_scanner.dart';

/// Converts one indexed PGN block into its immutable chess-content tree.
final class DartchessContentParser {
  const DartchessContentParser();

  ChessContent parse(
    String pgn, {
    required ContentType contentType,
    bool? inferredClassification,
  }) {
    _enforceInputLimits(pgn);
    if (contentType == ContentType.unsupported) {
      throw const UnsupportedContentFailure(
        code: 'unsupported_content',
        message: 'This PGN content is not supported.',
      );
    }
    try {
      final game = PgnGame.parsePgn(pgn, initHeaders: PgnGame.emptyHeaders);
      final variant = game.headers['Variant'];
      if (variant != null && variant != 'Standard') {
        throw const UnsupportedContentFailure(
          code: 'unsupported_chess_variant',
          message: 'This PGN uses a chess variant that is not supported.',
        );
      }
      if (game.headers.isEmpty && game.moves.children.isEmpty) {
        throw const PgnFailure(
          code: 'empty_pgn_block',
          message: 'The selected PGN block is empty.',
        );
      }
      final initialPosition = PgnGame.startingPosition(game.headers);
      final inferred =
          inferredClassification ?? !game.headers.containsKey('X-ContentType');
      // Dartchess normalizes several null-move spellings to `--`. Check the
      // original movetext too: only the observed Z0 and -- instructional
      // exports qualify as placeholders. Null moves elsewhere: see [_nodes].
      final movetext = pgn
          .replaceAll(RegExp(r'^\s*\[.*\]\s*$', multiLine: true), '')
          .replaceAll(RegExp(r'\{[^}]*\}', dotAll: true), '')
          .replaceAll(RegExp(r';[^\r\n]*'), '')
          .trim();
      final placeholderMatch = RegExp(r'^1\.\s*(Z0|--)\s*\*$')
          .firstMatch(movetext);
      final placeholder =
          placeholderMatch != null &&
          game.moves.children.length == 1 &&
          game.moves.children.single.data.san == '--' &&
          game.moves.children.single.children.isEmpty &&
          game.headers['SetUp'] != '1' &&
          !game.headers.containsKey('FEN') &&
          (game.headers['X-ContentType'] == null ||
              const {
                'Text',
                'Instruction',
                'Demonstration',
              }.contains(game.headers['X-ContentType'])) &&
          contentType != ContentType.puzzle &&
          (game.comments.isNotEmpty ||
              (game.moves.children.single.data.comments?.isNotEmpty ?? false) ||
              (game.moves.children.single.data.startingComments?.isNotEmpty ??
                  false));
      final roots = placeholder
          ? <MoveNode>[]
          : _nodes(game.moves.children, initialPosition);
      return ChessContent(
        headers: Map<String, String>.from(game.headers),
        startingFen: initialPosition.fen,
        rootMoves: roots,
        comments: [
          ...game.comments,
          if (placeholder) ...?game.moves.children.single.data.startingComments,
          if (placeholder) ...?game.moves.children.single.data.comments,
        ],
        result: game.headers['Result'],
        contentType: placeholder && inferred ? ContentType.text : contentType,
        inferredClassification: inferred,
        instructionalPlaceholder: placeholder
            ? placeholderMatch.group(1)
            : null,
      );
    } on AppFailure {
      rethrow;
    } catch (_) {
      throw const PgnFailure(
        code: 'pgn_content_parse_failed',
        message: 'The selected PGN block could not be parsed as chess content.',
      );
    }
  }

  void _enforceInputLimits(String pgn) {
    final sourceBytes = utf8.encode(pgn);
    if (sourceBytes.length > 8 * 1024 * 1024) {
      throw const PgnFailure(
        code: 'pgn_block_too_large',
        message: 'The selected PGN block exceeds the supported size.',
      );
    }
    var braceComment = false;
    var semicolonComment = false;
    var tag = false;
    var quoted = false;
    var escaped = false;
    var depth = 0;
    var lexicalLength = 0;
    for (final unit in pgn.runes) {
      if (braceComment || semicolonComment || tag) {
        lexicalLength += unit <= 0x7f
            ? 1
            : unit <= 0x7ff
            ? 2
            : unit <= 0xffff
            ? 3
            : 4;
        final limit = braceComment || semicolonComment
            ? PgnBoundaryScanner.maximumCommentBytes
            : PgnHeaderReader.maximumTagCharacters;
        if (lexicalLength > limit) {
          throw const PgnFailure(
            code: 'pgn_construct_too_large',
            message: 'The selected PGN contains an oversized tag or comment.',
          );
        }
      }
      if (semicolonComment) {
        if (unit == 10 || unit == 13) {
          semicolonComment = false;
          lexicalLength = 0;
        }
      } else if (braceComment) {
        if (unit == 125) {
          braceComment = false;
          lexicalLength = 0;
        }
      } else if (tag) {
        if (quoted && escaped) {
          escaped = false;
        } else if (quoted && unit == 92) {
          escaped = true;
        } else if (unit == 34) {
          quoted = !quoted;
        } else if (unit == 93 && !quoted) {
          tag = false;
          lexicalLength = 0;
        }
      } else if (unit == 123) {
        braceComment = true;
        lexicalLength = 1;
      } else if (unit == 59) {
        semicolonComment = true;
        lexicalLength = 1;
      } else if (unit == 91) {
        tag = true;
        lexicalLength = 1;
      } else if (unit == 40) {
        if (++depth > PgnBoundaryScanner.maximumVariationDepth) {
          throw const PgnFailure(
            code: 'pgn_variation_too_deep',
            message: 'The selected PGN contains variations nested too deeply.',
          );
        }
      } else if (unit == 41 && depth > 0) {
        depth--;
      }
    }
  }

  /// Converts authored moves, keeping every retained line at full length.
  ///
  /// A null move cannot become a [MoveNode]. Cutting its line short would leave
  /// a new endpoint that puzzle scoring accepts as a completed answer, so the
  /// innermost variation whose own line passes is kept as text instead.
  List<MoveNode> _nodes(List<PgnChildNode<PgnNodeData>> roots, Position start) {
    // Lines containing a null move have no entry here.
    final converted = <PgnChildNode<PgnNodeData>, MoveNode>{};
    final pending = <(PgnChildNode<PgnNodeData>, Position, bool)>[];
    for (final root in roots.reversed) {
      pending.add((root, start, false));
    }
    while (pending.isNotEmpty) {
      final (child, before, expanded) = pending.removeLast();
      final isNullMove = child.data.san == _nullMove;
      final move = isNullMove ? null : before.parseSan(child.data.san);
      // Passing while in check is as illegal as any other unreadable move.
      if (isNullMove ? before.isCheck : move == null) throw _illegalMove;
      final after = move == null ? _pass(before) : before.play(move);
      if (!expanded) {
        pending.add((child, before, true));
        for (final next in child.children.reversed) {
          pending.add((next, after, false));
        }
        continue;
      }
      if (move == null ||
          (child.children.isNotEmpty &&
              !converted.containsKey(child.children.first))) {
        continue;
      }
      converted[child] = MoveNode(
        san: child.data.san,
        uci: move.uci,
        fenBefore: before.fen,
        fenAfter: after.fen,
        startingComments: child.data.startingComments ?? const [],
        comments: child.data.comments ?? const [],
        nags: child.data.nags ?? const [],
        children: _alternatives(child.children, converted, after),
      );
    }
    if (roots.isNotEmpty && !converted.containsKey(roots.first)) {
      throw _illegalMove;
    }
    return _alternatives(roots, converted, start);
  }

  static const _nullMove = '--';

  static const _illegalMove = PgnFailure(
    code: 'pgn_illegal_authored_move',
    message:
        'The selected PGN block contains a move that cannot be read safely.',
  );

  Position _pass(Position position) => position.copyWith(
    turn: position.turn.opposite,
    epSquare: null,
    halfmoves: position.halfmoves + 1,
    fullmoves: position.fullmoves + (position.turn == Side.black ? 1 : 0),
  );

  /// Returns the converted [siblings], whose first entry must be converted.
  ///
  /// Unconverted variations become starting comments of that first entry, the
  /// move they replace. They must not be ordinary comments: a solution sign
  /// quoted from the variation would then mark that move as the answer.
  List<MoveNode> _alternatives(
    List<PgnChildNode<PgnNodeData>> siblings,
    Map<PgnChildNode<PgnNodeData>, MoveNode> converted,
    Position before,
  ) {
    final nodes = [for (final sibling in siblings) ?converted[sibling]];
    if (nodes.length == siblings.length) return nodes;
    final first = nodes.first;
    nodes[0] = MoveNode(
      san: first.san,
      uci: first.uci,
      fenBefore: first.fenBefore,
      fenAfter: first.fenAfter,
      startingComments: [
        ...first.startingComments,
        for (final sibling in siblings)
          if (!converted.containsKey(sibling))
            '(${_lineText(sibling, before.fullmoves, before.turn)})',
      ],
      comments: first.comments,
      nags: first.nags,
      children: first.children,
    );
    return nodes;
  }

  /// Writes a variation as text. Recursion is bounded by the nesting limit.
  String _lineText(
    PgnChildNode<PgnNodeData> root,
    int moveNumber,
    Side sideToMove,
  ) {
    final text = StringBuffer();
    var numberNeeded = true;

    void write(String part) {
      if (text.isNotEmpty && !RegExp(r'^[,.;:]').hasMatch(part)) {
        text.write(' ');
      }
      text.write(part);
    }

    void writeComments(List<String>? comments) {
      for (final comment in comments ?? const <String>[]) {
        if (comment.trim().isEmpty) continue;
        write(comment.trim());
        numberNeeded = true;
      }
    }

    var node = root;
    var variations = const Iterable<PgnChildNode<PgnNodeData>>.empty();
    while (true) {
      writeComments(node.data.startingComments);
      if (sideToMove == Side.white) {
        write('$moveNumber.');
      } else if (numberNeeded) {
        write('$moveNumber...');
      }
      numberNeeded = false;
      write(
        '${node.data.san}'
        '${(node.data.nags ?? const <int>[]).map(_nagText).join()}',
      );
      writeComments(node.data.comments);
      for (final variation in variations) {
        write('(${_lineText(variation, moveNumber, sideToMove)})');
        numberNeeded = true;
      }
      if (node.children.isEmpty) return text.toString();
      if (sideToMove == Side.black) moveNumber++;
      sideToMove = sideToMove.opposite;
      variations = node.children.skip(1);
      node = node.children.first;
    }
  }

  static String _nagText(int nag) => switch (nag) {
    1 => '!',
    2 => '?',
    3 => '!!',
    4 => '??',
    5 => '!?',
    6 => '?!',
    _ => ' \$$nag',
  };
}
