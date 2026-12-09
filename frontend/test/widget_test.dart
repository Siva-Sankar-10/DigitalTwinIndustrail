import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edge/main.dart';

void main() {
  Future<void> openApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TwinGuardApp());
    await tester.pumpAndSettle();
  }

  testWidgets('TwinGuard dashboard loads with four bottom destinations', (
    tester,
  ) async {
    await openApp(tester);

    expect(find.text('Network Overview'), findsOneWidget);
    expect(find.text('Live infrastructure'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Network'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
  });

  testWidgets('Device inventory is available from More', (tester) async {
    await openApp(tester);

    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Devices').last);
    await tester.pumpAndSettle();

    expect(find.text('Network Discovery'), findsOneWidget);
    expect(find.text('Detect Networks'), findsOneWidget);
    expect(find.text('Scan Selected Network'), findsOneWidget);
  });

  testWidgets('Network monitoring is a primary navigation destination', (
    tester,
  ) async {
    await openApp(tester);

    await tester.tap(find.byIcon(Icons.lan_rounded).last);
    await tester.pumpAndSettle();

    expect(find.text('Network Monitoring'), findsOneWidget);
    expect(find.text('Internet bandwidth'), findsOneWidget);
    expect(find.text('Connected network interfaces'), findsOneWidget);
    expect(find.text('Known discovered networks'), findsOneWidget);
  });

  testWidgets('Settings exposes appearance and the app manual', (tester) async {
    await openApp(tester);

    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    final settingsTile = find.text('Settings & manual');
    await tester.ensureVisible(settingsTile);
    await tester.tap(settingsTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('How TwinGuard works'), findsOneWidget);
    expect(find.text('Open app manual'), findsOneWidget);
  });
}
