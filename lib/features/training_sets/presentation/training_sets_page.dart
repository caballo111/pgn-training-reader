import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/time/app_clock.dart';
import '../../../core/utilities/id_generator.dart';
import '../../../domain/library/pgn_index_repository.dart';
import '../../../domain/library/pgn_source_repository.dart';
import '../../../domain/training/puzzle_completion_policy.dart';
import '../../../domain/training/training_set.dart';
import '../../../domain/training/lifecycle_status.dart';
import '../../../domain/training/training_set_repository.dart';
import '../../../domain/chess_content/chess_content_repository.dart';
import '../../../domain/analysis/analysis_engine.dart';
import '../../../domain/analysis/exploration_repository.dart';
import '../../../domain/training/training_repository.dart';
import '../../../domain/training/training_session_service.dart';
import '../../../domain/training/training_set_item.dart';
import '../application/training_set_editor_controller.dart';
import '../application/training_set_overview.dart';
import 'training_set_editor_page.dart';
import '../../training_session/application/active_session_controller.dart';
import '../../training_session/presentation/active_session_page.dart';
import '../../training_session/presentation/cycle_complete_view.dart';
import '../../puzzle_solver/application/puzzle_solver_controller.dart';
import '../../progress_reports/application/progress_report_controller.dart';
import '../../progress_reports/presentation/progress_report_page.dart';

final class TrainingSetsPage extends StatefulWidget {
  const TrainingSetsPage({
    super.key,
    required this.repository,
    required this.indexRepository,
    this.sourceRepository,
    required this.trainingRepository,
    required this.sessionService,
    required this.contentRepository,
    required this.evaluatorFactory,
    required this.clock,
    required this.idGenerator,
    this.explorationRepository,
    this.analysisEngineFactory,
  });
  final TrainingSetRepository repository;
  final PgnIndexRepository indexRepository;
  final PgnSourceRepository? sourceRepository;
  final TrainingRepository trainingRepository;
  final TrainingSessionService sessionService;
  final ChessContentRepository contentRepository;
  final PuzzleEvaluatorFactory evaluatorFactory;
  final AppClock clock;
  final IdGenerator idGenerator;
  final ExplorationRepository? explorationRepository;
  final AnalysisEngineFactory? analysisEngineFactory;

  @override
  State<TrainingSetsPage> createState() => _TrainingSetsPageState();
}

final class _TrainingSetsPageState extends State<TrainingSetsPage> {
  late Future<List<TrainingSet>> _sets = widget.repository.listSets();
  final Map<String, Future<TrainingSetOverview?>> _overviews = {};
  final Set<String> _removing = {};
  void _reload() => setState(() {
    _sets = widget.repository.listSets();
    _overviews.clear();
  });

  /// Where [set] stands, or null when its cycles couldn't be read.
  Future<TrainingSetOverview?> _overviewFor(TrainingSet set) =>
      _overviews.putIfAbsent(set.id, () async {
        try {
          return await loadTrainingSetOverview(
            repository: widget.trainingRepository,
            trainingSetId: set.id,
          );
        } catch (_) {
          return null;
        }
      });

  Future<void> _edit([TrainingSet? set]) async {
    final controller = TrainingSetEditorController(
      repository: widget.repository,
      clock: widget.clock,
      idGenerator: widget.idGenerator,
      set: set,
    );
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TrainingSetEditorPage(
          controller: controller,
          indexRepository: widget.indexRepository,
          sourceRepository: widget.sourceRepository,
        ),
      ),
    );
    controller.dispose();
    if (saved == true && mounted) _reload();
  }

  Future<void> _archive(TrainingSet set) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive training set?'),
        content: Text(
          '“${set.name}” will be kept with its history and removed from active editing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.repository.archiveSet(
      id: set.id,
      archivedAt: widget.clock.utcNow,
    );
    if (mounted) _reload();
  }

  Future<void> _remove(TrainingSet set) async {
    if (_removing.contains(set.id)) return;
    setState(() => _removing.add(set.id));
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remove training set?'),
          content: Text(
            '“${set.name}” will be removed from this list and can no longer be trained. '
            'Your imported content and saved training history will be kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await widget.repository.removeSet(
        id: set.id,
        removedAt: widget.clock.utcNow,
      );
      if (mounted) _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not remove the training set. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _removing.remove(set.id));
    }
  }

  /// Starts or resumes a cycle. [nextCyclePolicy] carries the last cycle's
  /// policy when the person starts the next cycle from its end screen.
  Future<void> _train(
    TrainingSet set, {
    PuzzleCompletionPolicy? nextCyclePolicy,
  }) async {
    final cycles = await widget.trainingRepository.listCycles(set.id);
    final hasActiveCycle = cycles.any(
      (cycle) => cycle.status == CycleStatus.active,
    );
    final policy = hasActiveCycle
        ? PuzzleCompletionPolicy.allMoves
        : nextCyclePolicy ?? await _chooseCompletionPolicy();
    if (policy == null || !mounted) return;
    final controller = ActiveSessionController(
      trainingSet: set,
      sessionService: widget.sessionService,
      repository: widget.trainingRepository,
      contentRepository: widget.contentRepository,
      clock: widget.clock,
      evaluatorFactory: widget.evaluatorFactory,
      completionPolicy: policy,
    );
    var startNextCycle = false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActiveSessionPage(
          controller: controller,
          explorationRepository: widget.explorationRepository,
          analysisEngineFactory: widget.analysisEngineFactory,
          explorationScopeIdResolver: _explorationScopeIdFor,
          onStartNextCycle: () => startNextCycle = true,
        ),
      ),
    );
    final finishedPolicy = controller.effectivePolicy;
    controller.dispose();
    if (!mounted) return;
    _reload();
    if (startNextCycle) {
      await _train(set, nextCyclePolicy: finishedPolicy);
    }
  }

  Future<String?> _explorationScopeIdFor(TrainingSetItem item) async {
    final sources = widget.sourceRepository;
    if (sources == null) return null;
    try {
      final block = await widget.indexRepository.getById(item.blockId);
      if (block == null) return null;
      final source = await sources.getById(block.sourceId);
      final fingerprint = source?.fingerprint;
      if (source == null ||
          source.importState != 'indexed' ||
          fingerprint == null ||
          fingerprint.isEmpty) {
        return null;
      }
      return jsonEncode([block.id, block.sourceId, fingerprint]);
    } catch (_) {
      return null;
    }
  }

  Future<PuzzleCompletionPolicy?> _chooseCompletionPolicy() =>
      showDialog<PuzzleCompletionPolicy>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Choose completion policy'),
          children: [
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.pop(context, PuzzleCompletionPolicy.keyMoves),
              child: const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Key Moves'),
                subtitle: Text(
                  'Complete at an authored ✔ marker; use the full line when none exists.',
                ),
              ),
            ),
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.pop(context, PuzzleCompletionPolicy.allMoves),
              child: const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('All Moves'),
                subtitle: Text('Complete the full authored continuation.'),
              ),
            ),
          ],
        ),
      );

  Future<void> _report(TrainingSet set) async {
    final controller = ProgressReportController(
      trainingSetId: set.id,
      repository: widget.trainingRepository,
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProgressReportPage(
          controller: controller,
          trainingSetName: set.name,
        ),
      ),
    );
    controller.dispose();
  }

  Widget _setMenu(TrainingSet set) => PopupMenuButton<String>(
    tooltip: 'Set options',
    enabled: !_removing.contains(set.id),
    onSelected: (action) {
      if (action == 'report') _report(set);
      if (action == 'edit') _edit(set);
      if (action == 'archive') _archive(set);
      if (action == 'remove') _remove(set);
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'report', child: Text('Progress report')),
      if (set.status == TrainingSetStatus.active) ...[
        const PopupMenuItem(value: 'edit', child: Text('Edit')),
        const PopupMenuItem(value: 'archive', child: Text('Archive')),
      ],
      const PopupMenuItem(value: 'remove', child: Text('Remove')),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Training sets')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _edit(),
      icon: const Icon(Icons.add),
      label: const Text('New set'),
    ),
    body: FutureBuilder<List<TrainingSet>>(
      future: _sets,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Could not load training sets: ${snapshot.error}'),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final sets = snapshot.data!;
        if (sets.isEmpty) {
          return const Center(
            child: Text('Create a training set from your imported content.'),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
          children: [
            for (final set in sets)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FutureBuilder<TrainingSetOverview?>(
                  future: _overviewFor(set),
                  builder: (context, snapshot) => _TrainingSetCard(
                    set: set,
                    overview: snapshot.data,
                    loading:
                        snapshot.connectionState != ConnectionState.done,
                    onTrain: _removing.contains(set.id)
                        ? null
                        : () => _train(set),
                    menu: _setMenu(set),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// One training set: where its cycle stands, and the one action that fits.
final class _TrainingSetCard extends StatelessWidget {
  const _TrainingSetCard({
    required this.set,
    required this.overview,
    required this.loading,
    required this.onTrain,
    required this.menu,
  });

  final TrainingSet set;
  final TrainingSetOverview? overview;
  final bool loading;
  final VoidCallback? onTrain;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overview = this.overview;
    final archived = set.status == TrainingSetStatus.archived;
    final total = set.items.length;
    final items = '$total ${total == 1 ? 'item' : 'items'}';
    final inProgress = overview?.phase == TrainingSetPhase.inProgress;
    final done = (overview?.doneCount ?? 0).clamp(0, total);
    final status = _status(total, done, items);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(set.name, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(status, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
                menu,
              ],
            ),
            if (inProgress && !archived && total > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 12, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: done / total,
                    minHeight: 6,
                    semanticsLabel: 'Cycle progress',
                    semanticsValue: '$done of $total done',
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  Expanded(child: _detail(context, muted)),
                  const SizedBox(width: 8),
                  _action(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _status(int total, int done, String items) {
    final overview = this.overview;
    if (set.status == TrainingSetStatus.archived) return items;
    if (overview == null) {
      final scored = set.items.where(_isPuzzle).length;
      return '$items · $scored scored';
    }
    switch (overview.phase) {
      case TrainingSetPhase.inProgress:
        return 'Cycle ${overview.cycleNumber} · $done of $total done';
      case TrainingSetPhase.finished:
        return 'Cycle ${overview.cycleNumber} finished · $items';
      case TrainingSetPhase.notStarted:
        final started = overview.nextCycleNumber > 1;
        return '${started ? 'No finished cycle yet' : 'Not started'} · $items';
    }
  }

  static bool _isPuzzle(TrainingSetItem item) =>
      item.contentType.name == 'puzzle';

  Widget _detail(BuildContext context, TextStyle? muted) {
    final overview = this.overview;
    if (overview == null) return const SizedBox.shrink();
    switch (overview.phase) {
      case TrainingSetPhase.inProgress:
        final soFar = overview.soFar;
        if (soFar == null) return const SizedBox.shrink();
        final colors = Theme.of(context).colorScheme;
        final points = soFar.accuracyChangePoints;
        final mark = points > 0
            ? '▲ $points'
            : points < 0
            ? '▼ ${points.abs()}'
            : '=';
        return Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${(soFar.currentAccuracy * 100).round()}% so far ',
              ),
              TextSpan(
                text: points == 0 ? '$mark ' : '$mark pts ',
                style: TextStyle(
                  color: points > 0
                      ? colors.primary
                      : points < 0
                      ? colors.tertiary
                      : colors.onSurfaceVariant,
                ),
              ),
              TextSpan(
                text: 'vs cycle ${overview.previousCycleNumber}',
                style: muted,
              ),
            ],
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        );
      case TrainingSetPhase.finished:
        final summary = overview.lastSummary;
        if (summary == null) return const SizedBox.shrink();
        final accuracy = summary.accuracyPercent;
        return Text(
          [
            if (accuracy != null) 'Last cycle ${accuracy.round()}%',
            '${formatCycleTime(summary.totalActiveTime)} total',
          ].join(' · '),
          style: Theme.of(context).textTheme.bodyMedium,
        );
      case TrainingSetPhase.notStarted:
        return Text(
          'You choose how items count as done when you start',
          style: muted,
        );
    }
  }

  Widget _action() {
    if (set.status == TrainingSetStatus.archived) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Text('Archived'),
      );
    }
    final overview = this.overview;
    if (loading) {
      return const SizedBox(height: 40);
    }
    if (overview == null) {
      return FilledButton.tonal(
        onPressed: onTrain,
        child: const Text('Train'),
      );
    }
    if (overview.phase == TrainingSetPhase.inProgress) {
      return FilledButton.icon(
        onPressed: onTrain,
        icon: const Icon(Icons.play_arrow),
        label: const Text('Resume'),
      );
    }
    final label = overview.nextCycleNumber > 1
        ? 'Start cycle ${overview.nextCycleNumber}'
        : 'Start';
    return FilledButton.tonal(onPressed: onTrain, child: Text(label));
  }
}
