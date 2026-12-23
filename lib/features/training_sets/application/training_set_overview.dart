import '../../../domain/training/cycle_comparison.dart';
import '../../../domain/training/lifecycle_status.dart';
import '../../../domain/training/progress_calculator.dart';
import '../../../domain/training/training_repository.dart';

enum TrainingSetPhase { notStarted, inProgress, finished }

/// Where a training set stands, for its card in the list of sets.
final class TrainingSetOverview {
  const TrainingSetOverview({
    required this.phase,
    required this.cycleNumber,
    required this.nextCycleNumber,
    this.doneCount = 0,
    this.soFar,
    this.previousCycleNumber,
    this.lastSummary,
  });

  final TrainingSetPhase phase;

  /// The cycle in progress, or the last finished one; 0 when none.
  final int cycleNumber;

  /// The number a newly started cycle would get.
  final int nextCycleNumber;

  /// Items finished in the cycle in progress.
  final int doneCount;

  /// The cycle in progress so far against the cycle before it.
  final CycleSoFarComparison? soFar;
  final int? previousCycleNumber;

  /// The last finished cycle's results, when no cycle is in progress.
  final ProgressSummary? lastSummary;
}

/// Reads the cycles of [trainingSetId] to describe where the set stands.
Future<TrainingSetOverview> loadTrainingSetOverview({
  required TrainingRepository repository,
  required String trainingSetId,
}) async {
  final cycles = await repository.listCycles(trainingSetId);
  final activeIndex = cycles.lastIndexWhere(
    (cycle) => cycle.status == CycleStatus.active,
  );
  if (activeIndex >= 0) {
    final active = cycles[activeIndex];
    final current = firstFinishedAttempts(
      await repository.listAttempts(active.id),
    );
    final textDone = await repository.completedNonPuzzleItemIds(active.id);
    CycleSoFarComparison? soFar;
    if (activeIndex > 0) {
      final previous = cycles[activeIndex - 1];
      soFar = compareCycleSoFar(
        currentFirstAttempts: current,
        previousFirstAttempts: firstFinishedAttempts(
          await repository.listAttempts(previous.id),
        ),
      );
    }
    return TrainingSetOverview(
      phase: TrainingSetPhase.inProgress,
      cycleNumber: activeIndex + 1,
      nextCycleNumber: activeIndex + 1,
      doneCount: current.length + textDone.length,
      soFar: soFar,
      previousCycleNumber: activeIndex == 0 ? null : activeIndex,
    );
  }
  final finishedIndex = cycles.lastIndexWhere(
    (cycle) => cycle.status == CycleStatus.completed,
  );
  if (finishedIndex < 0) {
    return TrainingSetOverview(
      phase: TrainingSetPhase.notStarted,
      cycleNumber: 0,
      nextCycleNumber: cycles.length + 1,
    );
  }
  return TrainingSetOverview(
    phase: TrainingSetPhase.finished,
    cycleNumber: finishedIndex + 1,
    nextCycleNumber: cycles.length + 1,
    lastSummary: ProgressCalculator.calculate(
      await repository.aggregateForCycle(cycles[finishedIndex].id),
    ),
  );
}
