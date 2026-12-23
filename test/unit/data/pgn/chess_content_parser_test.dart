import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/core/errors/app_failure.dart';
import 'package:pgntrainingreader/data/pgn/dartchess_content_parser.dart';
import 'package:pgntrainingreader/domain/chess_content/chess_content.dart';
import 'package:pgntrainingreader/domain/chess_content/content_type.dart';
import 'package:pgntrainingreader/domain/chess_content/move_node.dart';
import 'package:pgntrainingreader/data/pgn/scanner/pgn_boundary_scanner.dart';
import 'package:pgntrainingreader/domain/training/authored_line_puzzle_evaluator.dart';
import 'package:pgntrainingreader/domain/training/puzzle_attempt.dart';
import 'package:pgntrainingreader/domain/training/puzzle_completion_policy.dart';

void main() {
  test('sole Z0 instruction preserves commentary and headers without a move', () {
    const pgn =
        '[White "1) Introduction"]\n[PlyCount "1"]\n\n{Read this first} 1. Z0 {Closing note} *';
    final content = const DartchessContentParser().parse(
      pgn,
      contentType: ContentType.text,
    );
    expect(content.contentType, ContentType.text);
    expect(content.inferredClassification, isTrue);
    expect(content.instructionalPlaceholder, 'Z0');
    expect(content.rootMoves, isEmpty);
    expect(content.comments, ['Read this first', 'Closing note']);
    expect(content.headers['PlyCount'], '1');
    expect(pgn, contains('1. Z0'));
  });

  test('canonical and legacy text tags preserve placeholder commentary', () {
    for (final tag in ['Text', 'Instruction', 'Demonstration']) {
      final content = const DartchessContentParser().parse(
        '[X-ContentType "$tag"]\n\n{Lesson} 1. -- *',
        contentType: ContentType.text,
      );
      expect(content.contentType, ContentType.text);
      expect(content.headers['X-ContentType'], tag);
      expect(content.comments, ['Lesson']);
      expect(content.rootMoves, isEmpty);
      expect(content.inferredClassification, isFalse);
    }
  });

  test('placeholder support excludes null moves, mixed trees and puzzles', () {
    for (final moves in [
      '1. 0000 *',
      '1. @@@@ *',
      '1. Z0 e5 *',
      '1. e4 Z0 *',
      '1. Z0 (1. e4) *',
      '1. Z0 junk *',
      '1. -- e5 *',
      '1. e4 -- *',
      '1. -- (1. e4) *',
      '1. -- junk *',
      '1. e5 *',
    ]) {
      expect(
        () => const DartchessContentParser().parse(
          '[Event "Invalid"]\n\n{Note} $moves',
          contentType: ContentType.text,
        ),
        throwsA(isA<PgnFailure>()),
        reason: moves,
      );
    }
    expect(
      () => const DartchessContentParser().parse(
        '[X-ContentType "Puzzle"]\n\n{Note} 1. Z0 *',
        contentType: ContentType.puzzle,
      ),
      throwsA(isA<PgnFailure>()),
    );
  });

  test('foreword -- preserves original headers, comments and placeholder', () {
    const pgn =
        '[Event "?"]\n[Black "Foreword by Garry Kasparov"]\n\n'
        '{Foreword commentary} 1. -- {Closing note} *';
    final content = const DartchessContentParser().parse(
      pgn,
      contentType: ContentType.text,
    );
    expect(content.contentType, ContentType.text);
    expect(content.inferredClassification, isTrue);
    expect(content.instructionalPlaceholder, '--');
    expect(content.rootMoves, isEmpty);
    expect(content.headers['Black'], 'Foreword by Garry Kasparov');
    expect(content.comments, ['Foreword commentary', 'Closing note']);
  });

  test('both spellings require commentary and exclude setup and authored puzzles', () {
    for (final token in ['Z0', '--']) {
      for (final headers in [
        '[Event "No commentary"]',
        '[SetUp "1"]\n[FEN "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"]',
        '[X-ContentType "Puzzle"]',
      ]) {
        expect(
          () => const DartchessContentParser().parse(
            '$headers\n\n${headers.contains('No commentary') ? '' : '{Note} '}1. $token *',
            contentType: ContentType.text,
          ),
          throwsA(isA<PgnFailure>()),
          reason: '$headers / $token',
        );
      }
    }
  });

  test('saved reader override is respected for placeholder content', () {
    final content = const DartchessContentParser().parse(
      '[White "Introduction"]\n\n{Note} 1. Z0 *',
      contentType: ContentType.text,
      inferredClassification: false,
    );
    expect(content.contentType, ContentType.text);
    expect(content.inferredClassification, isFalse);
    expect(content.rootMoves, isEmpty);
  });

  test(
    'preserves headers, start FEN, comments, NAGs, and authored variations',
    () {
      const pgn = r'''
[Event "Parser fixture"]
[SetUp "1"]
[FEN "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"]
[X-ExerciseId "fixture-42"]
[X-Unknown "retained"]
[Result "*"]

{Opening note} 1. e4 {King pawn} e5 (1... c5 {Sicilian} 2. Nf3 d6 (2... Nc6)) 2. Nf3 $1 Nc6 *
''';
      final content = const DartchessContentParser().parse(
        pgn,
        contentType: ContentType.puzzle,
      );
      expect(content.headers['Event'], 'Parser fixture');
      expect(
        content.startingFen,
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      expect(content.comments, ['Opening note']);
      final e4 = content.rootMoves.single;
      expect(e4.uci, 'e2e4');
      expect(e4.fenBefore, content.startingFen);
      expect(e4.comments, ['King pawn']);
      expect(e4.children.map((move) => move.san), ['e5', 'c5']);
      expect(e4.children[1].comments, ['Sicilian']);
      expect(e4.children.first.children.first.nags, [1]);
      expect(e4.children.first.children.first.children.single.uci, 'b8c6');
      final sicilianReply = e4.children[1];
      expect(sicilianReply.children.single.san, 'Nf3');
      expect(sicilianReply.children.single.children.map((move) => move.san), [
        'd6',
        'Nc6',
      ]);
      expect(content.headers['X-ExerciseId'], 'fixture-42');
      expect(content.headers['X-Unknown'], 'retained');
    },
  );

  test('rejects unsupported variants even when called directly', () {
    expect(
      () => const DartchessContentParser().parse(
        '[Variant "Crazyhouse"]\n1. e4 *',
        contentType: ContentType.text,
      ),
      throwsA(isA<UnsupportedContentFailure>()),
    );
  });

  test('reports malformed move trees as typed PGN failures', () {
    expect(
      () => const DartchessContentParser().parse(
        '[Event "Broken"]\n\n1. e5 *',
        contentType: ContentType.text,
      ),
      throwsA(isA<PgnFailure>()),
    );
  });

  test('rejects over nested variation input before recursive parsing', () {
    final nesting = List.filled(
      PgnBoundaryScanner.maximumVariationDepth + 1,
      '(',
    ).join();
    expect(
      () => const DartchessContentParser().parse(
        '[Event "Deep"]\n1. e4 $nesting 1. d4 ${List.filled(nesting.length, ')').join()} *',
        contentType: ContentType.text,
      ),
      throwsA(
        isA<PgnFailure>().having(
          (failure) => failure.code,
          'code',
          'pgn_variation_too_deep',
        ),
      ),
    );
  });

  test('comment byte limit also applies to multibyte Unicode', () {
    final comment = List.filled(600000, 'é').join();
    expect(
      () => const DartchessContentParser().parse(
        '[Event "Unicode limit"]\n{$comment} 1. e4 *',
        contentType: ContentType.text,
      ),
      throwsA(
        isA<PgnFailure>().having(
          (failure) => failure.code,
          'code',
          'pgn_construct_too_large',
        ),
      ),
    );
  });

  test('converts a long flat main line without recursive stack growth', () {
    final movetext = List.generate(
      300,
      (i) => '${i * 4 + 1}. Nf3 Nf6 ${i * 4 + 2}. Ng1 Ng8',
    ).join(' ');
    final content = const DartchessContentParser().parse(
      '[Event "Long line"]\n$movetext *',
      contentType: ContentType.text,
    );
    var moves = 0;
    MoveNode? node = content.rootMoves.single;
    while (node != null) {
      moves++;
      node = node.children.isEmpty ? null : node.children.first;
    }
    expect(moves, 1200);
  });

  group('null moves in variations', () {
    ChessContent parse(String moves, {ContentType type = ContentType.puzzle}) =>
        const DartchessContentParser().parse(
          '[Event "Synthetic"]\n\n$moves',
          contentType: type,
        );

    Matcher illegalMove() => throwsA(
      isA<PgnFailure>().having(
        (failure) => failure.code,
        'code',
        'pgn_illegal_authored_move',
      ),
    );

    test('keep the exercise readable and the side line as text', () {
      for (final type in [ContentType.puzzle, ContentType.text]) {
        for (final token in ['Z0', '--']) {
          final content = parse(
            '1. e4 (1. d4) 1... e5 (1... c5 2. Nf3) '
            '({After a quiet move} 1... a6 {, White threatens} '
            '2. $token h6 \$1 3. d4) 2. Nf3 *',
            type: type,
          );
          expect(content.rootMoves.map((move) => move.san), ['e4', 'd4']);
          final replies = content.rootMoves.first.children;
          expect(replies.map((move) => move.san), ['e5', 'c5']);
          expect(replies.first.startingComments, [
            '(After a quiet move 1... a6, White threatens 2. -- h6! 3. d4)',
          ]);
          expect(replies.first.comments, isEmpty);
          expect(replies.first.children.single.san, 'Nf3');
          expect(replies.last.children.single.san, 'Nf3');
        }
      }
    });

    test('never leave a shortened line as an accepted answer', () {
      for (final policy in PuzzleCompletionPolicy.values) {
        final evaluator = AuthoredLinePuzzleEvaluator(completionPolicy: policy)
          ..initialize(
            puzzle: parse('1. e4 (1. d4 d5 2. Z0 Nf6 {✔}) 1... e5 2. Nf3 *'),
            attempt: PuzzleAttempt(
              id: 'attempt',
              blockId: 'block',
              cycleId: 'cycle',
              sessionId: 'session',
              status: PuzzleAttemptStatus.active,
              startedAt: DateTime.utc(2026),
            ),
          );
        final state = evaluator.submitMove(uci: 'd2d4');
        expect(state.attempt.outcome, PuzzleAttemptOutcome.wrongMove);
      }
    });

    test('do not turn a quoted solution sign into a completion marker', () {
      final content = parse('1. e4 (1. d4 Z0 2. c4 {✔}) 1... e5 *');
      expect(content.rootMoves.single.startingComments.single, contains('✔'));
      // Completion markers are searched only in ordinary comments.
      expect(content.rootMoves.single.comments, isEmpty);
    });

    test('keep nested variations and never promote an alternative', () {
      final nested = parse(
        '1. e4 e5 (1... c5 2. Nf3 (2. Z0 d6) 2... d6) 2. Nf3 *',
      );
      final sicilian = nested.rootMoves.single.children.last;
      expect(sicilian.children.single.startingComments, ['(2. -- d6)']);
      expect(sicilian.children.single.children.single.san, 'd6');

      final alternative = parse('1. e4 e5 (1... c5 2. Z0 (2. Nf3 d6) d6) *');
      final reply = alternative.rootMoves.single.children.single;
      expect(reply.san, 'e5');
      expect(reply.startingComments, ['(1... c5 2. -- (2. Nf3 d6) 2... d6)']);
    });

    test('are still refused on the main line', () {
      for (final moves in [
        '1. Z0 *',
        '1. e4 Z0 *',
        '1. e4 -- 2. d4 *',
        '1. Z0 (1. e4) *',
        '1. e4 (1. d4 Z0) 1... Z0 *',
      ]) {
        expect(() => parse(moves), illegalMove(), reason: moves);
      }
    });

    test('do not hide illegal moves before or after them', () {
      for (final moves in [
        '1. e4 (1. e5 Z0) *',
        '1. e4 (1. d4 Z0 2. d6) *',
        '1. e4 (1. d4 Z0 2. c4 (2. Qh8)) *',
        '1. e4 e5 2. Nf3 (2. Qh5 Nc6 3. Qxf7+ Z0) *',
      ]) {
        expect(() => parse(moves), illegalMove(), reason: moves);
      }
    });
  });
}
