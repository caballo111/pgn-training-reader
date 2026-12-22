import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/training/puzzle_evaluator.dart';
import 'package:pgntrainingreader/features/analysis/presentation/evaluation_bar.dart';

Widget _bar(EngineScore? score, {PuzzleSide side = PuzzleSide.white}) =>
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: EvaluationBar.width,
          height: 300,
          child: EvaluationBar(score: score, orientation: side),
        ),
      ),
    );

void main() {
  test('scores have a short label and a spoken value', () {
    const plus = EngineScore(centipawns: 37, whiteToMove: true);
    const minus = EngineScore(centipawns: -120, whiteToMove: true);
    const mate = EngineScore(mate: -3, whiteToMove: true);
    expect(plus.label, '+0.4');
    expect(plus.spoken, '0.4 in favor of White');
    expect(minus.label, '−1.2');
    expect(const EngineScore(centipawns: -3, whiteToMove: true).label, '0.0');
    expect(mate.label, '−M3');
    expect(mate.spoken, 'Mate in 3 for Black');
    expect(mate.whiteShare, 0);
    expect(plus.whiteShare, greaterThan(0.5));
    expect(minus.whiteShare, lessThan(0.5));
  });

  test('in checkmate the side to move has lost', () {
    const score = EngineScore(mate: 0, whiteToMove: false);
    expect(score.whiteShare, 1);
    expect(score.spoken, 'Checkmate, White wins');
  });

  testWidgets('White fills from its own side of the board', (tester) async {
    const score = EngineScore(centipawns: 100, whiteToMove: true);
    final white = find.descendant(
      of: find.byKey(const ValueKey('evaluation-bar-white')),
      matching: find.byType(ColoredBox),
    );
    await tester.pumpWidget(_bar(score));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(EvaluationBar));
    expect(tester.getRect(white).bottom, bar.bottom);

    await tester.pumpWidget(_bar(score, side: PuzzleSide.black));
    await tester.pumpAndSettle();
    expect(tester.getRect(white).top, bar.top);
  });

  testWidgets('a new search keeps the fill but drops the old number', (
    tester,
  ) async {
    final white = find.descendant(
      of: find.byKey(const ValueKey('evaluation-bar-white')),
      matching: find.byType(ColoredBox),
    );
    await tester.pumpWidget(
      _bar(const EngineScore(centipawns: 300, whiteToMove: true)),
    );
    await tester.pumpAndSettle();
    final height = tester.getSize(white).height;
    expect(find.text('+3.0'), findsOneWidget);

    await tester.pumpWidget(_bar(null));
    await tester.pumpAndSettle();
    expect(tester.getSize(white).height, height);
    expect(find.text('+3.0'), findsNothing);
  });
}
