import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/training/cycle_comparison.dart';
import 'package:pgntrainingreader/domain/training/progress_calculator.dart';
import 'package:pgntrainingreader/features/training_session/application/cycle_summary.dart';
import 'package:pgntrainingreader/features/training_session/presentation/cycle_complete_view.dart';

ProgressSummary _summary({
  required double accuracy,
  required Duration time,
  required int hints,
}) => ProgressSummary(
  attemptedCount: 10,
  passedCount: accuracy ~/ 10,
  wrongMoveOutcomeCount: 0,
  revealedCount: 0,
  skippedCount: 0,
  timedOutCount: 0,
  abandonedCount: 0,
  accuracyPercent: accuracy,
  totalActiveTime: time,
  averageAttemptActiveTime: null,
  medianAttemptActiveTime: null,
  wrongMoveCount: 0,
  hintCount: hints,
  completedNonPuzzleItemCount: 0,
);

Future<void> _pump(
  WidgetTester tester,
  CycleCompleteSummary? summary, {
  VoidCallback? onStartNextCycle,
  VoidCallback? onViewReport,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CycleCompleteView(
          setName: 'Easy exercises',
          itemCount: 222,
          summary: summary,
          onStartNextCycle: onStartNextCycle,
          onViewReport: onViewReport,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the cycle against the last one', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var started = false;
    var reported = false;
    await _pump(
      tester,
      CycleCompleteSummary(
        cycleNumber: 3,
        current: _summary(
          accuracy: 78,
          time: const Duration(hours: 3, minutes: 12),
          hints: 14,
        ),
        previousNumber: 2,
        previous: _summary(
          accuracy: 72,
          time: const Duration(hours: 3, minutes: 30),
          hints: 19,
        ),
        history: const [
          CycleAccuracy(number: 2, accuracyPercent: 72, isCurrent: false),
          CycleAccuracy(number: 3, accuracyPercent: 78, isCurrent: true),
        ],
        itemChanges: const ItemChangeCounts(better: 31, same: 182, worse: 9),
      ),
      onStartNextCycle: () => started = true,
      onViewReport: () => reported = true,
    );

    expect(find.text('Cycle 3 complete'), findsOneWidget);
    expect(
      find.text('Easy exercises · 222 items · compared with cycle 2'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Accuracy 78%, up 6 points'), findsOneWidget);
    expect(find.bySemanticsLabel('Time 3h 12m, 18 min faster'), findsOneWidget);
    expect(find.bySemanticsLabel('Hints 14, 5 fewer'), findsOneWidget);
    expect(find.bySemanticsLabel('Accuracy by cycle'), findsOneWidget);
    expect(find.text('Better on 31 items'), findsOneWidget);
    expect(find.text('Worse on 9 items'), findsOneWidget);

    await tester.tap(find.text('Start cycle 4'));
    await tester.tap(find.text('View full report'));
    expect(started, isTrue);
    expect(reported, isTrue);
  });

  testWidgets('still confirms the cycle when numbers are missing', (
    tester,
  ) async {
    await _pump(tester, null, onViewReport: () {});

    expect(find.text('Cycle complete'), findsOneWidget);
    expect(
      find.text('You completed every item in this cycle.'),
      findsOneWidget,
    );
    expect(find.text('Start next cycle'), findsNothing);
    expect(find.text('View full report'), findsOneWidget);
  });
}
