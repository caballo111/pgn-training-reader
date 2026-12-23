/// Sign that marks solution moves in a PGN unless its import says otherwise.
const defaultSolutionMarker = '✔';

const maximumSolutionMarkerLength = 16;

/// Explains why [value] cannot be used as a solution sign, or returns `null`.
///
/// An empty sign is valid and means the PGN does not mark its solutions.
String? solutionMarkerError(String value) {
  final marker = value.trim();
  if (marker.length > maximumSolutionMarkerLength) {
    return 'Use at most $maximumSolutionMarkerLength characters.';
  }
  if (marker.contains(RegExp(r'[\s{}]'))) {
    return 'Use one sign without spaces or braces.';
  }
  return null;
}
