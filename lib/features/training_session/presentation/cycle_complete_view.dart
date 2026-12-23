import 'package:flutter/material.dart';

import '../../../domain/training/cycle_comparison.dart';
import '../../../domain/training/progress_calculator.dart';
import '../application/cycle_summary.dart';

/// The end of a cycle: how it went against the last one, and what's next.
///
/// [summary] is null when the numbers couldn't be loaded; the screen then
/// still confirms the cycle and offers the next steps.
final class CycleCompleteView extends StatelessWidget {
  const CycleCompleteView({
    super.key,
    required this.setName,
    required this.itemCount,
    required this.summary,
    this.onStartNextCycle,
    this.onViewReport,
  });

  final String setName;
  final int itemCount;
  final CycleCompleteSummary? summary;
  final VoidCallback? onStartNextCycle;
  final VoidCallback? onViewReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = this.summary;
    final previousNumber = summary?.previousNumber;
    final title = summary == null
        ? 'Cycle complete'
        : 'Cycle ${summary.cycleNumber} complete';
    final subtitle = [
      setName,
      '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
      if (previousNumber != null) 'compared with cycle $previousNumber',
    ].join(' · ');
    final nextLabel = summary == null
        ? 'Start next cycle'
        : 'Start cycle ${summary.cycleNumber + 1}';
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            children: [
              Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.headlineMedium),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              if (summary == null)
                const Text('You completed every item in this cycle.')
              else
                CycleSummaryDetails(summary: summary),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (onStartNextCycle != null)
                  FilledButton(
                    onPressed: onStartNextCycle,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: Text(nextLabel),
                  ),
                if (onStartNextCycle != null && onViewReport != null)
                  const SizedBox(height: 10),
                if (onViewReport != null)
                  OutlinedButton(
                    onPressed: onViewReport,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: const Text('View full report'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A cycle's headline numbers and how they changed since the last one.
///
/// Shared by the end-of-cycle screen and the progress report.
final class CycleSummaryDetails extends StatelessWidget {
  const CycleSummaryDetails({super.key, required this.summary});

  final CycleCompleteSummary summary;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _MetricRow(
        current: summary.current,
        compared: summary.comparedCurrent,
        previous: summary.previous,
      ),
      if (summary.history.length > 1) ...[
        const SizedBox(height: 24),
        _AccuracyHistory(history: summary.history),
      ],
      if (summary.itemChanges case final changes?) ...[
        const SizedBox(height: 24),
        _ItemChanges(changes: changes),
      ],
    ],
  );
}

enum _Trend { better, same, worse, none }

final class _Metric {
  const _Metric({
    required this.label,
    required this.value,
    this.change,
    this.spokenChange,
    this.trend = _Trend.none,
  });

  final String label;
  final String value;
  final String? change;
  final String? spokenChange;
  final _Trend trend;
}

final class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.current,
    required this.compared,
    required this.previous,
  });

  /// The numbers shown.
  final ProgressSummary current;

  /// The numbers the change since [previous] is measured from.
  final ProgressSummary compared;
  final ProgressSummary? previous;

  @override
  Widget build(BuildContext context) {
    final previous = this.previous;
    final metrics = [
      _accuracyMetric(
        current.accuracyPercent,
        compared.accuracyPercent,
        previous?.accuracyPercent,
      ),
      _timeMetric(
        current.totalActiveTime,
        compared.totalActiveTime,
        previous?.totalActiveTime,
      ),
      _hintMetric(current.hintCount, compared.hintCount, previous?.hintCount),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < metrics.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _MetricTile(metric: metrics[i])),
        ],
      ],
    );
  }

  static _Metric _accuracyMetric(
    double? shown,
    double? current,
    double? previous,
  ) {
    final value = shown == null ? '–' : '${shown.round()}%';
    if (current == null || previous == null) {
      return _Metric(label: 'Accuracy', value: value);
    }
    final points = (current - previous).round();
    if (points == 0) {
      return _Metric(
        label: 'Accuracy',
        value: value,
        change: 'Same',
        spokenChange: 'same as last cycle',
        trend: _Trend.same,
      );
    }
    final up = points > 0;
    final size = points.abs();
    return _Metric(
      label: 'Accuracy',
      value: value,
      change: '${up ? '▲' : '▼'} $size ${size == 1 ? 'pt' : 'pts'}',
      spokenChange:
          '${up ? 'up' : 'down'} $size ${size == 1 ? 'point' : 'points'}',
      trend: up ? _Trend.better : _Trend.worse,
    );
  }

  static _Metric _timeMetric(
    Duration shown,
    Duration current,
    Duration? previous,
  ) {
    final value = formatCycleTime(shown);
    if (previous == null) return _Metric(label: 'Time', value: value);
    final minutes = (current - previous).inMinutes;
    if (minutes == 0) {
      return _Metric(
        label: 'Time',
        value: value,
        change: 'About the same',
        spokenChange: 'about the same as last cycle',
        trend: _Trend.same,
      );
    }
    final faster = minutes < 0;
    final change = '${minutes.abs()} min ${faster ? 'faster' : 'slower'}';
    return _Metric(
      label: 'Time',
      value: value,
      change: change,
      spokenChange: change,
      trend: faster ? _Trend.better : _Trend.worse,
    );
  }

  static _Metric _hintMetric(int shown, int current, int? previous) {
    final value = '$shown';
    if (previous == null) return _Metric(label: 'Hints', value: value);
    final difference = current - previous;
    if (difference == 0) {
      return _Metric(
        label: 'Hints',
        value: value,
        change: 'Same',
        spokenChange: 'same as last cycle',
        trend: _Trend.same,
      );
    }
    final fewer = difference < 0;
    final change = '${difference.abs()} ${fewer ? 'fewer' : 'more'}';
    return _Metric(
      label: 'Hints',
      value: value,
      change: change,
      spokenChange: change,
      trend: fewer ? _Trend.better : _Trend.worse,
    );
  }
}

final class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric});

  final _Metric metric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final change = metric.change;
    return Semantics(
      container: true,
      label: [
        '${metric.label} ${metric.value}',
        ?metric.spokenChange,
      ].join(', '),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                metric.label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  metric.value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (change != null) ...[
                const SizedBox(height: 4),
                Text(
                  change,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _trendColor(theme.colorScheme, metric.trend),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Color _trendColor(ColorScheme colors, _Trend trend) => switch (trend) {
  _Trend.better => colors.primary,
  _Trend.worse => colors.tertiary,
  _Trend.same || _Trend.none => colors.onSurfaceVariant,
};

final class _AccuracyHistory extends StatelessWidget {
  const _AccuracyHistory({required this.history});

  final List<CycleAccuracy> history;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: 'Accuracy by cycle',
      value: [
        for (final cycle in history)
          'Cycle ${cycle.number} ${_percent(cycle.accuracyPercent)}',
      ].join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Accuracy by cycle', style: theme.textTheme.titleSmall),
          const SizedBox(height: 10),
          for (final cycle in history)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 72,
                    child: Text(
                      'Cycle ${cycle.number}',
                      style: cycle.isCurrent
                          ? theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            )
                          : theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: LinearProgressIndicator(
                        value: (cycle.accuracyPercent ?? 0) / 100,
                        minHeight: 14,
                        color: cycle.isCurrent
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text(
                      _percent(cycle.accuracyPercent),
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _percent(double? value) =>
      value == null ? '–' : '${value.round()}%';
}

final class _ItemChanges extends StatelessWidget {
  const _ItemChanges({required this.changes});

  final ItemChangeCounts changes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    String items(int count) => '$count ${count == 1 ? 'item' : 'items'}';
    final rows = [
      ('▲', 'Better on ${items(changes.better)}', colors.primary),
      ('=', 'Same on ${items(changes.same)}', colors.onSurfaceVariant),
      ('▼', 'Worse on ${items(changes.worse)}', colors.tertiary),
    ];
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              leading: ExcludeSemantics(
                child: Text(rows[i].$1, style: TextStyle(color: rows[i].$3)),
              ),
              minLeadingWidth: 16,
              title: Text(rows[i].$2),
            ),
          ],
        ],
      ),
    );
  }
}

/// Active time as hours and minutes, or minutes and seconds under an hour.
String formatCycleTime(Duration value) {
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60);
  if (hours > 0) return '${hours}h ${minutes}m';
  final seconds = value.inSeconds.remainder(60);
  if (minutes > 0) return '${minutes}m ${seconds}s';
  return '${seconds}s';
}
