import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/training/cycle.dart';
import 'package:pgntrainingreader/domain/training/lifecycle_status.dart';
import 'package:pgntrainingreader/domain/training/progress_aggregate.dart';
import 'package:pgntrainingreader/domain/training/puzzle_attempt.dart';
import 'package:pgntrainingreader/domain/training/training_repository.dart';
import 'package:pgntrainingreader/features/training_session/application/cycle_summary.dart';
import 'package:pgntrainingreader/features/training_sets/application/training_set_overview.dart';

final _start = DateTime.utc(2026, 12, 1, 12);

Cycle _cycle(String id, CycleStatus status) => Cycle(
  id: id,
  trainingSetId: 'set',
  status: status,
  startedAt: status == CycleStatus.pending ? null : _start,
  completedAt: status == CycleStatus.completed ? _start : null,
  stoppedAt: status == CycleStatus.stopped ? _start : null,
  createdAt: _start,
);

PuzzleAttempt _attempt(
  String cycleId,
  String blockId, {
  required bool passed,
}) => PuzzleAttempt(
  id: '$cycleId-$blockId',
  blockId: blockId,
  cycleId: cycleId,
  sessionId: 'session',
  status: PuzzleAttemptStatus.finalized,
  startedAt: _start,
  completedAt: _start.add(const Duration(minutes: 1)),
  activeDuration: const Duration(seconds: 30),
  outcome: passed
      ? PuzzleAttemptOutcome.passed
      : PuzzleAttemptOutcome.wrongMove,
  failureReason: passed ? null : PuzzleAttemptFailureReason.incorrectMove,
);

ProgressAggregate _aggregate({
  required int passed,
  required int failed,
  int hints = 0,
  Duration time = const Duration(minutes: 10),
}) => ProgressAggregate(
  passedCount: passed,
  wrongMoveOutcomeCount: failed,
  revealedCount: 0,
  skippedCount: 0,
  timedOutCount: 0,
  abandonedCount: 0,
  wrongMoveCount: failed,
  hintCount: hints,
  attemptActiveDurations: [
    for (var i = 0; i < passed + failed; i++)
      Duration(microseconds: time.inMicroseconds ~/ (passed + failed)),
  ],
);

final class _Repository implements TrainingRepository {
  _Repository({
    required this.cycles,
    this.attempts = const {},
    this.aggregates = const {},
  });

  final List<Cycle> cycles;
  final Map<String, List<PuzzleAttempt>> attempts;
  final Map<String, ProgressAggregate> aggregates;

  @override
  Future<List<Cycle>> listCycles(String trainingSetId) async => cycles;

  @override
  Future<List<PuzzleAttempt>> listAttempts(String cycleId) async =>
      attempts[cycleId] ?? const [];

  @override
  Future<Set<String>> completedNonPuzzleItemIds(String cycleId) async =>
      const {};

  @override
  Future<ProgressAggregate> aggregateForCycle(String cycleId) async =>
      aggregates[cycleId] ?? _aggregate(passed: 0, failed: 0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('cycle complete summary', () {
    test('compares with the last finished cycle', () async {
      final repository = _Repository(
        cycles: [
          _cycle('c1', CycleStatus.completed),
          _cycle('c2', CycleStatus.stopped),
          _cycle('c3', CycleStatus.completed),
        ],
        attempts: {
          'c1': [
            _attempt('c1', 'a', passed: false),
            _attempt('c1', 'b', passed: true),
          ],
          'c3': [
            _attempt('c3', 'a', passed: true),
            _attempt('c3', 'b', passed: true),
          ],
        },
        aggregates: {
          'c1': _aggregate(passed: 1, failed: 1, hints: 4),
          'c3': _aggregate(passed: 2, failed: 0, hints: 1),
        },
      );

      final summary = await loadCycleCompleteSummary(
        repository: repository,
        trainingSetId: 'set',
        cycleId: 'c3',
      );

      expect(summary.cycleNumber, 3);
      expect(summary.previousNumber, 1);
      expect(summary.current.accuracyPercent, 100);
      expect(summary.previous!.accuracyPercent, 50);
      expect(summary.history.map((cycle) => cycle.number), [1, 3]);
      expect(summary.history.last.isCurrent, isTrue);
      expect(summary.itemChanges!.better, 1);
      expect(summary.itemChanges!.same, 1);
      expect(summary.itemChanges!.worse, 0);
    });

    test('has no comparison for the first cycle', () async {
      final repository = _Repository(
        cycles: [_cycle('c1', CycleStatus.completed)],
        aggregates: {'c1': _aggregate(passed: 3, failed: 1)},
      );

      final summary = await loadCycleCompleteSummary(
        repository: repository,
        trainingSetId: 'set',
        cycleId: 'c1',
      );

      expect(summary.cycleNumber, 1);
      expect(summary.previous, isNull);
      expect(summary.itemChanges, isNull);
      expect(summary.history, hasLength(1));
    });

    test('compares an unfinished cycle on the puzzles in both', () async {
      final repository = _Repository(
        cycles: [
          _cycle('c1', CycleStatus.completed),
          _cycle('c2', CycleStatus.active),
        ],
        attempts: {
          'c1': [
            _attempt('c1', 'a', passed: false),
            _attempt('c1', 'b', passed: true),
            _attempt('c1', 'c', passed: true),
          ],
          'c2': [_attempt('c2', 'a', passed: true)],
        },
        aggregates: {
          'c1': _aggregate(passed: 2, failed: 1),
          'c2': _aggregate(passed: 1, failed: 0),
        },
      );

      final summary = await loadCycleCompleteSummary(
        repository: repository,
        trainingSetId: 'set',
        cycleId: 'c2',
      );

      expect(summary.previousNumber, 1);
      expect(summary.sharedCurrent!.attemptedCount, 1);
      expect(summary.previous!.attemptedCount, 1);
      expect(summary.previous!.accuracyPercent, 0);
      expect(
        summary.previous!.totalActiveTime,
        summary.sharedCurrent!.totalActiveTime,
      );
      // The history still shows the whole earlier cycle.
      expect(summary.history.first.accuracyPercent!.round(), 67);
    });

    test('has no comparison before a puzzle is finished in both', () async {
      final repository = _Repository(
        cycles: [
          _cycle('c1', CycleStatus.completed),
          _cycle('c2', CycleStatus.active),
        ],
        attempts: {
          'c1': [_attempt('c1', 'a', passed: true)],
        },
        aggregates: {'c1': _aggregate(passed: 1, failed: 0)},
      );

      final summary = await loadCycleCompleteSummary(
        repository: repository,
        trainingSetId: 'set',
        cycleId: 'c2',
      );

      expect(summary.previousNumber, isNull);
      expect(summary.previous, isNull);
      expect(summary.itemChanges, isNull);
    });
  });

  group('training set overview', () {
    test('describes a cycle in progress against the one before', () async {
      final repository = _Repository(
        cycles: [
          _cycle('c1', CycleStatus.completed),
          _cycle('c2', CycleStatus.active),
        ],
        attempts: {
          'c1': [_attempt('c1', 'a', passed: false)],
          'c2': [
            _attempt('c2', 'a', passed: true),
            _attempt('c2', 'b', passed: true),
          ],
        },
      );

      final overview = await loadTrainingSetOverview(
        repository: repository,
        trainingSetId: 'set',
      );

      expect(overview.phase, TrainingSetPhase.inProgress);
      expect(overview.cycleNumber, 2);
      expect(overview.doneCount, 2);
      expect(overview.previousCycleNumber, 1);
      expect(overview.soFar!.accuracyChangePoints, 100);
    });

    test('offers the next cycle after a finished one', () async {
      final repository = _Repository(
        cycles: [_cycle('c1', CycleStatus.completed)],
        aggregates: {'c1': _aggregate(passed: 3, failed: 1)},
      );

      final overview = await loadTrainingSetOverview(
        repository: repository,
        trainingSetId: 'set',
      );

      expect(overview.phase, TrainingSetPhase.finished);
      expect(overview.cycleNumber, 1);
      expect(overview.nextCycleNumber, 2);
      expect(overview.lastSummary!.accuracyPercent, 75);
    });

    test('is not started without cycles', () async {
      final overview = await loadTrainingSetOverview(
        repository: _Repository(cycles: const []),
        trainingSetId: 'set',
      );

      expect(overview.phase, TrainingSetPhase.notStarted);
      expect(overview.nextCycleNumber, 1);
    });
  });
}
