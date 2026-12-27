import 'dart:convert';
import 'dart:io';

import 'package:Deimos/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openMenu(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.runAsync(() async {
    await tester.pumpWidget(const MyApp());
    await Future<void>.delayed(const Duration(seconds: 3));
  });
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String placeholder, String choice) async {
  await tester.tap(find.text(placeholder));
  await tester.pumpAndSettle();
  await tester.tap(find.text(choice).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the largest byte input can be selected', (tester) async {
    await _openMenu(tester);
    await _pick(tester, 'Select backend', 'Barretenberg');
    await _pick(tester, 'Select algorithm', 'SHA256');
    await tester.tap(find.text('Field vector'));
    await tester.pumpAndSettle();
    expect(find.text('Input 1024'), findsWidgets);
  });

  testWidgets('RISC Zero proves the whole message and shows the hash', (tester) async {
    final messages = <List<int>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mopro_flutter'), (call) async {
      switch (call.method) {
        case 'generateRisc0Proof':
          messages.add(call.arguments['message']);
          return {'receipt': Uint8List(1)};
        case 'verifyRisc0Proof':
          return {'isValid': true, 'output': Uint8List.fromList([0, 10, 255])};
      }
      return null;
    });

    await _openMenu(tester);
    await _pick(tester, 'Select backend', 'RISC Zero');
    await _pick(tester, 'Select algorithm', 'SHA256');
    await _pick(tester, 'Field vector', 'Input 1024');
    await tester.tap(find.textContaining('EXECUTE'));
    for (var i = 0; i < 100 && find.text('● COMPLETE').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final input = jsonDecode(File('inputs/bytes/input1024.json').readAsStringSync())['in'] as List;
    expect(messages, everyElement([for (final value in input) int.parse(value)]));
    expect(messages, isNotEmpty);
    expect(find.textContaining('000aff'), findsOneWidget);
  });
}
