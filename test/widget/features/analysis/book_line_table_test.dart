import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/analysis/exploration_session.dart';
import 'package:pgntrainingreader/features/analysis/presentation/book_line_table.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

ExplorationOrigin _origin(
  List<String> moves, {
  String startingFen = _startFen,
}) => ExplorationOrigin(
  scopeId: 'scope',
  startingFen: startingFen,
  authoredPath: [for (var i = 0; i < moves.length; i++) 0],
  authoredMoves: moves,
  label: 'test',
);

void main() {
  test('replays the line to the origin with move numbers', () {
    final moves = bookLineMoves(_origin(['e2e4', 'e7e5', 'g1f3']));
    expect(moves.map((move) => move.label), ['1. e4', '1... e5', '2. Nf3']);
  });

  test('numbers a line that starts with Black', () {
    const blackToMove =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    final moves = bookLineMoves(
      _origin(['e7e5', 'g1f3'], startingFen: blackToMove),
    );
    expect(moves.map((move) => move.label), ['1... e5', '2. Nf3']);
  });

  test('stops at the first move that is not legal', () {
    final moves = bookLineMoves(_origin(['e2e4', 'e2e4', 'g1f3']));
    expect(moves.map((move) => move.label), ['1. e4']);
  });

  testWidgets('shows the numbered line and marks the last move', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BookLineTable(origin: _origin(['e2e4', 'e7e5', 'g1f3'])),
        ),
      ),
    );

    expect(find.text('1.'), findsOneWidget);
    expect(find.text('2.'), findsOneWidget);
    expect(find.text('Nf3'), findsOneWidget);
    final last = tester.widget<Container>(
      find
          .ancestor(of: find.text('Nf3'), matching: find.byType(Container))
          .first,
    );
    expect(last.decoration, isNotNull);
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
    expect(find.bySemanticsLabel('Line to this position'), findsNothing);
  });
}
