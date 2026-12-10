import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuromedex/screens/welcome_screen.dart';

void main() {
  testWidgets('NeuroMedX renderiza la bienvenida y libera sus animaciones', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));

    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(AnimatedBuilder), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(find.byType(WelcomeScreen), findsNothing);
    expect(tester.takeException(), isNull);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
