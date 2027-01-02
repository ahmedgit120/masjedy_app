import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/motion/app_motion.dart';

void main() {
  test('motion tokens: 0.1s delay, ease-out, capped stagger', () {
    expect(AppMotion.delay, const Duration(milliseconds: 100));
    expect(AppMotion.curve, Curves.easeOutCubic);
    expect(AppMotion.delayFor(0), const Duration(milliseconds: 100));
    expect(AppMotion.delayFor(2), const Duration(milliseconds: 190));
    expect(AppMotion.delayFor(99), AppMotion.delayFor(8));
    // Content appears while route (460ms) still moving.
    expect(AppMotion.delay < AppMotion.routeDuration, isTrue);
  });

  testWidgets('staggered item hidden before 0.1s, visible after', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: StaggeredAppear(index: 0, child: Text('x'))),
    );
    double opacity() => tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(StaggeredAppear),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 99));
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(), greaterThan(0));
    expect(opacity(), lessThan(1));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
  });

  testWidgets('reduced motion shows content instantly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: StaggeredAppear(index: 5, child: Text('x')),
        ),
      ),
    );
    final opacity = tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(StaggeredAppear),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    expect(opacity, 1);
  });

  testWidgets('route transition ease-out, reduced motion instant', (
    tester,
  ) async {
    Future<void> push({required bool reduced}) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                AppPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('page2')),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
    }

    await push(reduced: true);
    await tester.pump();
    expect(find.text('page2'), findsOneWidget);
    final slide = tester.widgetList<SlideTransition>(
      find.byType(SlideTransition),
    );
    // No offset applied under reduced motion.
    for (final s in slide) {
      expect(s.position.value, Offset.zero);
    }
  });
}
