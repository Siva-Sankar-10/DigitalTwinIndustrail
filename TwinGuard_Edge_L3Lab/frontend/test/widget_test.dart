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

  testWidgets('phone sign-in keeps backend URL behind connection controls', (
    tester,
  ) async {
    await openPhoneApp(tester);

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Connect to backend'), findsOneWidget);
    expect(find.text('Change server'), findsOneWidget);
    expect(find.text('Backend URL'), findsNothing);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Sign in securely'), findsOneWidget);
  });

  testWidgets('server URL is only shown when changing backend', (tester) async {
    await openPhoneApp(tester);

    await tester.tap(find.text('Change server'));
    await tester.pumpAndSettle();

    expect(find.text('Backend URL'), findsOneWidget);
    expect(find.text('Save and connect'), findsOneWidget);
  });
}
