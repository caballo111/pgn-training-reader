import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../domain/analysis/exploration_repository.dart';
import '../../../domain/analysis/exploration_session.dart';
import '../../../domain/training/puzzle_evaluator.dart';
import '../../../shared/presentation/study_immersive_scope.dart';
import '../../../shared/presentation/study_layout.dart';
import 'analysis_panel.dart';
import 'book_line_table.dart';
import 'engine_preference.dart';
import 'evaluation_bar.dart';
import 'exploration_board.dart';
import 'exploration_move_tree.dart';

/// A nested, personal analysis workspace anchored at one authored occurrence.
///
/// The parent remains responsible for preserving and restoring its authored
/// cursor and scroll position. This widget only owns the independent personal
/// tree and asks its parent to return after pending saves finish.
final class ExplorationWorkspace extends StatefulWidget {
  const ExplorationWorkspace({
    required this.origin,
    required this.orientation,
    required this.onReturn,
    this.repository,
    this.engineFactory,
    this.initialMoveUci,
    this.initialMoves = const [],
    this.initialMovesAreEngine = false,
    this.persistenceMessage,
    this.bookContext,
    this.returnLabel = 'Return to reading',
    super.key,
  });

  final ExplorationOrigin origin;
  final ExplorationRepository? repository;
  final AnalysisEngineFactory? engineFactory;
  final PuzzleSide orientation;
  final String? initialMoveUci;
  final List<String> initialMoves;
  final bool initialMovesAreEngine;
  final String? persistenceMessage;
  final Widget? bookContext;
  final VoidCallback onReturn;
  final String returnLabel;

  @override
  ExplorationWorkspaceState createState() => ExplorationWorkspaceState();
}

/// Public state so a parent block-navigation action can await persistence.
final class ExplorationWorkspaceState extends State<ExplorationWorkspace> {
  ExplorationSession? _session;

  /// The position on the board when it is another one of the line to the
  /// origin: an empty session there. Playing a move from it opens that
  /// position's own draft, so moves are kept where they branch off.
  ExplorationSession? _lineView;

  /// Whether another position's draft is being opened.
  Future<void>? _originSwitch;

  /// Moves tried at other positions of the line when nothing is saved.
  final Map<String, ExplorationSession> _temporaryDrafts = {};
  List<String> _engineSuggestionArrows = const [];
  late PuzzleSide _orientation = widget.orientation;
  bool _loading = true;
  bool _loadFailed = false;
  bool _returning = false;
  bool _dirty = false;
  bool _saveFailed = false;
  bool _compactBoard = false;
  ExplorationSession? _undoSession;
  String? _failureMessage;
  int _changeGeneration = 0;
  Timer? _saveDebounce;
  Future<void> _saveTail = Future<void>.value();
  Future<void>? _pendingSave;
  int? _pendingSaveGeneration;
  Future<void>? _loadFuture;
  final GlobalKey<AnalysisPanelState> _analysisKey =
      GlobalKey<AnalysisPanelState>();

  /// The engine's on/off state, shown as a toggle in the header.
  final ValueNotifier<EngineToggleState> _engineToggle =
      ValueNotifier<EngineToggleState>((on: false, enabled: false));

  /// The engine's score, shown as a bar beside the board.
  final ValueNotifier<EngineScoreState> _engineScore =
      ValueNotifier<EngineScoreState>((running: false, score: null));

  @override
  void initState() {
    super.initState();
    _loadFuture = _loadDraft();
    _engineScore.addListener(_engineScoreChanged);
  }

  void _toggleEngine(bool on) {
    final preference = EnginePreferenceScope.maybeOf(context);
    if (preference != null) unawaited(preference.setEnabled(on));
    unawaited(_analysisKey.currentState?.setEngineRequested(on));
  }

  void _engineScoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant ExplorationWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.origin.identityKey != widget.origin.identityKey) {
      _session = null;
      _lineView = null;
      _originSwitch = null;
      _temporaryDrafts.clear();
      _engineSuggestionArrows = const [];
      _loading = true;
      _loadFailed = false;
      _dirty = false;
      _saveFailed = false;
      _failureMessage = null;
      _undoSession = null;
      _changeGeneration++;
      _saveDebounce?.cancel();
      _loadFuture = _loadDraft();
    }
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _engineToggle.dispose();
    _engineScore.dispose();
    super.dispose();
  }

  /// Flushes pending draft writes before the parent leaves this workspace.
  /// Throws if the durable write fails so route navigation can be blocked.
  Future<void> prepareToLeave() async {
    final wasReturning = _returning;
    if (!wasReturning && mounted) setState(() => _returning = true);
    try {
      await _prepareToLeave();
    } finally {
      if (!wasReturning && mounted) setState(() => _returning = false);
    }
  }

  Future<void> _prepareToLeave() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    final analysis = _analysisKey.currentState;
    if (analysis != null) await analysis.prepareToLeave();
    if (_loading) await _loadFuture;
    await _originSwitch;
    if (_loadFailed) {
      return; // Unknown or unreadable data must never be replaced.
    }
    if (widget.repository == null || !_dirty) {
      await _saveTail;
      return;
    }
    await _saveNow();
  }

  Future<void> _loadDraft() async {
    final origin = widget.origin;
    try {
      final loaded = await widget.repository?.load(origin);
      if (!mounted || widget.origin.identityKey != origin.identityKey) return;
      var next = loaded ?? ExplorationSession.initial(origin: origin);
      var seeded = false;
      final initial = <String>[
        if (widget.initialMoveUci != null) widget.initialMoveUci!,
        ...widget.initialMoves,
      ];
      if (widget.initialMoveUci != null &&
          widget.initialMoves.isNotEmpty &&
          widget.initialMoves.first == widget.initialMoveUci) {
        initial.removeAt(0);
      }
      if (initial.isNotEmpty) {
        var seed = next.first();
        try {
          for (final move in initial) {
            seed = seed.playUci(
              move,
              engineOrigin: widget.initialMovesAreEngine,
            );
          }
          seeded = true;
          next = widget.initialMovesAreEngine ? seed.first() : seed;
        } on ArgumentError {
          _failureMessage =
              'This line does not match the selected position. '
              'Your existing exploration is still here.';
        }
      }
      setState(() {
        _session = next;
        _engineSuggestionArrows = const [];
        _loading = false;
        _loadFailed = false;
        _dirty = seeded && widget.repository != null;
      });
      if (seeded && widget.repository != null) _scheduleSave();
    } on Object catch (error) {
      if (!mounted || widget.origin.identityKey != origin.identityKey) return;
      setState(() {
        _session = ExplorationSession.initial(origin: origin);
        _engineSuggestionArrows = const [];
        _loading = false;
        _loadFailed = true;
        _failureMessage =
            'Could not load this saved exploration. '
            'Nothing was overwritten. ${_messageFor(error)}';
      });
    }
  }

  void _retryLoad() {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _failureMessage = null;
      _engineSuggestionArrows = const [];
    });
    _loadFuture = _loadDraft();
  }

  void _accept(ExplorationSession session) {
    final previous = _session;
    final positionChanged =
        previous == null ||
        previous.origin.identityKey != session.origin.identityKey ||
        !listEquals((_lineView ?? previous).moves, session.moves);
    setState(() {
      _session = session;
      _lineView = null;
      if (positionChanged) _engineSuggestionArrows = const [];
      _changeGeneration++;
      _dirty = widget.repository != null;
      _saveFailed = false;
      _failureMessage = null;
    });
    if (widget.repository != null) _scheduleSave();
  }

  void _onSuggestionArrowsChanged(List<String> moves) {
    void apply() {
      if (!mounted) return;
      final session = _lineView ?? _session;
      final safe = <String>[];
      if (session != null && !_loadFailed && !_returning) {
        for (final uci in moves) {
          final move = chess.Move.parse(uci);
          if (move is! chess.NormalMove ||
              !session.position.isLegal(move) ||
              safe.contains(move.uci)) {
            continue;
          }
          safe.add(move.uci);
          if (safe.length == 3) break;
        }
      }
      if (listEquals(_engineSuggestionArrows, safe)) return;
      setState(() => _engineSuggestionArrows = List.unmodifiable(safe));
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => apply());
      return;
    }
    apply();
  }

  List<String> _arrowsFor(ExplorationSession session) {
    if (_returning || _loading || _loadFailed) return const [];
    final engineMoves = <String>[];
    for (final uci in _engineSuggestionArrows) {
      final move = chess.Move.parse(uci);
      if (move is chess.NormalMove &&
          session.position.isLegal(move) &&
          !engineMoves.contains(move.uci)) {
        engineMoves.add(move.uci);
        if (engineMoves.length == 3) break;
      }
    }
    // With the engine on, an arrow always means its best move.
    if (engineMoves.isNotEmpty || _engineScore.value.running) {
      return List.unmodifiable(engineMoves);
    }

    final selectedLine = session.selectedLine;
    final nextIndex = session.currentPath.length;
    final candidates = <String>[
      if (nextIndex < selectedLine.length) selectedLine[nextIndex].uci,
      ...session.branches
          .map((branch) => branch.uci)
          .where(
            (uci) =>
                nextIndex >= selectedLine.length ||
                uci != selectedLine[nextIndex].uci,
          ),
      ?_nextLineMove,
    ];
    final safe = <String>[];
    for (final uci in candidates) {
      final move = chess.Move.parse(uci);
      if (move is! chess.NormalMove ||
          !session.position.isLegal(move) ||
          safe.contains(move.uci)) {
        continue;
      }
      safe.add(move.uci);
      if (safe.length == 3) break;
    }
    return List.unmodifiable(safe);
  }

  void _play(String uci) {
    final session = _session;
    if (session == null || _blocked) return;
    if (uci == _nextLineMove) {
      _showLinePly(_shownPly! + 1);
      return;
    }
    if (_lineView != null) {
      _openLineDraft(_shownPly!, (session) => session.playUci(uci));
      return;
    }
    try {
      _undoSession = null;
      _accept(session.playUci(uci));
    } on ArgumentError catch (error) {
      setState(() => _failureMessage = _messageFor(error));
    }
  }

  void _playSuggestedMoves(List<String> moves) {
    final current = _session;
    if (current == null || _blocked) return;
    if (_lineView != null) {
      _openLineDraft(_shownPly!, (session) {
        var next = session;
        for (final move in moves) {
          next = next.playUci(move, engineOrigin: true);
        }
        return next.first();
      });
      return;
    }
    var session = current;
    try {
      for (final move in moves) {
        session = session.playUci(move, engineOrigin: true);
      }
    } on ArgumentError {
      setState(() {
        _failureMessage =
            'The engine line could not be added at this position. '
            'Your moves have not changed.';
      });
      return;
    }
    if (session != current) {
      _undoSession = null;
      _accept(session.selectPath(current.currentPath));
    }
  }

  void _deleteVariation(List<int> path) {
    final current = _session;
    if (current == null || _blocked) return;
    _undoSession = current;
    _accept(current.deleteVariation(path));
    _offerUndo('Variation deleted');
  }

  void _clearExploration() {
    final current = _session;
    if (current == null || current.root.isEmpty || _blocked) {
      return;
    }
    _undoSession = current;
    _accept(current.clearExploration());
    _offerUndo('Exploration cleared');
  }

  void _offerUndo(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            final previous = _undoSession;
            if (previous == null || _blocked || !mounted) return;
            _undoSession = null;
            _accept(previous);
          },
        ),
      ),
    );
  }

  void _navigate(ExplorationSession Function(ExplorationSession) transform) {
    final session = _session;
    if (session == null || _blocked) return;
    _accept(transform(session));
  }

  bool get _blocked => _loadFailed || _returning || _originSwitch != null;

  int get _lineLength => widget.origin.authoredMoves.length;

  /// How many moves of the line are played on the board, or null once the
  /// learner's own moves have left it.
  int? get _shownPly {
    final view = _lineView;
    if (view != null) return view.origin.authoredMoves.length;
    final session = _session;
    if (session == null || session.currentPath.isNotEmpty) return null;
    return session.origin.authoredMoves.length;
  }

  /// The line's own next move from the position on the board, if any.
  String? get _nextLineMove {
    final ply = _shownPly;
    if (ply == null || ply >= _lineLength) return null;
    return widget.origin.authoredMoves[ply];
  }

  ExplorationOrigin _originAtPly(int ply) {
    final origin = widget.origin;
    if (ply == _lineLength) return origin;
    // A path with one index per move identifies the earlier position by
    // itself, so this is the same draft as exploring from there directly.
    // Otherwise the position needs a name of its own.
    final pathMatches = origin.authoredPath.length == _lineLength;
    return ExplorationOrigin(
      scopeId: origin.scopeId,
      startingFen: origin.startingFen,
      authoredPath: pathMatches
          ? origin.authoredPath.sublist(0, ply)
          : origin.authoredPath,
      authoredMoves: origin.authoredMoves.sublist(0, ply),
      label: ply == 0
          ? 'starting position'
          : bookLineMoves(origin)[ply - 1].label,
      discriminator: pathMatches
          ? origin.discriminator
          : '${origin.discriminator ?? 'line'}@$ply',
    );
  }

  /// Puts the position after [ply] moves of the line on the board.
  void _showLinePly(int ply) {
    final session = _session;
    if (session == null || _blocked || ply < 0 || ply > _lineLength) return;
    if (ply == session.origin.authoredMoves.length) {
      if (session.currentPath.isNotEmpty) {
        _accept(session.first());
      } else if (_lineView != null) {
        setState(() {
          _lineView = null;
          _engineSuggestionArrows = const [];
        });
      }
      return;
    }
    if (ply == _lineLength) {
      // Back where the analysis was opened: show the moves kept there.
      _openLineDraft(ply);
      return;
    }
    if (session.currentPath.isNotEmpty) _accept(session.first());
    setState(() {
      _lineView = ExplorationSession.initial(origin: _originAtPly(ply));
      _engineSuggestionArrows = const [];
    });
  }

  /// Makes the position after [ply] moves the one being explored, then
  /// applies [change] to the moves already kept there.
  void _openLineDraft(
    int ply, [
    ExplorationSession Function(ExplorationSession)? change,
  ]) {
    late final Future<void> operation;
    operation = _switchDraft(_originAtPly(ply), change).whenComplete(() {
      if (!identical(_originSwitch, operation)) return;
      _originSwitch = null;
      if (mounted) setState(() {});
    });
    _originSwitch = operation;
  }

  Future<void> _switchDraft(
    ExplorationOrigin origin,
    ExplorationSession Function(ExplorationSession)? change,
  ) async {
    final host = widget.origin.identityKey;
    final repository = widget.repository;
    bool stale() => !mounted || widget.origin.identityKey != host;
    _saveDebounce?.cancel();
    try {
      await _saveNow();
    } on Object {
      return; // The save error is on screen and the moves are still here.
    }
    if (stale()) return;
    final previous = _session!;
    final ExplorationSession opened;
    try {
      final loaded = repository == null
          ? _temporaryDrafts[origin.identityKey]
          : await repository.load(origin);
      opened = (loaded ?? ExplorationSession.initial(origin: origin)).first();
    } on Object catch (error) {
      if (stale()) return;
      setState(
        () => _failureMessage =
            'Could not open the moves saved at this position. '
            'Nothing was overwritten. ${_messageFor(error)}',
      );
      return;
    }
    if (stale()) return;
    ExplorationSession? changed;
    String? failure;
    try {
      changed = change?.call(opened);
    } on ArgumentError catch (error) {
      failure = _messageFor(error);
    }
    if (repository == null) {
      _temporaryDrafts[previous.origin.identityKey] = previous;
    }
    setState(() {
      _session = opened;
      _lineView = null;
      _undoSession = null;
      _changeGeneration++;
      _dirty = false;
      _saveFailed = false;
      _failureMessage = failure;
      _engineSuggestionArrows = const [];
    });
    if (changed != null) _accept(changed);
  }

  void _stepBack() {
    final ply = _shownPly;
    if (ply == null) {
      _navigate((session) => session.previous());
    } else {
      _showLinePly(ply - 1);
    }
  }

  void _stepForward() {
    if (_lineView == null && _session!.canNext) {
      _navigate((session) => session.next());
    } else if (_shownPly case final ply?) {
      _showLinePly(ply + 1);
    }
  }

  /// To the start of the learner's own moves, then to the start of the line.
  void _stepToFirst() {
    if (_shownPly == null) {
      _navigate((session) => session.first());
    } else {
      _showLinePly(0);
    }
  }

  /// To the position being explored, then to the end of its moves.
  void _stepToLast() {
    final session = _session!;
    final anchor = session.origin.authoredMoves.length;
    if (_lineView != null && _shownPly! < anchor) {
      _showLinePly(anchor);
    } else if (_lineView == null && session.canNext) {
      _navigate((session) => session.last());
    } else {
      _showLinePly(_lineLength);
    }
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_saveNow().catchError((Object _) {}));
    });
  }

  Future<void> _saveNow() {
    final repository = widget.repository;
    final session = _session;
    if (repository == null || session == null || !_dirty || _loadFailed) {
      return Future<void>.value();
    }
    final generation = _changeGeneration;
    final originKey = session.origin.identityKey;
    final pending = _pendingSave;
    if (pending != null && _pendingSaveGeneration == generation) {
      return pending;
    }
    final operation = _saveTail.then((_) => repository.save(session));
    _pendingSave = operation;
    _pendingSaveGeneration = generation;
    _saveTail = operation.catchError((Object _) {});
    unawaited(
      operation.then<void>(
        (_) {
          if (identical(_pendingSave, operation)) {
            _pendingSave = null;
            _pendingSaveGeneration = null;
          }
          if (!mounted ||
              _session?.origin.identityKey != originKey ||
              _changeGeneration != generation) {
            return;
          }
          setState(() {
            _dirty = false;
            _saveFailed = false;
            _failureMessage = null;
          });
        },
        onError: (Object error, StackTrace stack) {
          if (identical(_pendingSave, operation)) {
            _pendingSave = null;
            _pendingSaveGeneration = null;
          }
          if (!mounted ||
              _session?.origin.identityKey != originKey ||
              _changeGeneration != generation) {
            return;
          }
          setState(() {
            _saveFailed = true;
            _dirty = true;
            _failureMessage =
                'Exploration not saved. Your moves are still '
                'here. Retry the save before returning. ${_messageFor(error)}';
          });
        },
      ),
    );
    return operation;
  }

  Future<void> _retrySave() async {
    _saveDebounce?.cancel();
    try {
      await _saveNow();
    } on Object {
      // The failure text remains visible and the in-memory tree is retained.
    }
  }

  Future<void> _return() async {
    if (_returning || !mounted) return;
    setState(() => _returning = true);
    try {
      await prepareToLeave();
      if (!mounted) return;
      if (_saveFailed) {
        setState(() => _returning = false);
        return;
      }
      widget.onReturn();
    } on Object {
      if (!mounted) return;
      setState(() => _returning = false);
    }
  }

  // Analysis takes the whole screen: its own header replaces the host's app
  // bar, so there is one title and one back action.
  @override
  Widget build(BuildContext context) {
    return StudyImmersiveRequest(
      child: SafeArea(bottom: false, child: _buildWorkspace(context)),
    );
  }

  Widget _buildWorkspace(BuildContext context) {
    final session = _session;
    if (_loading || session == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final shown = _lineView ?? session;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_return());
      },
      child: StudyLayout(
        compactBoard: _compactBoard,
        header: _analysisHeader(),
        board: _boardWithEvaluation(
          ExplorationBoard(
            session: shown,
            orientation: _orientation,
            arrows: _arrowsFor(shown),
            enabled: !_loadFailed && !_returning,
            onMove: _play,
          ),
        ),
        actions: _treeControls(session),
        tools: AbsorbPointer(
          absorbing: _returning,
          child: AnalysisPanel(
            key: _analysisKey,
            startingFen: widget.origin.startingFen,
            moves: shown.moves,
            engineFactory: widget.engineFactory,
            compact: true,
            initiallyRequested:
                EnginePreferenceScope.maybeOf(context)?.enabled ?? false,
            engineToggle: _engineToggle,
            engineScore: _engineScore,
            onExploreSuggestion: _playSuggestedMoves,
            onSuggestionArrowsChanged: _onSuggestionArrowsChanged,
          ),
        ),
        details: _details(session),
      ),
    );
  }

  /// Puts the evaluation bar to the right of the board while the engine is
  /// on. Its space is kept while the engine is off, so the board never
  /// changes size or moves when the engine is switched.
  Widget _boardWithEvaluation(Widget board) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 4.0;
      final engine = _engineScore.value;
      final hasSpace =
          widget.engineFactory != null &&
          constraints.maxWidth > EvaluationBar.width * 6;
      final size = hasSpace
          ? constraints.maxWidth - EvaluationBar.width - gap
          : constraints.maxWidth;
      return SizedBox(
        height: size,
        child: Row(
          children: [
            SizedBox(width: size, child: board),
            if (hasSpace && engine.running) ...[
              const SizedBox(width: gap),
              SizedBox(
                width: EvaluationBar.width,
                height: size,
                child: EvaluationBar(
                  score: engine.score,
                  orientation: _orientation,
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _analysisHeader() => Row(
    children: [
      IconButton(
        tooltip: widget.returnLabel,
        onPressed: _returning ? null : _return,
        icon: _returning
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.arrow_back),
      ),
      Expanded(
        child: Text(
          'Analysis',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      ValueListenableBuilder<EngineToggleState>(
        valueListenable: _engineToggle,
        builder: (context, engine, _) => Semantics(
          label: 'Local engine analysis',
          toggled: engine.on,
          excludeSemantics: true,
          child: IconButton(
            key: const ValueKey<String>('engine-toggle'),
            tooltip: engine.on ? 'Turn engine off' : 'Turn engine on',
            isSelected: engine.on,
            onPressed: engine.enabled && !_returning
                ? () => _toggleEngine(!engine.on)
                : null,
            icon: const Icon(Icons.memory_outlined),
            selectedIcon: const Icon(Icons.memory),
          ),
        ),
      ),
      PopupMenuButton<VoidCallback>(
        tooltip: 'Analysis actions',
        enabled: !_returning,
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 200),
        onSelected: (run) => run(),
        itemBuilder: (context) => _menuItems(),
      ),
    ],
  );

  /// Every analysis action, engine ones first while the engine is on.
  List<PopupMenuEntry<VoidCallback>> _menuItems() {
    final session = _session;
    final engineActions =
        _analysisKey.currentState?.engineActions ?? const <EngineAction>[];
    final canEdit = session != null && !_blocked && session.root.isNotEmpty;
    final current = canEdit && _lineView == null
        ? currentExplorationMoveLabel(session)
        : null;
    return [
      for (final action in engineActions)
        _menuItem(action.icon, action.label, action.run),
      if (engineActions.isNotEmpty) const PopupMenuDivider(),
      _menuItem(
        Icons.flip_camera_android_outlined,
        'Flip board',
        () => setState(() {
          _orientation = _orientation == PuzzleSide.white
              ? PuzzleSide.black
              : PuzzleSide.white;
        }),
      ),
      _menuItem(
        _compactBoard ? Icons.expand : Icons.compress,
        _compactBoard ? 'Expand board' : 'Compact board',
        () => setState(() => _compactBoard = !_compactBoard),
      ),
      _menuItem(
        Icons.restart_alt,
        'Reset board',
        () => _showLinePly(_lineLength),
        key: 'analysis-menu-reset',
      ),
      const PopupMenuDivider(),
      if (current != null)
        _menuItem(
          Icons.delete_outline,
          'Delete from $current',
          () => _deleteVariation(session!.currentPath),
          key: 'analysis-menu-delete',
        ),
      _menuItem(
        Icons.delete_sweep_outlined,
        'Clear exploration',
        _clearExploration,
        key: 'analysis-menu-clear',
        enabled: canEdit,
      ),
    ];
  }

  PopupMenuItem<VoidCallback> _menuItem(
    IconData icon,
    String label,
    VoidCallback run, {
    String? key,
    bool enabled = true,
  }) => PopupMenuItem(
    key: key == null ? null : ValueKey<String>(key),
    value: run,
    enabled: enabled,
    child: _AnalysisMenuLabel(icon: icon, label: label),
  );

  /// Pinned at the bottom of the screen, within reach of the thumb.
  Widget _treeControls(ExplorationSession session) {
    final canNext =
        _lineView != null || session.canNext || _nextLineMove != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _navigationButton(
          tooltip: 'First move',
          icon: Icons.first_page,
          enabled: _shownPly != 0,
          onPressed: _stepToFirst,
        ),
        _navigationButton(
          tooltip: 'Previous move',
          icon: Icons.chevron_left,
          enabled: _shownPly != 0,
          onPressed: _stepBack,
        ),
        _navigationButton(
          tooltip: 'Next move',
          icon: Icons.chevron_right,
          enabled: canNext,
          onPressed: _stepForward,
        ),
        _navigationButton(
          tooltip: 'Last move',
          icon: Icons.last_page,
          enabled: canNext,
          onPressed: _stepToLast,
        ),
      ],
    );
  }

  Widget _navigationButton({
    required String tooltip,
    required IconData icon,
    required bool enabled,
    required VoidCallback onPressed,
  }) => IconButton(
    tooltip: tooltip,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    onPressed: enabled && !_loadFailed && !_returning ? onPressed : null,
    icon: Icon(icon),
  );

  static String _placeName(ExplorationOrigin origin) =>
      origin.label.trim().isEmpty ? 'starting position' : origin.label;

  Widget _details(ExplorationSession session) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      children: [
        // The line that led here, from the start of the block, so the
        // analysis carries the whole game rather than starting mid-air.
        // Its moves can be tapped to go back to an earlier position.
        BookLineTable(
          origin: widget.origin,
          // Only one move is marked: none here once the learner's own moves
          // are on the board.
          currentPly: _shownPly ?? -1,
          onSelectPly: _showLinePly,
        ),
        if (_lineLength > 0) const Divider(height: 9),
        ExplorationMoveTree(
          session: session,
          onSelectPath: (path) =>
              _navigate((session) => session.selectPath(path)),
          onDeleteBranch: _returning || _loadFailed ? null : _deleteVariation,
        ),
        if (widget.persistenceMessage != null || widget.repository == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              widget.persistenceMessage ??
                  'Temporary exploration · moves are not saved after leaving',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_failureMessage case final message?) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          if (_loadFailed)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _retryLoad,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry loading draft'),
              ),
            ),
          if (_saveFailed)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _retrySave,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Retry save'),
              ),
            ),
        ],
        if (widget.bookContext != null) ...[
          const SizedBox(height: 12),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Explore another book move'),
            subtitle: Text('Book context at ${_placeName(widget.origin)}'),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: widget.bookContext!,
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _messageFor(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '');
    return message.length > 180 ? '${message.substring(0, 177)}…' : message;
  }
}

final class _AnalysisMenuLabel extends StatelessWidget {
  const _AnalysisMenuLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      Flexible(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}
