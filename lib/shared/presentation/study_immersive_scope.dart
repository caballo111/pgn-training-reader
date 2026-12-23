import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Lets a full-screen study surface, such as analysis, hide its hosts' app
/// bars so the screen has one header and one back action.
///
/// The value counts the surfaces that currently ask for full screen. Hosts
/// keep the same widget structure either way, so nothing below them remounts
/// when the app bar comes and goes.
final class StudyImmersiveScope extends InheritedWidget {
  const StudyImmersiveScope({
    required this.requests,
    required super.child,
    super.key,
  });

  final ValueNotifier<int> requests;

  @override
  bool updateShouldNotify(StudyImmersiveScope oldWidget) =>
      !identical(requests, oldWidget.requests);
}

/// Asks every enclosing [StudyImmersiveScope] for full screen while mounted,
/// so a reader nested inside a training session hides both app bars.
///
/// Requests change after the current frame, because the hosts rebuild their
/// app bars in response and must not do so while this subtree is building or
/// being removed.
final class StudyImmersiveRequest extends StatefulWidget {
  const StudyImmersiveRequest({required this.child, super.key});

  final Widget child;

  @override
  State<StudyImmersiveRequest> createState() => _StudyImmersiveRequestState();
}

final class _StudyImmersiveRequestState extends State<StudyImmersiveRequest> {
  List<ValueNotifier<int>>? _scopes;
  bool _requested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scopes != null) return;
    final scopes = <ValueNotifier<int>>[];
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is StudyImmersiveScope) scopes.add(widget.requests);
      return true;
    });
    _scopes = scopes;
    if (scopes.isEmpty) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _requested) return;
      _requested = true;
      for (final requests in scopes) {
        requests.value++;
      }
    });
  }

  @override
  void dispose() {
    final scopes = _scopes;
    if (scopes != null && _requested) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        for (final requests in scopes) {
          if (requests.value > 0) requests.value--;
        }
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
