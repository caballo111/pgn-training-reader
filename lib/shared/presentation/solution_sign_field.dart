import 'package:flutter/material.dart';

import '../../domain/chess_content/solution_marker.dart';

/// Edits the sign one PGN uses to mark its solution moves.
final class SolutionSignField extends StatelessWidget {
  const SolutionSignField({
    super.key,
    required this.initialValue,
    required this.onChanged,
  });

  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: initialValue,
    onChanged: onChanged,
    autocorrect: false,
    enableSuggestions: false,
    autovalidateMode: AutovalidateMode.always,
    validator: (value) => solutionMarkerError(value ?? ''),
    decoration: const InputDecoration(
      labelText: 'Solution sign',
      helperText:
          'The sign this PGN uses in comments to mark the answer. '
          'Leave empty if it has none.',
      helperMaxLines: 3,
      border: OutlineInputBorder(),
    ),
  );
}
