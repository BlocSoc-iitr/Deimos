import 'dart:convert';
import 'dart:io';

import 'package:Deimos/main.dart';
import 'package:flutter/material.dart';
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

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Like an app that was built without the keys, also when they are on this computer.
void _removeKeys(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, handler, message) {
    final isManifest = channel == 'flutter/assets' && utf8.decode(message!.buffer.asUint8List()) == 'AssetManifest.bin';
    return isManifest ? Future.value(const StandardMessageCodec().encodeMessage({})) : handler?.call(message);
  };
  rootBundle.clear();
  addTearDown(() {
    messenger.allMessagesHandler = null;
    rootBundle.clear();
  });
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
    await _waitFor(tester, find.text('● COMPLETE'));

    final input = jsonDecode(File('inputs/bytes/input1024.json').readAsStringSync())['in'] as List;
    expect(messages, everyElement([for (final value in input) int.parse(value)]));
    expect(messages, isNotEmpty);
    expect(find.textContaining('000aff'), findsOneWidget);
  });

  testWidgets('a proof without its key names the command that gets it', (tester) async {
    await _openMenu(tester);
    await _pick(tester, 'Select backend', 'Arkworks');
    await _pick(tester, 'Select algorithm', 'SHA256');
    _removeKeys(tester);
    await tester.tap(find.textContaining('EXECUTE'));
    await _waitFor(tester, find.textContaining('fetch_keys.sh'));
    expect(find.textContaining('sha256_16.zkey is missing: run tool/fetch_keys.sh'), findsOneWidget);
  });

  testWidgets('Run All without the keys names the command that gets them', (tester) async {
    await _openMenu(tester);
    _removeKeys(tester);
    await tester.tap(find.text('RUN ALL'));
    await _waitFor(tester, find.textContaining('fetch_keys.sh'));
    expect(find.textContaining('is missing: run tool/fetch_keys.sh'), findsWidgets);

    // Leaves during the next proof: in the pause before it, the page doesn't notice that it is gone.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 300));
  });
}
