import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the learner wants the local engine on in analysis.
///
/// One choice for the whole app, kept until the learner changes it. Only the
/// learner's own toggle writes it; pauses and failures do not.
final class EnginePreference {
  EnginePreference({SharedPreferences? preferences})
    : _preferences = preferences,
      _enabled = preferences?.getBool(_preferenceKey) ?? false;

  static const _preferenceKey = 'analysis.engineEnabled';
  final SharedPreferences? _preferences;
  bool _enabled;

  bool get enabled => _enabled;

  Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled) return;
    _enabled = enabled;
    await _preferences?.setBool(_preferenceKey, enabled);
  }
}

/// Makes the app's [EnginePreference] available to analysis workspaces.
final class EnginePreferenceScope extends InheritedWidget {
  const EnginePreferenceScope({
    required this.preference,
    required super.child,
    super.key,
  });

  final EnginePreference preference;

  static EnginePreference? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<EnginePreferenceScope>()
      ?.preference;

  @override
  bool updateShouldNotify(EnginePreferenceScope oldWidget) =>
      oldWidget.preference != preference;
}
