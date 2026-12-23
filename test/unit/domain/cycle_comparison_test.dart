import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/training/cycle_comparison.dart';
import 'package:pgntrainingreader/domain/training/puzzle_attempt.dart';

final _start = DateTime.utc(2026, 12, 1, 12);

PuzzleAttempt _finished(
  String id,
  String blockId, {
  required bool passed,
  int minutesAfterStart = 1,
  int seconds = 30,
  int wrongMoves = 0,
}) => PuzzleAttempt(
  id: id,
  blockId: blockId,
  cycleId: 'cycle',
  sessionId: 'session',
  status: PuzzleAttemptStatus.finalized,
  startedAt: _start,
  completedAt: _start.add(Duration(minutes: minutesAfterStart)),
  activeDuration: Duration(seconds: seconds),
  outcome: passed
      ? PuzzleAttemptOutcome.passed
      : PuzzleAttemptOutcome.wrongMove,
  failureReason: passed ? null : PuzzleAttemptFailureReason.incorrectMove,
  wrongMoveCount: wrongMoves,
);

void main() {
  test('keeps the first finished attempt for each puzzle', () {
    final first = _finished('a1', 'block-a', passed: false);
    final retry = _finished(
      'a2',
      'block-a',
      passed: true,
      minutesAfterStart: 5,
    );
    final unfinished = PuzzleAttempt(
      id: 'b1',
      blockId: 'block-b',
      cycleId: 'cycle',
      sessionId: 'session',
      startedAt: _start,
    );

    final result = firstFinishedAttempts([retry, first, unfinished]);

    expect(result.keys, ['block-a']);
    expect(result['block-a']!.id, 'a1');
  });

  test('compares only puzzles finished in both cycles', () {
    final current = firstFinishedAttempts([
      _finished('c1', 'block-a', passed: true, seconds: 20),
      _finished('c2', 'block-b', passed: true, seconds: 40),
      _finished('c3', 'block-c', passed: false, seconds: 60),
    ]);
    final previous = firstFinishedAttempts([
      _finished('p1', 'block-a', passed: false, seconds: 50),
      _finished('p2', 'block-b', passed: true, seconds: 70),
    ]);

    final comparison = compareCycleSoFar(
      currentFirstAttempts: current,
      previousFirstAttempts: previous,
    )!;

    expect(comparison.comparedCount, 2);
    expect(comparison.currentPassed, 2);
    expect(comparison.previousPassed, 1);
    expect(comparison.accuracyChangePoints, 50);
    expect(comparison.currentTime, const Duration(seconds: 60));
    expect(comparison.previousTime, const Duration(seconds: 120));
  });

  test('has nothing to compare before a shared puzzle is finished', () {
    final comparison = compareCycleSoFar(
      currentFirstAttempts: firstFinishedAttempts([
        _finished('c1', 'block-a', passed: true),
      ]),
      previousFirstAttempts: firstFinishedAttempts([
        _finished('p1', 'block-b', passed: true),
      ]),
    );
    expect(comparison, isNull);
  });

  test('reports how a puzzle went last cycle', () {
    final previous = firstFinishedAttempts([
      _finished('p1', 'block-a', passed: true, seconds: 42),
    ]);

    final result = previousPuzzleResult('block-a', previous)!;
    expect(result.passed, isTrue);
    expect(result.activeDuration, const Duration(seconds: 42));
    expect(previousPuzzleResult('block-z', previous), isNull);
  });

  test('counts puzzles that went better, the same or worse', () {
    final current = firstFinishedAttempts([
      _finished('c1', 'block-a', passed: true),
      _finished('c2', 'block-b', passed: false),
      _finished('c3', 'block-c', passed: true),
      _finished('c4', 'block-d', passed: true),
    ]);
    final previous = firstFinishedAttempts([
      _finished('p1', 'block-a', passed: false),
      _finished('p2', 'block-b', passed: true),
      _finished('p3', 'block-c', passed: true),
    ]);

    final changes = compareItems(
      currentFirstAttempts: current,
      previousFirstAttempts: previous,
    )!;

    expect(changes.better, 1);
    expect(changes.worse, 1);
    expect(changes.same, 1);
  });

  test('has no item changes when nothing was finished in both', () {
    expect(
      compareItems(
        currentFirstAttempts: firstFinishedAttempts([
          _finished('c1', 'block-a', passed: true),
        ]),
        previousFirstAttempts: const {},
      ),
      isNull,
    );
  });
}
