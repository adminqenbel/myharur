import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myharur/core/brand/writing_wordmark.dart';
import 'package:myharur/features/splash/splash_gate.dart';

Widget app(Widget home) => MaterialApp(home: home);

void main() {
  setUp(SplashGate.debugReset);

  testWidgets(
      'one wordmark writes left to right and opens the app without a credits page',
      (tester) async {
    await tester.pumpWidget(app(const SplashGate(
        duration: Duration(seconds: 1),
        child: Scaffold(body: Text('APP HOME')))));
    expect(find.byType(WritingWordmark), findsOneWidget);
    expect(
        tester.widget<WritingWordmark>(find.byType(WritingWordmark)).progress,
        0);
    expect(find.text('MyHarur'), findsNothing);
    expect(find.text('Developed and managed by'), findsNothing);
    await tester.pump(const Duration(milliseconds: 350));
    final writing =
        tester.widget<WritingWordmark>(find.byType(WritingWordmark)).progress;
    expect(writing, greaterThan(0));
    expect(writing, lessThan(1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
        tester.widget<WritingWordmark>(find.byType(WritingWordmark)).progress,
        1);
    expect(find.text('Developed and managed by'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('APP HOME'), findsOneWidget);
  });

  testWidgets('tapping skips the writing animation', (tester) async {
    await tester.pumpWidget(app(const SplashGate(
        duration: Duration(seconds: 30),
        child: Scaffold(body: Text('APP HOME')))));
    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    expect(find.text('APP HOME'), findsOneWidget);
  });

  testWidgets('the wordmark sequence plays once per launch', (tester) async {
    const gate = SplashGate(
        duration: Duration(milliseconds: 300),
        child: Scaffold(body: Text('APP HOME')));
    await tester.pumpWidget(app(gate));
    await tester.pumpAndSettle();
    expect(find.text('APP HOME'), findsOneWidget);
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpWidget(app(gate));
    await tester.pump();
    expect(find.text('APP HOME'), findsOneWidget);
    expect(find.byType(WritingWordmark), findsNothing);
  });

  testWidgets(
      'reduced motion shows the finished mark and immediately moves into the app',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
        app(const SplashGate(child: Scaffold(body: Text('APP HOME')))));
    expect(
        tester.widget<WritingWordmark>(find.byType(WritingWordmark)).progress,
        1);
    expect(find.text('Developed and managed by'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('APP HOME'), findsOneWidget);
  });
}
