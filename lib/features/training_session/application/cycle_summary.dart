import '../../../domain/training/cycle_comparison.dart';
import '../../../domain/training/lifecycle_status.dart';
import '../../../domain/training/progress_aggregate.dart';
import '../../../domain/training/progress_calculator.dart';
import '../../../domain/training/puzzle_attempt.dart';
import '../../../domain/training/training_repository.dart';

/// One cycle's accuracy, for the accuracy-by-cycle bars.
final class CycleAccuracy {
  const CycleAccuracy({
    required this.number,
    required this.accuracyPercent,
    required this.isCurrent,
  });

  final int number;
  final double? accuracyPercent;
  final bool isCurrent;
}

/// How a cycle went, for the end-of-cycle screen and the progress report.
///
/// Headline numbers come from [ProgressCalculator], so they match the
/// progress report. The comparison is with the last finished cycle before
/// this one, and item changes use each puzzle's first finished attempt.
///
/// A cycle that isn't finished is compared only on the puzzles finished in
/// both cycles, so having done less doesn't read as being faster.
final class CycleCompleteSummary {
  const CycleCompleteSummary({
    required this.cycleNumber,
    required this.current,
    this.previousNumber,
    this.previous,
    this.sharedCurrent,
    this.history = const [],
    this.itemChanges,
  });

  final int cycleNumber;
  final ProgressSummary current;
  final int? previousNumber;

  /// The numbers to compare with: the whole previous cycle, or its share of
  /// the puzzles in [sharedCurrent] when that is set.
  final ProgressSummary? previous;

  /// For an unfinished cycle, its numbers on the puzzles finished in both.
  final ProgressSummary? sharedCurrent;

  /// What changes are measured from, against [previous].
  ProgressSummary get comparedCurrent => sharedCurrent ?? current;

  /// Up to five cycles ending with this one; the earlier ones are finished.
  final List<CycleAccuracy> history;
  final ItemChangeCounts? itemChanges;

  /// This cycle alone, for when the previous one isn't comparable.
  CycleCompleteSummary withoutComparison() => CycleCompleteSummary(
    cycleNumber: cycleNumber,
    current: current,
    history: history,
  );
}

const _historyLength = 5;

/// Loads the summary for [cycleId], which must belong to [trainingSetId].
Future<CycleCompleteSummary> loadCycleCompleteSummary({
  required TrainingRepository repository,
  required String trainingSetId,
  required String cycleId,
}) async {
  final cycles = await repository.listCycles(trainingSetId);
  final index = cycles.indexWhere((cycle) => cycle.id == cycleId);
  if (index < 0) {
    throw StateError('The cycle is not part of this training set.');
  }
  final current = ProgressCalculator.calculate(
    await repository.aggregateForCycle(cycleId),
  );

  final finished = <int>[
    for (var i = 0; i < index; i++)
      if (cycles[i].status == CycleStatus.completed) i,
  ];
  final previousIndex = finished.isEmpty ? null : finished.last;
  final summaries = <int, ProgressSummary>{index: current};
  for (final i in finished.reversed.take(_historyLength - 1)) {
    summaries[i] = ProgressCalculator.calculate(
      await repository.aggregateForCycle(cycles[i].id),
    );
  }

  ItemChangeCounts? itemChanges;
  var previous = previousIndex == null ? null : summaries[previousIndex];
  ProgressSummary? sharedCurrent;
  if (previousIndex != null) {
    final currentFirst = firstFinishedAttempts(
      await repository.listAttempts(cycleId),
    );
    final previousFirst = firstFinishedAttempts(
      await repository.listAttempts(cycles[previousIndex].id),
    );
    itemChanges = compareItems(
      currentFirstAttempts: currentFirst,
      previousFirstAttempts: previousFirst,
    );
    if (cycles[index].status != CycleStatus.completed) {
      final shared = currentFirst.keys.where(previousFirst.containsKey);
      if (shared.isEmpty) {
        previous = null;
      } else {
        sharedCurrent = _summarize([
          for (final id in shared) currentFirst[id]!,
        ]);
        previous = _summarize([for (final id in shared) previousFirst[id]!]);
      }
    }
  }

  final historyIndexes = summaries.keys.toList()..sort();
  return CycleCompleteSummary(
    cycleNumber: index + 1,
    current: current,
    previousNumber: previous == null ? null : previousIndex! + 1,
    previous: previous,
    sharedCurrent: sharedCurrent,
    history: [
      for (final i in historyIndexes)
        CycleAccuracy(
          number: i + 1,
          accuracyPercent: summaries[i]!.accuracyPercent,
          isCurrent: i == index,
        ),
    ],
    itemChanges: itemChanges,
  );
}

ProgressSummary _summarize(List<PuzzleAttempt> attempts) {
  int count(PuzzleAttemptOutcome outcome) =>
      attempts.where((attempt) => attempt.outcome == outcome).length;
  return ProgressCalculator.calculate(
    ProgressAggregate(
      passedCount: count(PuzzleAttemptOutcome.passed),
      assistedCount: count(PuzzleAttemptOutcome.assisted),
      wrongMoveOutcomeCount: count(PuzzleAttemptOutcome.wrongMove),
      revealedCount: count(PuzzleAttemptOutcome.revealed),
      skippedCount: count(PuzzleAttemptOutcome.skipped),
      timedOutCount: count(PuzzleAttemptOutcome.timedOut),
      abandonedCount: count(PuzzleAttemptOutcome.abandoned),
      wrongMoveCount: attempts.fold(0, (sum, a) => sum + a.wrongMoveCount),
      hintCount: attempts.fold(0, (sum, a) => sum + a.hintCount),
      attemptActiveDurations: [for (final a in attempts) a.activeDuration],
    ),
  );
}
