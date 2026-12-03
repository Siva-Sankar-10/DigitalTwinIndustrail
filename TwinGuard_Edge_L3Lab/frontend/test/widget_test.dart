import 'package:edge/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> openPhoneApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TwinGuardApp());
    await tester.pumpAndSettle();
  }

  testWidgets('phone sign-in exposes backend and account fields', (
    tester,
  ) async {
    await openPhoneApp(tester);

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Backend server'), findsOneWidget);
    expect(find.text('Connect to backend'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign in securely'), findsOneWidget);
  });

  testWidgets('invalid backend address shows a useful error', (tester) async {
    await openPhoneApp(tester);

    await tester.enterText(find.byType(TextField).first, 'not a server URL');
    await tester.tap(find.text('Connect to backend'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a server address'), findsOneWidget);
  });
}
