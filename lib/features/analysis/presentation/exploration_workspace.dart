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
    this.engineWasEnabled = false,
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
  final bool engineWasEnabled;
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

  @override
  void initState() {
    super.initState();
    _loadFuture = _loadDraft();
  }

  @override
  void didUpdateWidget(covariant ExplorationWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.origin.identityKey != widget.origin.identityKey) {
      _session = null;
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
        !listEquals(previous.moves, session.moves);
    setState(() {
      _session = session;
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
      final session = _session;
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
    if (engineMoves.isNotEmpty) return List.unmodifiable(engineMoves);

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
    if (session == null || _loadFailed || _returning) return;
    try {
      _undoSession = null;
      _accept(session.playUci(uci));
    } on ArgumentError catch (error) {
      setState(() => _failureMessage = _messageFor(error));
    }
  }

  void _playSuggestedMoves(List<String> moves) {
    final current = _session;
    if (current == null || _loadFailed || _returning) return;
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
    if (current == null || _loadFailed || _returning) return;
    _undoSession = current;
    _accept(current.deleteVariation(path));
    _offerUndo('Variation deleted');
  }

  void _clearExploration() {
    final current = _session;
    if (current == null || current.root.isEmpty || _loadFailed || _returning) {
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
            if (previous == null || _returning || !mounted) return;
            _undoSession = null;
            _accept(previous);
          },
        ),
      ),
    );
  }

  void _navigate(ExplorationSession Function(ExplorationSession) transform) {
    final session = _session;
    if (session == null || _loadFailed || _returning) return;
    _accept(transform(session));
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
              widget.origin.identityKey != originKey ||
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
              widget.origin.identityKey != originKey ||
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
    final from = widget.origin.label.trim().isEmpty
        ? 'starting position'
        : widget.origin.label;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_return());
      },
      child: StudyLayout(
        compactBoard: _compactBoard,
        header: _analysisHeader(),
        board: ExplorationBoard(
          session: session,
          orientation: _orientation,
          arrows: _arrowsFor(session),
          enabled: !_loadFailed && !_returning,
          onMove: _play,
        ),
        controls: Row(children: [Expanded(child: _treeControls(session))]),
        controlCount: 4,
        tools: AbsorbPointer(
          absorbing: _returning,
          child: AnalysisPanel(
            key: _analysisKey,
            startingFen: widget.origin.startingFen,
            moves: session.moves,
            engineFactory: widget.engineFactory,
            compact: true,
            engineToggle: _engineToggle,
            onExploreSuggestion: _playSuggestedMoves,
            onSuggestionArrowsChanged: _onSuggestionArrowsChanged,
          ),
        ),
        details: _details(session, from),
      ),
    );
  }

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
                ? () => unawaited(
                    _analysisKey.currentState?.setEngineRequested(!engine.on),
                  )
                : null,
            icon: const Icon(Icons.memory_outlined),
            selectedIcon: const Icon(Icons.memory),
          ),
        ),
      ),
      PopupMenuButton<String>(
        tooltip: 'Analysis actions',
        enabled: !_returning,
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(minWidth: 200),
        onSelected: (action) {
          switch (action) {
            case 'flip':
              setState(() {
                _orientation = _orientation == PuzzleSide.white
                    ? PuzzleSide.black
                    : PuzzleSide.white;
              });
              break;
            case 'compact':
              setState(() => _compactBoard = !_compactBoard);
              break;
            case 'reset':
              _navigate((session) => session.first());
              break;
            case 'clear':
              _clearExploration();
              break;
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: 'flip',
            child: _AnalysisMenuLabel(
              icon: Icons.flip_camera_android_outlined,
              label: 'Flip board',
            ),
          ),
          PopupMenuItem(
            value: 'compact',
            child: _AnalysisMenuLabel(
              icon: _compactBoard ? Icons.expand : Icons.compress,
              label: _compactBoard ? 'Expand board' : 'Compact board',
            ),
          ),
          const PopupMenuItem(
            value: 'reset',
            key: ValueKey<String>('analysis-menu-reset'),
            child: _AnalysisMenuLabel(
              icon: Icons.restart_alt,
              label: 'Reset board',
            ),
          ),
          PopupMenuItem(
            value: 'clear',
            key: const ValueKey<String>('analysis-menu-clear'),
            enabled:
                !_loadFailed &&
                !_returning &&
                (_session?.root.isNotEmpty ?? false),
            child: const _AnalysisMenuLabel(
              icon: Icons.restart_alt,
              label: 'Clear exploration',
            ),
          ),
        ],
      ),
    ],
  );

  Widget _treeControls(ExplorationSession session) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      _navigationButton(
        tooltip: 'First personal move',
        icon: Icons.first_page,
        enabled: session.currentPath.isNotEmpty,
        onPressed: () => _navigate((session) => session.first()),
      ),
      _navigationButton(
        tooltip: 'Previous personal move',
        icon: Icons.chevron_left,
        enabled: session.canPrevious,
        onPressed: () => _navigate((session) => session.previous()),
      ),
      _navigationButton(
        tooltip: 'Next personal move',
        icon: Icons.chevron_right,
        enabled: session.canNext,
        onPressed: () => _navigate((session) => session.next()),
      ),
      _navigationButton(
        tooltip: 'Last personal move',
        icon: Icons.last_page,
        enabled: session.canNext,
        onPressed: () => _navigate((session) => session.last()),
      ),
    ],
  );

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

  Widget _details(ExplorationSession session, String from) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      children: [
        // The line that led here, from the start of the block, so the
        // analysis carries the whole game rather than starting mid-air.
        BookLineTable(origin: widget.origin),
        Text(
          'Exploring from $from',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (widget.persistenceMessage != null || widget.repository == null)
          Text(
            widget.persistenceMessage ??
                'Temporary exploration · moves are not saved after leaving',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (widget.engineWasEnabled)
          Text(
            'Engine paused on entry · enable it to continue analysis',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 8),
        ExplorationMoveTree(
          session: session,
          onSelectPath: (path) =>
              _navigate((session) => session.selectPath(path)),
          onSelectBranch: (index) => _navigate(
            (session) => session.selectPath([...session.currentPath, index]),
          ),
          onDeleteBranch: _returning || _loadFailed ? null : _deleteVariation,
          onClearExploration: _returning || _loadFailed
              ? null
              : _clearExploration,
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
            subtitle: Text('Book context at $from'),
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
