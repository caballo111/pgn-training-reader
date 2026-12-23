import 'package:flutter/material.dart';

import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/analysis/exploration_session.dart';
import 'package:pgntrainingreader/features/analysis/presentation/exploration_move_tree.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

ExplorationOrigin _origin() => ExplorationOrigin(
  scopeId: 'book@revision-1:block-1',
  startingFen: _startFen,
  authoredPath: const [],
  authoredMoves: const [],
  label: 'Starting position',
);

ExplorationSession _sessionAtLeaf() =>
    ExplorationSession.initial(origin: _origin())
        .playUci('e2e4')
        .playUci('e7e5')
        .playUci('g1f3')
        .previous()
        .previous()
        .playUci('c7c5')
        .playUci('g1f3');

Finder _move(String path) => find.byKey(ValueKey('exploration-move-$path'));

void main() {
  testWidgets('every line stays visible as text and can be selected', (
    tester,
  ) async {
    final session = _sessionAtLeaf().previous();
    final selected = <List<int>>[];
    await tester.pumpWidget(_treeApp(session, onSelectPath: selected.add));

    // 1. e4 e5 2. Nf3 with 1... c5 2. Nf3 below it.
    expect(find.text('1. e4'), findsOneWidget);
    expect(find.text('e5'), findsOneWidget);
    expect(find.text('1... c5'), findsOneWidget);
    expect(find.text('2. Nf3'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('1... c5')).dy,
      greaterThan(tester.getTopLeft(find.text('e5')).dy),
    );
    Tristate isSelected(String path) => tester
        .getSemantics(_move(path))
        .getSemanticsData()
        .flagsCollection
        .isSelected;
    expect(isSelected('0.1'), Tristate.isTrue);
    expect(isSelected('0'), Tristate.isFalse);

    await tester.tap(find.text('e5'));
    await tester.tap(_move('0.1.0'));
    expect(selected, [
      [0, 0],
      [0, 1, 0],
    ]);
  });

  testWidgets('other first moves and nested lines are shown in order', (
    tester,
  ) async {
    final session = ExplorationSession.initial(origin: _origin())
        .playUci('e2e4')
        .playUci('e7e5')
        .playUci('g1f3')
        .previous()
        .playUci('f1c4')
        .playUci('g8f6')
        .previous()
        .playUci('b8c6')
        .first()
        .playUci('d2d4');
    await tester.pumpWidget(_treeApp(session));
    final rows = [
      for (final text in ['1. e4', '1. d4', '2. Bc4', '2... Nc6'])
        tester.getTopLeft(find.text(text)),
    ];
    for (var index = 1; index < rows.length; index++) {
      expect(rows[index].dy, greaterThan(rows[index - 1].dy));
    }
    expect(rows[3].dx, greaterThan(rows[2].dx));
  });

  testWidgets('marks where engine moves start and deletes on a long press', (
    tester,
  ) async {
    final session = ExplorationSession.initial(origin: _origin())
        .playUci('e2e4', engineOrigin: true)
        .playUci('e7e5', engineOrigin: true)
        .first()
        .playUci('d2d4');
    final deleted = <List<int>>[];
    await tester.pumpWidget(_treeApp(session, onDeleteBranch: deleted.add));

    expect(find.byIcon(Icons.memory), findsOneWidget);
    expect(find.bySemanticsLabel('1... e5, from engine'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    await tester.longPress(find.text('e5'));
    expect(deleted, [
      [0, 0],
    ]);
    expect(currentExplorationMoveLabel(session), '1. d4');
    expect(currentExplorationMoveLabel(session.first()), isNull);
  });

  testWidgets('navigation scrolls the current move into view', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var session = ExplorationSession.initial(origin: _origin());
    late StateSetter updateHost;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) {
                updateHost = setState;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [const SizedBox(height: 720), _tree(session)],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    session = session.playUci('e2e4');
    updateHost(() {});
    await tester.pumpAndSettle();

    final moveRect = tester.getRect(find.text('1. e4'));
    final viewportRect = tester.getRect(find.byType(Scrollable).first);
    expect(moveRect.overlaps(viewportRect), isTrue);
  });
}

Widget _treeApp(
  ExplorationSession session, {
  ValueChanged<List<int>>? onSelectPath,
  ValueChanged<List<int>>? onDeleteBranch,
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: _tree(
        session,
        onSelectPath: onSelectPath,
        onDeleteBranch: onDeleteBranch,
      ),
    ),
  ),
);

Widget _tree(
  ExplorationSession session, {
  ValueChanged<List<int>>? onSelectPath,
  ValueChanged<List<int>>? onDeleteBranch,
}) => ExplorationMoveTree(
  session: session,
  onSelectPath: onSelectPath ?? (_) {},
  onDeleteBranch: onDeleteBranch,
);
