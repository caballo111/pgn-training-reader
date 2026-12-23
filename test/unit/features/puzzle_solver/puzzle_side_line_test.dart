import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/data/database/app_database.dart'
    show AppDatabase;
import 'package:pgntrainingreader/data/pgn/dartchess_content_parser.dart';
import 'package:pgntrainingreader/data/repositories/drift_pgn_source_repository.dart';
import 'package:pgntrainingreader/domain/chess_content/chess_content.dart';
import 'package:pgntrainingreader/domain/chess_content/content_type.dart';
import 'package:pgntrainingreader/domain/chess_content/pgn_source.dart';
import 'package:pgntrainingreader/domain/training/attempt_move.dart';
import 'package:pgntrainingreader/domain/training/authored_line_puzzle_evaluator.dart';
import 'package:pgntrainingreader/domain/training/puzzle_attempt.dart';
import 'package:pgntrainingreader/domain/training/timing_segment.dart';
import 'package:pgntrainingreader/domain/training/training_repository.dart';
import 'package:pgntrainingreader/features/puzzle_solver/application/puzzle_solver_controller.dart';

/// Shape of Woodpecker exercise 175: the variation shows a move that fails.
ChessContent _puzzle({
  String main = '✔ Mating.',
  String side = 'is a useless intermediate move',
  String marker = '✔',
}) => const DartchessContentParser()
    .parse('''
[Event "?"]
[SetUp "1"]
[FEN "2r5/pp1b4/4p3/3pPk2/5P2/8/1K6/3R2R1 w - - 0 1"]

1. Rd4 {$main} (1. Rg7 {$side} Be8 2. Rd4 Bg6) *
''', contentType: ContentType.puzzle)
    .withSolutionMarker(marker);

const _main = 'd1d4';
const _side = 'g1g7';

final class _Repository implements TrainingRepository {
  PuzzleAttempt attempt = PuzzleAttempt(
    id: 'attempt',
    blockId: 'block',
    cycleId: 'cycle',
    sessionId: 'session',
    startedAt: DateTime.utc(2026),
  );
  final List<AttemptMove> moves = [];

  @override
  Future<PuzzleAttempt?> getAttempt(String id) async => attempt;
  @override
  Future<List<AttemptMove>> listAttemptMoves(String id) async => [...moves];
  @override
  Future<void> recordSubmittedMove({
    required AttemptMove move,
    required PuzzleAttempt updatedAttempt,
    TimingSegment? closingTimingSegment,
  }) async {
    moves.add(move);
    attempt = updatedAttempt;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(PuzzleSolverController, _Repository)> _start(
  ChessContent puzzle,
) async {
  final repository = _Repository();
  final controller = PuzzleSolverController(
    automaticReplyDelay: Duration.zero,
    repository: repository,
    evaluatorFactory: AuthoredLinePuzzleEvaluator.new,
  );
  await controller.initialize(puzzle: puzzle, attemptId: 'attempt');
  return (controller, repository);
}

void main() {
  test('an unmarked side line can be retried without scoring', () async {
    final (controller, repository) = await _start(_puzzle());
    final fen = controller.state!.currentFen;

    final retry = await controller.submitMove(uci: _side);
    expect(retry.currentFen, fen);
    expect(retry.feedback, contains('not its answer'));
    expect(retry.isSolutionVisible, isFalse);
    expect(repository.moves, isEmpty);
    expect(repository.attempt.outcome, isNull);

    await controller.submitMove(uci: _main);
    expect(repository.attempt.outcome, PuzzleAttemptOutcome.passed);
    expect(repository.attempt.wrongMoveCount, 0);
  });

  test('a move outside the book is still a mistake', () async {
    final (controller, repository) = await _start(_puzzle());
    await controller.submitMove(uci: 'g1g2');
    expect(repository.attempt.outcome, PuzzleAttemptOutcome.wrongMove);
  });

  for (final (name, puzzle, accepted) in [
    ('marked alternative', _puzzle(side: '✔ also wins'), true),
    ('unmarked main line', _puzzle(main: 'Mating.'), true),
    ('no sign', _puzzle(marker: ''), true),
    ('sign of another book', _puzzle(marker: '#'), true),
    ('custom sign', _puzzle(main: '# Mating.', marker: '#'), false),
    ('regex-like sign', _puzzle(main: '(*) wins', marker: '(*)'), false),
    ('punctuated sign', _puzzle(main: 'Mating ✔.'), false),
    ('sign inside a word', _puzzle(main: 'x✔'), true),
  ]) {
    test('$name: side line accepted is $accepted', () async {
      final (controller, repository) = await _start(puzzle);
      await controller.submitMove(uci: _side);
      expect(repository.moves.isNotEmpty, accepted);
    });
  }

  test('an attempt already inside a side line can still be restored', () {
    final attempt = _Repository().attempt;
    final state = AuthoredLinePuzzleEvaluator().initialize(
      puzzle: _puzzle(),
      attempt: attempt,
      previousMoves: [
        AttemptMove(
          id: 'move',
          attemptId: attempt.id,
          ordinal: 0,
          move: _side,
          legal: true,
          accepted: true,
          submittedAt: DateTime.utc(2026),
        ),
      ],
    );
    expect(state.moves, hasLength(1));
  });

  test('the sign is stored per source and survives metadata updates', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftPgnSourceRepository(database);
    final now = DateTime.utc(2026);
    PgnSource source(String id) => PgnSource(
      id: id,
      displayName: id,
      accessMode: PgnSourceAccessMode.managedCopy,
      managedPath: '$id.pgn',
      scannerVersion: 1,
      importState: 'indexed',
      createdAt: now,
      updatedAt: now,
    );
    await repository.create(
      source('a').withSolutionMarker('#', updatedAt: now),
    );
    await repository.create(source('b'));
    await repository.update((await repository.getById('a'))!);
    expect((await repository.getById('a'))!.solutionMarker, '#');
    expect((await repository.getById('b'))!.solutionMarker, '✔');
  });
}
