import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgntrainingreader/shared/presentation/study_action_toolbar.dart';

Widget _host(Widget toolbar) => MaterialApp(
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(12), child: toolbar),
  ),
);

void _useSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('menu comes first and navigation is grouped at the end', (
    tester,
  ) async {
    _useSize(tester, const Size(320, 640));
    final actions = <String>[];
    await tester.pumpWidget(
      _host(
        StudyActionToolbar(
          onPreviousBlock: () => actions.add('previous'),
          onToggleMode: () => actions.add('toggle'),
          onReset: () => actions.add('reset'),
          onNextBlock: () => actions.add('next'),
          onFlip: () => actions.add('flip'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final more = tester.getRect(find.byTooltip('More board actions'));
    final mode = tester.getRect(find.byTooltip('Switch to solve mode'));
    final reset = tester.getRect(find.byTooltip('Reset board'));
    final previous = tester.getRect(find.byTooltip('Previous block'));
    final next = tester.getRect(find.byTooltip('Next block'));

    // The menu never sits beside Next: it always takes the first slot.
    expect(more.left, 16);
    expect(mode.left, greaterThanOrEqualTo(more.right));
    expect(reset.left, greaterThanOrEqualTo(mode.right));
    expect(previous.left, greaterThanOrEqualTo(reset.right));
    expect(next.left, previous.right);
    expect(next.right, 304);
    for (final rect in [more, previous, next]) {
      expect(rect.width, greaterThanOrEqualTo(48));
    }

    // Labelled actions say what they do under the icon.
    expect(find.text('Solve'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(find.byTooltip('Flip board'), findsNothing);

    await tester.tap(find.byTooltip('Switch to solve mode'));
    await tester.tap(find.byTooltip('Reset board'));
    await tester.tap(find.byTooltip('Previous block'));
    await tester.tap(find.byTooltip('Next block'));
    expect(actions, ['toggle', 'reset', 'previous', 'next']);

    await tester.tap(find.byTooltip('More board actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flip board'));
    await tester.pumpAndSettle();
    expect(actions.last, 'flip');
    expect(tester.takeException(), isNull);
  });

  testWidgets('primary actions take the labelled slots first', (tester) async {
    _useSize(tester, const Size(360, 640));
    final actions = <String>[];
    await tester.pumpWidget(
      _host(
        StudyActionToolbar(
          onToggleMode: () => actions.add('toggle'),
          onReset: () => actions.add('reset'),
          onAnalyze: () => actions.add('analyze'),
          primaryActions: [
            StudyMenuAction(
              'Hint',
              Icons.lightbulb_outline,
              () => actions.add('hint'),
              shortLabel: 'Hint',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Hint'), findsOneWidget);
    expect(find.byTooltip('Switch to solve mode'), findsOneWidget);
    expect(find.byTooltip('Reset board'), findsNothing);
    expect(find.byTooltip('Analyze position'), findsNothing);

    await tester.tap(find.byTooltip('Hint'));
    await tester.tap(find.byTooltip('More board actions'));
    await tester.pumpAndSettle();
    expect(find.text('Reset board'), findsOneWidget);
    await tester.tap(find.text('Analyze position'));
    await tester.pumpAndSettle();
    expect(actions, ['hint', 'analyze']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow panes keep one labelled action', (tester) async {
    _useSize(tester, const Size(260, 640));
    await tester.pumpWidget(
      _host(
        StudyActionToolbar(
          onPreviousBlock: () {},
          onNextBlock: () {},
          onToggleMode: () {},
          onReset: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Switch to solve mode'), findsOneWidget);
    expect(find.byTooltip('Reset board'), findsNothing);
    await tester.tap(find.byTooltip('More board actions'));
    await tester.pumpAndSettle();
    expect(find.text('Reset board'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a block at the end disables only that direction', (
    tester,
  ) async {
    var next = 0;
    await tester.pumpWidget(
      _host(StudyActionToolbar(onNextBlock: () => next++)),
    );
    await tester.pumpAndSettle();

    final previous = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.skip_previous),
        matching: find.byType(IconButton),
      ),
    );
    expect(previous.onPressed, isNull);
    await tester.tap(find.byTooltip('Next block'));
    expect(next, 1);
  });

  testWidgets('screens without block navigation leave it out', (tester) async {
    await tester.pumpWidget(
      _host(
        StudyActionToolbar(
          showBlockNavigation: false,
          onPreviousBlock: () {},
          onNextBlock: () {},
          onToggleMode: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Previous block'), findsNothing);
    expect(find.byTooltip('Next block'), findsNothing);
    expect(find.byTooltip('Switch to solve mode'), findsOneWidget);
  });

  testWidgets('a labelled Next leaves out an unusable Previous', (
    tester,
  ) async {
    _useSize(tester, const Size(360, 640));
    var next = 0;
    await tester.pumpWidget(
      _host(
        StudyActionToolbar(
          labelNextBlock: true,
          showBlockNavigation: true,
          nextLabel: 'Next exercise',
          onNextBlock: () => next++,
          onAnalyze: () {},
          primaryActions: [
            StudyMenuAction(
              'Try again',
              Icons.replay,
              () {},
              shortLabel: 'Try again',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Previous block'), findsNothing);
    expect(find.text('Next exercise'), findsOneWidget);
    expect(find.byTooltip('Try again'), findsOneWidget);
    expect(find.byTooltip('Analyze position'), findsOneWidget);
    await tester.tap(find.byTooltip('Next exercise'));
    expect(next, 1);
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(390.0, 1.0), (360.0, 1.3), (320.0, 1.5)]) {
    testWidgets('Next shows its whole label at ${width}px, text x$scale', (
      tester,
    ) async {
      _useSize(tester, Size(width, 640));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: StudyActionToolbar(
                labelNextBlock: true,
                showBlockNavigation: true,
                nextLabel: 'Next exercise',
                onNextBlock: () {},
                onReset: () {},
                onAnalyze: () {},
                onFlip: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final label = find.text('Next exercise');
      expect(
        tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
        isFalse,
      );
      final button = tester.getRect(find.byType(FilledButton));
      final text = tester.getRect(label);
      expect(text.left, greaterThanOrEqualTo(button.left));
      expect(text.right, lessThan(button.right));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('solving swaps the mode action to the book', (tester) async {
    var read = false;
    await tester.pumpWidget(
      _host(StudyActionToolbar(solving: true, onToggleMode: () => read = true)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(StudySolveIcon), findsNothing);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
    expect(find.byTooltip('More board actions'), findsNothing);

    await tester.tap(find.byTooltip('Switch to read mode'));
    expect(read, isTrue);
  });

  testWidgets('toolbar with no actions takes no space', (tester) async {
    await tester.pumpWidget(_host(const StudyActionToolbar()));
    expect(tester.getSize(find.byType(StudyActionToolbar)), Size.zero);
    expect(find.byType(IconButton), findsNothing);
    expect(find.byType(PopupMenuButton<int>), findsNothing);
  });
}
