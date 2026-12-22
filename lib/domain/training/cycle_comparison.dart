import 'puzzle_attempt.dart';

/// How one puzzle went in the previous cycle: its first finished attempt.
final class PreviousPuzzleResult {
  const PreviousPuzzleResult({
    required this.outcome,
    required this.activeDuration,
    required this.wrongMoveCount,
    required this.hintCount,
  });

  final PuzzleAttemptOutcome outcome;
  final Duration activeDuration;
  final int wrongMoveCount;
  final int hintCount;

  bool get passed => outcome == PuzzleAttemptOutcome.passed;
}

/// This cycle so far against the previous cycle on the same puzzles.
///
/// Only puzzles finished in both cycles are compared, each by its first
/// finished attempt, so retries and puzzles not reached yet don't skew the
/// result. A puzzle counts as solved only when its outcome is passed, as in
/// the progress report.
final class CycleSoFarComparison {
  const CycleSoFarComparison({
    required this.comparedCount,
    required this.currentPassed,
    required this.previousPassed,
    required this.currentTime,
    required this.previousTime,
  });

  /// Puzzles finished in both cycles.
  final int comparedCount;
  final int currentPassed;
  final int previousPassed;

  /// Active time on the compared puzzles in each cycle.
  final Duration currentTime;
  final Duration previousTime;

  double get currentAccuracy {
    if (comparedCount == 0) return 0;
    return currentPassed / comparedCount;
  }

  double get previousAccuracy {
    if (comparedCount == 0) return 0;
    return previousPassed / comparedCount;
  }

  /// Accuracy change in whole percentage points, this cycle minus last.
  int get accuracyChangePoints =>
      ((currentAccuracy - previousAccuracy) * 100).round();
}

/// The first finished attempt for each puzzle, keyed by block id.
Map<String, PuzzleAttempt> firstFinishedAttempts(
  Iterable<PuzzleAttempt> attempts,
) {
  final result = <String, PuzzleAttempt>{};
  for (final attempt in attempts) {
    if (attempt.outcome == null) continue;
    final known = result[attempt.blockId];
    if (known == null || _finishedAt(attempt).isBefore(_finishedAt(known))) {
      result[attempt.blockId] = attempt;
    }
  }
  return result;
}

/// How [blockId] went in the previous cycle, or null if it wasn't finished.
PreviousPuzzleResult? previousPuzzleResult(
  String blockId,
  Map<String, PuzzleAttempt> previousFirstAttempts,
) {
  final attempt = previousFirstAttempts[blockId];
  final outcome = attempt?.outcome;
  if (attempt == null || outcome == null) return null;
  return PreviousPuzzleResult(
    outcome: outcome,
    activeDuration: attempt.activeDuration,
    wrongMoveCount: attempt.wrongMoveCount,
    hintCount: attempt.hintCount,
  );
}

/// Compares this cycle so far with the previous cycle on the same puzzles.
///
/// Returns null until at least one puzzle has been finished in both.
CycleSoFarComparison? compareCycleSoFar({
  required Map<String, PuzzleAttempt> currentFirstAttempts,
  required Map<String, PuzzleAttempt> previousFirstAttempts,
}) {
  var compared = 0;
  var currentPassed = 0;
  var previousPassed = 0;
  var currentTime = Duration.zero;
  var previousTime = Duration.zero;
  for (final entry in currentFirstAttempts.entries) {
    final previous = previousFirstAttempts[entry.key];
    if (previous == null) continue;
    compared++;
    if (entry.value.outcome == PuzzleAttemptOutcome.passed) currentPassed++;
    if (previous.outcome == PuzzleAttemptOutcome.passed) previousPassed++;
    currentTime += entry.value.activeDuration;
    previousTime += previous.activeDuration;
  }
  if (compared == 0) return null;
  return CycleSoFarComparison(
    comparedCount: compared,
    currentPassed: currentPassed,
    previousPassed: previousPassed,
    currentTime: currentTime,
    previousTime: previousTime,
  );
}

DateTime _finishedAt(PuzzleAttempt attempt) =>
    attempt.completedAt ?? attempt.startedAt;

/// How the puzzles finished in both cycles changed, by first finished attempt.
final class ItemChangeCounts {
  const ItemChangeCounts({
    required this.better,
    required this.same,
    required this.worse,
  });

  /// Missed last cycle, solved this cycle.
  final int better;
  final int same;

  /// Solved last cycle, missed this cycle.
  final int worse;
}

/// Counts puzzles that went better, the same or worse than last cycle.
///
/// Returns null when no puzzle was finished in both cycles.
ItemChangeCounts? compareItems({
  required Map<String, PuzzleAttempt> currentFirstAttempts,
  required Map<String, PuzzleAttempt> previousFirstAttempts,
}) {
  var better = 0;
  var same = 0;
  var worse = 0;
  for (final entry in currentFirstAttempts.entries) {
    final previous = previousFirstAttempts[entry.key];
    if (previous == null) continue;
    final passedNow = entry.value.outcome == PuzzleAttemptOutcome.passed;
    final passedBefore = previous.outcome == PuzzleAttemptOutcome.passed;
    if (passedNow && !passedBefore) {
      better++;
    } else if (!passedNow && passedBefore) {
      worse++;
    } else {
      same++;
    }
  }
  if (better + same + worse == 0) return null;
  return ItemChangeCounts(better: better, same: same, worse: worse);
}
