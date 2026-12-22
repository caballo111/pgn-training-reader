import '../../../domain/training/cycle_comparison.dart';
import '../../../domain/training/lifecycle_status.dart';
import '../../../domain/training/progress_calculator.dart';
import '../../../domain/training/training_repository.dart';

/// One finished cycle's accuracy, for the accuracy-by-cycle bars.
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

/// What the screen at the end of a cycle shows.
///
/// Headline numbers come from [ProgressCalculator], so they match the
/// progress report. The comparison is with the last finished cycle before
/// this one, and item changes use each puzzle's first finished attempt.
final class CycleCompleteSummary {
  const CycleCompleteSummary({
    required this.cycleNumber,
    required this.current,
    this.previousNumber,
    this.previous,
    this.history = const [],
    this.itemChanges,
  });

  final int cycleNumber;
  final ProgressSummary current;
  final int? previousNumber;
  final ProgressSummary? previous;

  /// Up to the last five finished cycles, ending with this one.
  final List<CycleAccuracy> history;
  final ItemChangeCounts? itemChanges;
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
  if (previousIndex != null) {
    itemChanges = compareItems(
      currentFirstAttempts: firstFinishedAttempts(
        await repository.listAttempts(cycleId),
      ),
      previousFirstAttempts: firstFinishedAttempts(
        await repository.listAttempts(cycles[previousIndex].id),
      ),
    );
  }

  final historyIndexes = summaries.keys.toList()..sort();
  return CycleCompleteSummary(
    cycleNumber: index + 1,
    current: current,
    previousNumber: previousIndex == null ? null : previousIndex + 1,
    previous: previousIndex == null ? null : summaries[previousIndex],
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
