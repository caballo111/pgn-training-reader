import 'dart:async';

import 'package:chessground/chessground.dart' as chessground;
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/domain/analysis/analysis_engine.dart';
import 'package:pgntrainingreader/domain/analysis/exploration_repository.dart';
import 'package:pgntrainingreader/domain/analysis/exploration_session.dart';
import 'package:pgntrainingreader/features/analysis/presentation/exploration_workspace.dart';
import 'package:pgntrainingreader/features/analysis/presentation/analysis_panel.dart';
import 'package:pgntrainingreader/features/analysis/presentation/engine_preference.dart';
import 'package:pgntrainingreader/features/analysis/presentation/evaluation_bar.dart';
import 'package:pgntrainingreader/features/analysis/presentation/exploration_board.dart';
import 'package:pgntrainingreader/features/analysis/presentation/exploration_move_tree.dart';
import 'package:pgntrainingreader/domain/training/puzzle_evaluator.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

ExplorationOrigin _origin({
  String label = 'starting position',
  String startingFen = _startFen,
  List<String> authoredMoves = const [],
  String scopeId = 'book@revision-1:block-1',
}) => ExplorationOrigin(
  scopeId: scopeId,
  startingFen: startingFen,
  authoredPath: const [],
  authoredMoves: authoredMoves,
  label: label,
);

void main() {
  testWidgets('manual moves keep sibling personal branches navigable', (
    tester,
  ) async {
    await tester.pumpWidget(_workspace());
    await tester.pumpAndSettle();

    await _submit(tester, 'e2e4');
    await _submit(tester, 'e7e5');
    expect(find.text('1. e4'), findsOneWidget);
    expect(find.text('e5'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous move'));
    await tester.pumpAndSettle();
    await _submit(tester, 'e7e6');
    expect(find.text('1... e6'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous move'));
    await tester.pumpAndSettle();
    expect(find.text('e5'), findsOneWidget);
    expect(find.text('1... e6'), findsOneWidget);
  });

  testWidgets('notation uses the side and move number at a black origin', (
    tester,
  ) async {
    await tester.pumpWidget(
      _workspace(
        origin: _origin(authoredMoves: const ['e2e4'], label: '1. e4'),
      ),
    );
    await tester.pumpAndSettle();
    await _submit(tester, 'e7e5');
    await _submit(tester, 'g1f3');

    expect(find.text('1... e5'), findsOneWidget);
    expect(find.text('2. Nf3'), findsOneWidget);
  });

  testWidgets('return waits for the latest draft write', (tester) async {
    final repository = _FakeExplorationRepository();
    repository.saveGate = Completer<void>();
    var returned = false;
    await tester.pumpWidget(
      _workspace(repository: repository, onReturn: () => returned = true),
    );
    await tester.pumpAndSettle();
    await _submit(tester, 'e2e4');

    await tester.tap(find.byTooltip('Return to reading'));
    await tester.pump();
    expect(repository.saveCalls, 1);
    expect(returned, isFalse);

    repository.saveGate!.complete();
    await tester.pump(const Duration(milliseconds: 50));
    expect(returned, isTrue);
  });

  testWidgets('save error retains the tree and retry permits return', (
    tester,
  ) async {
    final repository = _FakeExplorationRepository()..failNextSave = true;
    var returns = 0;
    await tester.pumpWidget(
      _workspace(repository: repository, onReturn: () => returns++),
    );
    await tester.pumpAndSettle();
    await _submit(tester, 'e2e4', settle: false);
    await tester.tap(find.byTooltip('Return to reading'));
    await tester.pumpAndSettle();

    expect(returns, 0);
    expect(find.textContaining('Your moves are still here'), findsOneWidget);
    expect(find.text('1. e4'), findsOneWidget);

    await tester.tap(find.text('Retry save'));
    await tester.pumpAndSettle();
    expect(repository.saveCalls, 2);
    await tester.tap(find.byTooltip('Return to reading'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(returns, 1);
  });

  testWidgets(
    'late save from a replaced origin cannot change new draft state',
    (tester) async {
      final repository = _FakeExplorationRepository()
        ..saveGate = Completer<void>()
        ..failNextSave = true;
      var origin = _origin();
      late StateSetter updateHost;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                updateHost = setState;
                return ExplorationWorkspace(
                  origin: origin,
                  repository: repository,
                  orientation: PuzzleSide.white,
                  onReturn: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _submit(tester, 'e2e4', settle: false);
      await tester.pump(const Duration(milliseconds: 350));
      expect(repository.saveCalls, 1);

      origin = _origin(
        label: 'next origin',
        scopeId: 'book@revision-2:block-1',
      );
      updateHost(() {});
      await tester.pumpAndSettle();
      expect(_draftOrigin(tester), 'next origin');
      expect(
        find.text('Play a move on the board to explore it.'),
        findsOneWidget,
      );

      repository.saveGate!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Exploration not saved'), findsNothing);
      expect(_draftOrigin(tester), 'next origin');
    },
  );

  testWidgets(
    'phone portrait and landscape preserve board and Analysis return',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_workspace(textScaler: TextScaler.linear(2)));
      await tester.pumpAndSettle();

      expect(find.text('Analysis'), findsOneWidget);
      expect(find.byTooltip('Return to reading'), findsOneWidget);
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .interactive,
        isTrue,
      );
      await _tapSquare(tester, 'e2', orientation: chess.Side.white);
      await _tapSquare(tester, 'e4', orientation: chess.Side.white);

      await tester.binding.setSurfaceSize(const Size(640, 320));
      await tester.pumpWidget(_workspace(textScaler: TextScaler.linear(2)));
      await tester.pumpAndSettle();
      expect(find.text('Analysis'), findsOneWidget);
      expect(find.byTooltip('Return to reading'), findsOneWidget);
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .interactive,
        isTrue,
      );
      await _tapSquare(tester, 'e7', orientation: chess.Side.white);
      await _tapSquare(tester, 'e5', orientation: chess.Side.white);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'seeded suggestion selects its new branch and preserves a draft',
    (tester) async {
      final repository = _FakeExplorationRepository()
        ..loaded = ExplorationSession.initial(origin: _origin())
            .playUci('d2d4');
      await tester.pumpWidget(
        _workspace(
          repository: repository,
          initialMoves: const ['e2e4', 'e7e5'],
          initialMovesAreEngine: true,
        ),
      );
      await tester.pumpAndSettle();

      // The explicitly requested line is selected, while the previous d4
      // branch remains available at the authored origin.
      expect(find.text('1. e4'), findsOneWidget);
      expect(find.text('e5'), findsOneWidget);
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .controller
            .fen,
        _startFen,
      );
      await tester.tap(find.byTooltip('First move'));
      await tester.pumpAndSettle();
      expect(find.text('1. d4'), findsOneWidget);
      expect(find.text('1. e4'), findsOneWidget);
    },
  );

  testWidgets(
    'invalid seeded line retains existing draft without partial moves',
    (tester) async {
      final original = ExplorationSession.initial(origin: _origin())
          .playUci('d2d4');
      final repository = _FakeExplorationRepository()..loaded = original;
      await tester.pumpWidget(
        _workspace(
          repository: repository,
          initialMoves: const ['e2e4', 'e2e3'],
          initialMovesAreEngine: true,
        ),
      );
      await tester.pumpAndSettle();
      final board = tester.widget<chessground.Chessboard>(
        find.byType(chessground.Chessboard),
      );
      expect(board.controller.fen, original.position.fen);
      expect(
        find.textContaining('does not match the selected position'),
        findsOneWidget,
      );
      expect(repository.saveCalls, 0);
      expect(find.text('1. e4'), findsNothing);
    },
  );

  testWidgets('clear exploration can be undone and saves restored moves', (
    tester,
  ) async {
    final repository = _FakeExplorationRepository();
    await tester.pumpWidget(_workspace(repository: repository));
    await tester.pumpAndSettle();
    await _submit(tester, 'e2e4');
    await _submit(tester, 'e7e5');
    final originalFen = tester
        .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
        .controller
        .fen;
    await tester.tap(find.byTooltip('Analysis actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear exploration'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
          .controller
          .fen,
      _startFen,
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
          .controller
          .fen,
      originalFen,
    );
    expect(repository.saved.last.moves, ['e2e4', 'e7e5']);
  });

  testWidgets(
    'adding an engine line preserves the board cursor and labels its moves',
    (tester) async {
      final repository = _FakeExplorationRepository();
      await tester.pumpWidget(_workspace(repository: repository));
      await tester.pumpAndSettle();
      await _submit(tester, 'e2e4');
      final originalFen = tester
          .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
          .controller
          .fen;
      tester
          .widget<AnalysisPanel>(find.byType(AnalysisPanel))
          .onExploreSuggestion!(const ['e7e5', 'g1f3']);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .controller
            .fen,
        originalFen,
      );
      final saved = repository.saved.last;
      expect(saved.currentPath, [0]);
      expect(saved.selectedLine.map((move) => move.uci), [
        'e2e4',
        'e7e5',
        'g1f3',
      ]);
      expect(saved.selectedLine.map((move) => move.engineOrigin), [
        false,
        true,
        true,
      ]);
      await tester.tap(find.byTooltip('Next move'));
      await tester.pumpAndSettle();
      expect(repository.saved.last.moves, ['e2e4', 'e7e5']);
    },
  );

  testWidgets(
    'invalid added engine line does not leave a partially inserted branch',
    (tester) async {
      final repository = _FakeExplorationRepository();
      await tester.pumpWidget(_workspace(repository: repository));
      await tester.pumpAndSettle();
      await _submit(tester, 'e2e4');
      final saves = repository.saveCalls;
      tester
          .widget<AnalysisPanel>(find.byType(AnalysisPanel))
          .onExploreSuggestion!(const ['e7e5', 'e7e6']);
      await tester.pumpAndSettle();
      expect(repository.saveCalls, saves);
      expect(repository.saved.last.selectedLine.map((move) => move.uci), [
        'e2e4',
      ]);
      expect(
        find.textContaining('Your moves have not changed'),
        findsOneWidget,
      );
    },
  );

  testWidgets('compact board frees reading space and expands again', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_workspace());
    await tester.pumpAndSettle();
    final initialWidth = tester
        .getSize(find.byType(chessground.Chessboard))
        .width;
    await tester.tap(find.byTooltip('Analysis actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compact board'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(chessground.Chessboard)).width,
      lessThan(initialWidth),
    );
    await tester.tap(find.byTooltip('Analysis actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expand board'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(chessground.Chessboard)).width,
      initialWidth,
    );
  });

  testWidgets('a temporary draft is labeled without scrolling', (tester) async {
    await tester.pumpWidget(_workspace());
    await tester.pumpAndSettle();
    expect(find.textContaining('Temporary exploration'), findsOneWidget);
  });

  testWidgets(
    'the engine choice carries over to the next workspace and start',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final stored = await SharedPreferences.getInstance();
      var preference = EnginePreference(preferences: stored);
      Future<void> open() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          EnginePreferenceScope(
            preference: preference,
            child: _workspace(engineFactory: _FakeEngine.new),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.byType(EvaluationBar), findsNothing);
      await tester.tap(find.byKey(const ValueKey('engine-toggle')));
      await tester.pumpAndSettle();

      await open();
      expect(find.byType(EvaluationBar), findsOneWidget);

      preference = EnginePreference(preferences: stored);
      await open();
      expect(find.byType(EvaluationBar), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('engine-toggle')));
      await tester.pumpAndSettle();

      await open();
      expect(find.byType(EvaluationBar), findsNothing);
    },
  );

  testWidgets(
    'analysis arrows follow selected move before sibling alternatives and flip with the board',
    (tester) async {
      await tester.pumpWidget(
        _workspace(
          initialMoves: const ['e2e4', 'e7e5'],
          initialMovesAreEngine: true,
        ),
      );
      await tester.pumpAndSettle();
      final boardFinder = find.byType(ExplorationBoard);
      expect(tester.widget<ExplorationBoard>(boardFinder).arrows, ['e2e4']);

      await _submit(tester, 'd2d4');
      await tester.tap(find.byTooltip('First move'));
      await tester.pumpAndSettle();
      expect(tester.widget<ExplorationBoard>(boardFinder).arrows, [
        'd2d4',
        'e2e4',
      ]);

      await tester.tap(find.byTooltip('Analysis actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flip board'));
      await tester.pumpAndSettle();
      final board = tester.widget<ExplorationBoard>(boardFinder);
      expect(board.orientation, PuzzleSide.black);
      expect(board.arrows, ['d2d4', 'e2e4']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'header menu clears exploration with undo while return stays in the header',
    (tester) async {
      await tester.pumpWidget(_workspace());
      await tester.pumpAndSettle();
      expect(find.text('Analysis'), findsOneWidget);
      expect(find.byTooltip('Return to reading'), findsOneWidget);
      expect(find.text('Return to reading'), findsNothing);

      await _submit(tester, 'e2e4');
      await tester.tap(find.byTooltip('Analysis actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('analysis-menu-clear')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .controller
            .fen,
        _startFen,
      );

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .controller
            .fen,
        _fenAfter(const ['e2e4']),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Reset board returns to the authored origin and preserves the selected tree',
    (tester) async {
      final repository = _FakeExplorationRepository();
      await tester.pumpWidget(
        _workspace(
          repository: repository,
          initialMoves: const ['e2e4', 'e7e5'],
          initialMovesAreEngine: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next move'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next move'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .controller
            .fen,
        _fenAfter(const ['e2e4', 'e7e5']),
      );

      await tester.tap(find.byTooltip('Analysis actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('analysis-menu-reset')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
            .controller
            .fen,
        _startFen,
      );
      expect(find.text('1. e4'), findsOneWidget);
      expect(find.text('e5'), findsOneWidget);
      expect(
        tester.widget<ExplorationBoard>(find.byType(ExplorationBoard)).arrows,
        ['e2e4'],
      );

      await tester.pump(const Duration(milliseconds: 350));
      expect(repository.saved.last.currentPath, isEmpty);
      expect(repository.saved.last.selectedLine.map((move) => move.uci), [
        'e2e4',
        'e7e5',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  group('the line to the position', () {
    const line = ['e2e4', 'e7e5', 'g1f3'];
    ExplorationOrigin origin() => _origin(authoredMoves: line, label: '2. Nf3');
    String fen(WidgetTester tester) => tester
        .widget<chessground.Chessboard>(find.byType(chessground.Chessboard))
        .controller
        .fen;

    testWidgets('steps back to the start and forward again', (tester) async {
      await tester.pumpWidget(_workspace(origin: origin()));
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter(line));

      for (final count in [2, 1, 0]) {
        await tester.tap(find.byTooltip('Previous move'));
        await tester.pumpAndSettle();
        expect(fen(tester), _fenAfter(line.sublist(0, count)));
      }
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byIcon(Icons.chevron_left),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester.widget<ExplorationBoard>(find.byType(ExplorationBoard)).arrows,
        ['e2e4'],
      );

      await tester.tap(find.byTooltip('Next move'));
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter(const ['e2e4']));
      await tester.tap(find.byTooltip('Last move'));
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter(line));
      await tester.tap(find.byTooltip('First move'));
      await tester.pumpAndSettle();
      expect(fen(tester), _startFen);
    });

    testWidgets('its moves can be tapped', (tester) async {
      await tester.pumpWidget(_workspace(origin: origin()));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('book-line-ply-1'));
      await tester.ensureVisible(first);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter(const ['e2e4']));

      // Playing the line's own move follows it instead of branching.
      await _submit(tester, 'e7e5');
      expect(fen(tester), _fenAfter(const ['e2e4', 'e7e5']));
      expect(_draftOrigin(tester), '2. Nf3');
    });

    testWidgets('a move from an earlier position is saved at that position', (
      tester,
    ) async {
      final repository = _KeyedExplorationRepository();
      await tester.pumpWidget(
        _workspace(origin: origin(), repository: repository),
      );
      await tester.pumpAndSettle();
      await _submit(tester, 'b8c6');
      await tester.tap(find.byTooltip('First move'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous move'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous move'));
      await tester.pumpAndSettle();
      await _submit(tester, 'c7c5');

      expect(fen(tester), _fenAfter(const ['e2e4', 'c7c5']));
      expect(_draftOrigin(tester), '1. e4');
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        repository.drafts.values.map((session) => session.moves.join(' ')),
        containsAll(['e2e4 e7e5 g1f3', 'e2e4 c7c5']),
      );

      // Going to the end of the line brings back the moves kept there.
      await tester.tap(find.byKey(const ValueKey('book-line-ply-3')));
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter(line));
      await tester.tap(find.byTooltip('Next move'));
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter([...line, 'b8c6']));
    });

    testWidgets('unsaved moves survive a visit to an earlier position', (
      tester,
    ) async {
      await tester.pumpWidget(_workspace(origin: origin()));
      await tester.pumpAndSettle();
      await _submit(tester, 'b8c6');
      await tester.tap(find.byKey(const ValueKey('book-line-ply-0')));
      await tester.pumpAndSettle();
      await _submit(tester, 'd2d4');
      expect(fen(tester), _fenAfter(const ['d2d4']));
      await tester.tap(find.byKey(const ValueKey('book-line-ply-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next move'));
      await tester.pumpAndSettle();
      expect(fen(tester), _fenAfter([...line, 'b8c6']));
    });

    testWidgets('a failed save keeps the moves and does not switch', (
      tester,
    ) async {
      final repository = _KeyedExplorationRepository()..failSaves = true;
      await tester.pumpWidget(
        _workspace(origin: origin(), repository: repository),
      );
      await tester.pumpAndSettle();
      await _submit(tester, 'b8c6');
      await tester.tap(find.byKey(const ValueKey('book-line-ply-1')));
      await tester.pumpAndSettle();
      await _submit(tester, 'c7c5');
      expect(find.textContaining('Your moves are still here'), findsOneWidget);
      expect(_draftOrigin(tester), '2. Nf3');
      expect(find.text('2... Nc6'), findsOneWidget);
    });
  });

  testWidgets('one menu holds engine and move actions', (tester) async {
    await tester.pumpWidget(_workspace(engineFactory: _FakeEngine.new));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Analysis actions'));
    await tester.pumpAndSettle();
    expect(find.text('Analyze deeper'), findsNothing);
    expect(find.textContaining('Delete from'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('engine-toggle')));
    await _submit(tester, 'e2e4');
    await _submit(tester, 'e7e5');
    await tester.tap(find.byTooltip('Analysis actions'));
    await tester.pumpAndSettle();
    expect(find.text('Pause engine'), findsOneWidget);
    await tester.tap(find.text('Delete from 1... e5'));
    await tester.pumpAndSettle();
    expect(find.text('e5'), findsNothing);
    expect(find.text('1. e4'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('e5'), findsOneWidget);
  });

  testWidgets('a long press deletes from that move and can be undone', (
    tester,
  ) async {
    await tester.pumpWidget(_workspace());
    await tester.pumpAndSettle();
    await _submit(tester, 'e2e4');
    await _submit(tester, 'e7e5');
    await tester.longPress(find.text('1. e4'));
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsOneWidget);
    expect(find.text('e5'), findsOneWidget);
  });

  testWidgets('the engine adds a bar beside the board and its best move', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_workspace(engineFactory: _FakeEngine.new));
    await tester.pumpAndSettle();
    expect(find.byType(EvaluationBar), findsNothing);
    final boardBefore = tester.getRect(find.byType(chessground.Chessboard));

    await tester.tap(find.byKey(const ValueKey('engine-toggle')));
    await tester.pumpAndSettle();
    final board = tester.getRect(find.byType(chessground.Chessboard));
    expect(board, boardBefore);
    final bar = tester.getRect(find.byType(EvaluationBar));
    expect(bar.left, greaterThan(board.right));
    expect(bar.top, board.top);
    expect(bar.height, board.height);
    expect(find.text('+1.2'), findsOneWidget);
    expect(
      tester.widget<ExplorationBoard>(find.byType(ExplorationBoard)).arrows,
      ['e2e4'],
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('compact-analysis-row'))).height,
      36,
    );

    await tester.tap(find.byKey(const ValueKey('engine-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(EvaluationBar), findsNothing);
    expect(
      tester.widget<ExplorationBoard>(find.byType(ExplorationBoard)).arrows,
      isEmpty,
    );
  });
}

/// Where the moves being explored branch off.
String _draftOrigin(WidgetTester tester) => tester
    .widget<ExplorationMoveTree>(find.byType(ExplorationMoveTree))
    .session
    .origin
    .label;

Widget _workspace({
  ExplorationOrigin? origin,
  ExplorationRepository? repository,
  List<String> initialMoves = const [],
  bool initialMovesAreEngine = false,
  AnalysisEngineFactory? engineFactory,
  VoidCallback? onReturn,
  TextScaler? textScaler,
}) => MaterialApp(
  builder: (context, child) => textScaler == null
      ? child!
      : MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
  home: Scaffold(
    body: ExplorationWorkspace(
      origin: origin ?? _origin(),
      repository: repository,
      orientation: PuzzleSide.white,
      initialMoves: initialMoves,
      initialMovesAreEngine: initialMovesAreEngine,
      engineFactory: engineFactory,
      onReturn: onReturn ?? () {},
    ),
  ),
);

String _fenAfter(List<String> moves) {
  var position = chess.Chess.fromSetup(chess.Setup.parseFen(_startFen));
  for (final uci in moves) {
    position = position.play(chess.Move.parse(uci)!) as chess.Chess;
  }
  return position.fen;
}

Future<void> _submit(
  WidgetTester tester,
  String uci, {
  bool settle = true,
}) async {
  final board = tester.widget<chessground.Chessboard>(
    find.byType(chessground.Chessboard),
  );
  board.onMove!(chess.Move.parse(uci)!);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _tapSquare(
  WidgetTester tester,
  String square, {
  required chess.Side orientation,
}) async {
  final rect = tester.getRect(find.byType(chessground.Chessboard));
  final file = square.codeUnitAt(0) - 'a'.codeUnitAt(0);
  final rank = int.parse(square[1]) - 1;
  final column = orientation == chess.Side.white ? file : 7 - file;
  final row = orientation == chess.Side.white ? 7 - rank : rank;
  await tester.tapAt(
    rect.topLeft +
        Offset((column + 0.5) * rect.width / 8, (row + 0.5) * rect.height / 8),
  );
  await tester.pump();
}

final class _FakeExplorationRepository implements ExplorationRepository {
  ExplorationSession? loaded;
  Completer<void>? saveGate;
  bool failNextSave = false;
  int saveCalls = 0;
  final List<ExplorationSession> saved = [];

  @override
  Future<ExplorationSession?> load(ExplorationOrigin origin) async => loaded;

  @override
  Future<void> save(ExplorationSession session) async {
    saveCalls++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('disk is full');
    }
    saved.add(session);
    loaded = session;
  }
}

/// Keeps one draft per position, as the real repository does.
final class _KeyedExplorationRepository implements ExplorationRepository {
  final Map<String, ExplorationSession> drafts = {};
  bool failSaves = false;

  @override
  Future<ExplorationSession?> load(ExplorationOrigin origin) async =>
      drafts[origin.identityKey];

  @override
  Future<void> save(ExplorationSession session) async {
    if (failSaves) throw StateError('disk is full');
    drafts[session.origin.identityKey] = session;
  }
}

final class _FakeEngine implements AnalysisEngine {
  @override
  Stream<AnalysisResult> analyze({
    required String startingFen,
    required List<String> moves,
    required Duration budget,
  }) => Stream.value(
    const AnalysisResult(
      depth: 12,
      centipawns: 120,
      principalVariation: ['e2e4', 'e7e5'],
      isComplete: true,
    ),
  );

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
