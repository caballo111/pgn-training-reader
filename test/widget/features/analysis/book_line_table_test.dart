import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/analysis/exploration_session.dart';
import 'package:pgntrainingreader/features/analysis/presentation/book_line_table.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

ExplorationOrigin _origin(List<String> moves) => ExplorationOrigin(
  scopeId: 'scope',
  startingFen: _startFen,
  authoredPath: [for (var i = 0; i < moves.length; i++) 0],
  authoredMoves: moves,
  label: 'test',
);

void main() {
  test('replays the line to the origin with move numbers', () {
    final moves = bookLineMoves(_origin(['e2e4', 'e7e5', 'g1f3']));
    expect(moves.map((move) => move.label), ['1. e4', '1... e5', '2. Nf3']);
  });

  test('stops at the first move that is not legal', () {
    final moves = bookLineMoves(_origin(['e2e4', 'e2e4', 'g1f3']));
    expect(moves.map((move) => move.label), ['1. e4']);
  });

  testWidgets('shows a numbered table and marks the last move', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BookLineTable(origin: _origin(['e2e4', 'e7e5', 'g1f3'])),
        ),
      ),
    );

    expect(find.text('Line to here'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Nf3'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Line to this position')).value,
      '1. e4, 1... e5, 2. Nf3',
    );
  });

  testWidgets('shows nothing from the starting position', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BookLineTable(origin: _origin(const []))),
      ),
    );
    expect(find.text('Line to here'), findsNothing);
  });
}
