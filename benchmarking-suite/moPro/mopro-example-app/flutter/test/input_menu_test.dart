import 'package:Deimos/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the largest byte input can be selected', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await tester.pumpWidget(const MyApp());
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    await tester.pumpAndSettle();

    Future<void> pick(String placeholder, String choice) async {
      await tester.tap(find.text(placeholder));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
    }

    await pick('Select backend', 'Barretenberg');
    await pick('Select algorithm', 'SHA256');
    await tester.tap(find.text('Field vector'));
    await tester.pumpAndSettle();
    expect(find.text('Input 1024'), findsWidgets);
  });
}
