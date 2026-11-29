import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapiasizeclone/app.dart';

void main() {
  testWidgets('mobile inspection and profile sit above Android navigation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const TilapiaSizeApp(restoredAccount: {'username': 'Almonia'}));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Choose an image to inspect'), findsOneWidget);
    expect(find.text('Inspection result'), findsOneWidget);
    expect(find.text('Recent batches'), findsNothing);
    expect(tester.getBottomLeft(find.text('History')).dy, lessThan(776));
    final active = find.text('Active');
    final result = find.text('Inspection result');
    final cardPosition = tester.getTopLeft(active);
    tester.view.physicalSize = const Size(360, 1200);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(active), cardPosition);
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    final resultPosition = tester.getTopLeft(result);
    await tester.drag(active, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(active).dy, lessThan(cardPosition.dy));
    expect(tester.getTopLeft(result).dy, lessThan(resultPosition.dy));
    await tester.tap(find.text('Almonia'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Account details'), findsOneWidget);
    expect(find.text('Save profile'), findsOneWidget);
    expect(find.text('Admin Panel'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin can open the shared panel above logout on mobile', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const TilapiaSizeApp(restoredAccount: {
      'username': 'Almonia', 'role': 'admin',
    }));
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    final admin = find.text('Admin Panel');
    await tester.ensureVisible(admin);
    expect(tester.getCenter(admin).dy, lessThan(tester.getCenter(find.text('Log out')).dy));
    await tester.tap(admin);
    await tester.pumpAndSettle();
    expect(find.text('Registered users'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
