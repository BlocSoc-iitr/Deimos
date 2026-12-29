import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Deimos/main.dart';
import 'package:Deimos/models/benchmark_item.dart';
import 'package:Deimos/pages/batch_execution_page.dart';
import 'package:Deimos/pages/proof_result_page.dart';
import 'package:Deimos/utils/circuit_registry.dart';
import 'package:flutter/foundation.dart';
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

Future<void> _waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _waitFor(WidgetTester tester, Finder finder) => _waitUntil(tester, () => finder.evaluate().isNotEmpty);

void _bundleKeys(WidgetTester tester, List<String> keys) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, handler, message) {
    final asset = channel == 'flutter/assets' ? utf8.decode(message!.buffer.asUint8List()) : '';
    if (keys.contains(asset)) return Future.value(ByteData(8));
    if (asset != 'AssetManifest.bin') return handler?.call(message);
    return Future.value(const StandardMessageCodec().encodeMessage({for (final key in keys) key: [{'asset': key}]}));
  };
  rootBundle.clear();
  addTearDown(() {
    messenger.allMessagesHandler = null;
    rootBundle.clear();
  });
}

Future<void> _goBack(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator)).pop();
  await tester.pumpAndSettle();
}

const _mb = 1024 * 1024;

class _FakeFile extends Fake implements File {
  _FakeFile(this.path, [this.lines = const []]);

  @override
  final String path;
  final List<String> lines;

  @override
  List<String> readAsLinesSync({Encoding encoding = utf8}) => lines;

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async => '';

  @override
  Future<File> writeAsBytes(List<int> bytes, {FileMode mode = FileMode.write, bool flush = false}) async => this;
}

base class _Files extends IOOverrides {
  _Files(this.memory);

  final List<String> Function() memory;

  @override
  File createFile(String path) {
    if (path == '/proc/self/status') return _FakeFile(path, memory());
    return path.startsWith('/documents/') ? _FakeFile(path) : super.createFile(path);
  }
}

List<String> _fakePhone(WidgetTester tester, {bool Function(int proof)? verifies, Future<void> Function()? proving}) {
  final proofs = <String>[];
  var used = 300 * _mb;
  Future<Object?> prove(String method, Object? proof) async {
    proofs.add(method);
    if (used < 900 * _mb) used = 900 * _mb;
    // The stopwatch runs in real time. This makes the first measured proof the middle one.
    sleep(Duration(milliseconds: const [0, 20, 0, 40][(proofs.length - 1) % 4]));
    await (proving?.call() ?? Future<void>.delayed(const Duration(milliseconds: 250)));
    // After the warm-up, the phone still holds the memory of its key.
    used = (proofs.length % 4 == 1 ? 1059 : 300) * _mb;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return proof;
  }

  bool valid() {
    sleep(const Duration(milliseconds: 5));
    return verifies?.call(proofs.length) ?? true;
  }

  final coordinate = '1' * 77;

  // Android's own peak still holds an earlier, larger proof. The app must not report it.
  IOOverrides.global = _Files(() => ['VmHWM: ${1314 * 1024} kB', 'VmRSS: ${used ~/ 1024} kB']);
  final messenger = tester.binding.defaultBinaryMessenger;
  void answer(String channel, Future<Object?>? Function(MethodCall) handler) =>
      messenger.setMockMethodCallHandler(MethodChannel(channel), handler);
  answer('plugins.flutter.io/path_provider', (call) async => call.method == 'getApplicationDocumentsDirectory' ? '/documents' : throw MissingPluginException());
  answer('com.deimos.imp1/prover', (call) async => call.method == 'generateProof'
      ? await prove(call.method, {'proof': 'x' * 700, 'publicInputs': '[]', 'provingTimeMs': 1})
      : {'isValid': valid(), 'verificationTimeMs': 1});
  answer('mopro_flutter', (call) async => switch (call.method) {
        'generateGroth16Proof' => await prove(call.method, {
            'proof': {
              'a': {'x': coordinate, 'y': coordinate, 'z': '1'},
              'b': {'x': [coordinate, coordinate], 'y': [coordinate, coordinate], 'z': ['1', '0']},
              'c': {'x': coordinate, 'y': coordinate, 'z': '1'},
              'protocol': 'groth16',
              'curve': 'bn128',
            },
            'inputs': ['1'],
          }),
        'generateBarretenbergProof' => await prove(call.method, Uint8List(2048)),
        'generateRisc0Proof' => await prove(call.method, {'receipt': Uint8List(3072)}),
        'generateCairoProof' => await prove(call.method, {'proof': Uint8List(4096)}),
        'generateProveKitProof' => await prove(call.method, {'proof': Uint8List(5120)}),
        'getBarretenbergVerificationKey' => Uint8List(1),
        'verifyGroth16Proof' || 'verifyBarretenbergProof' => valid(),
        'verifyRisc0Proof' => {'isValid': valid(), 'output': Uint8List(32)},
        'verifyCairoProof' || 'verifyProveKitProof' => {'is_valid': valid()},
        'getIOSMemoryUsage' => {'used': used, 'total': 6000 * _mb},
        _ => null,
      });

  _bundleKeys(tester, ['assets/groth16/zkey/sha256_16.zkey']);
  addTearDown(() {
    IOOverrides.global = null;
    for (final channel in ['plugins.flutter.io/path_provider', 'com.deimos.imp1/prover', 'mopro_flutter']) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
  });
  return proofs;
}

// The app takes a test for a simulator. So this shows for every result that it would save.
final _saved = find.text("Not uploaded: simulators don't send results");

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

String _shownAfter(WidgetTester tester, String label) {
  final texts = [for (final text in tester.widgetList<Text>(find.byType(Text))) text.data];
  return texts[texts.indexOf(label) + 1]!;
}

int _elapsedMs(WidgetTester tester) {
  final shown = _shownAfter(tester, 'ELAPSED');
  return shown.endsWith('ms')
      ? int.parse(shown.substring(0, shown.length - 2))
      : (double.parse(shown.substring(0, shown.length - 1)) * 1000).round();
}

void main() {
  for (final phone in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a single run and Run All report the same size and memory on ${phone.name}', (tester) async {
      debugDefaultTargetPlatformOverride = phone;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _openMenu(tester);
      _fakePhone(tester);
      await _pick(tester, 'Select backend', 'Arkworks');
      await _pick(tester, 'Select algorithm', 'SHA256');
      await tester.tap(find.textContaining('EXECUTE'));
      await _waitFor(tester, _saved);
      final single = [for (final text in ['900.00 MB', '0.25 KB']) find.text(text).evaluate().length];

      await _goBack(tester);
      await tester.tap(find.text('RUN ALL'));
      await _waitFor(tester, find.textContaining('PROOF '));
      final all = [for (final text in ['MEM 900.0MB', 'PROOF 0.25KB']) find.text(text).evaluate().length];
      await _leave(tester);
      debugDefaultTargetPlatformOverride = null;
      expect((single: single, all: all).toString(), (single: [1, 1], all: [1, 1]).toString());
    });
  }

  testWidgets('every system shows the real size of its proof, once', (tester) async {
    await _openMenu(tester);
    _fakePhone(tester);
    final shown = <String, List<String?>>{};
    for (final (system, circuit) in [
      ('Arkworks', 'SHA256'),
      ('Rapidsnark', 'SHA256'),
      ('IMP1', 'SHA256'),
      ('Barretenberg', 'SHA256'),
      ('RISC Zero', 'SHA256'),
      ('Cairo-M', 'SHA256'),
      ('ProveKit', 'MiMC'),
    ]) {
      await _pick(tester, '01', system);
      await _pick(tester, '02', circuit);
      await tester.tap(find.textContaining('EXECUTE'));
      await _waitFor(tester, _saved);
      shown[system] = [for (final text in tester.widgetList<Text>(find.textContaining(RegExp(r'\d KB|bytes')))) text.data];
      await _goBack(tester);
    }
    expect(shown, {
      'Arkworks': ['0.25 KB'],
      'Rapidsnark': ['0.25 KB'],
      'IMP1': ['0.25 KB'],
      'Barretenberg': ['2.00 KB'],
      'RISC Zero': ['3.00 KB'],
      'Cairo-M': ['4.00 KB'],
      'ProveKit': ['5.00 KB'],
    });
  });

  testWidgets('while the proofs run, the screen shows how many are done, the time and the memory', (tester) async {
    await _openMenu(tester);
    var held = Completer<void>();
    final proofs = _fakePhone(tester, proving: () => held.future);
    await _pick(tester, 'Select backend', 'Arkworks');
    await _pick(tester, 'Select algorithm', 'SHA256');
    await tester.tap(find.textContaining('EXECUTE'));

    final shown = <(String, String)>[];
    final passed = <int>[];
    for (var proof = 1; proof <= 4; proof++) {
      await _waitUntil(tester, () => proofs.length >= proof);
      await tester.pump(const Duration(seconds: 1));
      final before = _elapsedMs(tester);
      sleep(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 100));
      passed.add(_elapsedMs(tester) - before);
      shown.add((_shownAfter(tester, 'PROGRESS'), _shownAfter(tester, 'RAM')));
      final running = held;
      held = Completer<void>();
      running.complete();
      await tester.pump(const Duration(milliseconds: 50));
    }
    await _waitFor(tester, _saved);

    expect(shown, [('0%', '900.00 MB'), ('25%', '1059.00 MB'), ('50%', '900.00 MB'), ('75%', '900.00 MB')]);
    // From one second on, the time is shown in steps of 10 ms.
    expect(passed, everyElement(greaterThanOrEqualTo(50)));
  });

  testWidgets('a result shows the whole time, the number of proofs and when it was measured', (tester) async {
    await _openMenu(tester);
    final proofs = _fakePhone(tester);
    await _pick(tester, 'Select backend', 'Arkworks');
    await _pick(tester, 'Select algorithm', 'SHA256');
    final trials = _shownAfter(tester, 'TRIALS');
    await tester.tap(find.textContaining('EXECUTE'));
    await _waitFor(tester, _saved);
    await tester.pumpAndSettle();
    expect(trials, startsWith('${proofs.length},'));
    int ms(String label) => int.parse(_shownAfter(tester, label));
    expect(ms('VERIFY'), greaterThan(0));
    expect(ms('TOTAL TIME'), ms('PROOF GEN') + ms('VERIFY'));

    final timestamps = <String>[];
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.textContaining('View Proof Data'));
      await tester.pumpAndSettle();
      final data = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      timestamps.add(RegExp(r'Timestamp: \d+').stringMatch(data)!);
      await _goBack(tester);
      sleep(const Duration(milliseconds: 5));
    }
    expect(timestamps.last, timestamps.first);
  });

  testWidgets('Run All shows no time for a circuit that has not run', (tester) async {
    await _openMenu(tester);
    _fakePhone(tester);
    await tester.tap(find.text('RUN ALL'));
    await _waitFor(tester, find.text('RUNNING'));
    final times = [for (final text in tester.widgetList<Text>(find.textContaining(RegExp('^(GEN|VER) ')))) text.data];
    await _leave(tester);
    expect(times, isNotEmpty);
    expect(times, everyElement(isNot(contains('0ms'))));
  });

  testWidgets('one proof that fails its check fails the whole benchmark on both screens', (tester) async {
    await _openMenu(tester);
    final proofs = _fakePhone(tester, verifies: (proof) => proof != 3);
    await _pick(tester, 'Select backend', 'Arkworks');
    await _pick(tester, 'Select algorithm', 'SHA256');
    await tester.tap(find.textContaining('EXECUTE'));
    await _waitFor(tester, find.textContaining('failed verification'));
    await tester.pumpAndSettle();
    expect(find.textContaining('failed verification'), findsOneWidget);
    expect(_saved, findsNothing);
    expect(find.text('● FAILED'), findsOneWidget);
    expect(find.text('● COMPLETE'), findsNothing);
    expect(find.byIcon(Icons.check), findsNothing);

    await _goBack(tester);
    proofs.clear();
    await tester.tap(find.text('RUN ALL'));
    await _waitFor(tester, find.text('FAILED'));
    expect(find.text('FAILED'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('an unknown circuit or an unreadable input stops with an error, and nothing is saved', (tester) async {
    await _openMenu(tester);
    final proofs = _fakePhone(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    for (final (framework, circuit, values, named) in [
      for (final framework in CircuitRegistry.circuits.keys) (framework, 'MD5', ['1'], 'MD5'),
      for (final framework in CircuitRegistry.circuits.keys) (framework, CircuitRegistry.circuits[framework]!.first, ['abc'], 'abc'),
      ('risc0', 'SHA256', ['300'], '300'),
      ('risc0', 'SHA256', <String>[], 'empty'),
    ]) {
      final input = InputData(name: 'Input 16', description: '', values: values);
      navigator.push(MaterialPageRoute<void>(
          builder: (_) => ProofResultPage(framework: framework, algorithm: circuit, selectedInputName: input.name, selectedInputData: input)));
      await _waitFor(tester, find.textContaining('Error'));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('Error.*$named')), findsOneWidget, reason: '$framework $circuit $values');
      expect(find.text('● COMPLETE'), findsNothing);
      expect(_saved, findsNothing);
      await _goBack(tester);
    }

    navigator.push(MaterialPageRoute<void>(
        builder: (_) => BatchExecutionPage(allInputs: [InputData(name: 'Input 16', description: '', values: ['abc'])])));
    await _waitFor(tester, find.textContaining('ERR: '));
    expect(find.textContaining(RegExp('ERR: .*abc')), findsWidgets);
    expect(proofs, isEmpty);
    await _leave(tester);
  });

  testWidgets('the largest byte input can be selected', (tester) async {
    await _openMenu(tester);
    await _pick(tester, 'Select backend', 'Barretenberg');
    await _pick(tester, 'Select algorithm', 'SHA256');
    await tester.tap(find.text('Bytes'));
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
    await _pick(tester, 'Bytes', 'Input 1024');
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
    _bundleKeys(tester, []);
    await tester.tap(find.textContaining('EXECUTE'));
    await _waitFor(tester, find.textContaining('fetch_keys.sh'));
    expect(find.textContaining('sha256_16.zkey is missing: run tool/fetch_keys.sh'), findsOneWidget);
  });

  testWidgets('Run All without the keys names the command that gets them', (tester) async {
    await _openMenu(tester);
    _bundleKeys(tester, []);
    await tester.tap(find.text('RUN ALL'));
    await _waitFor(tester, find.textContaining('fetch_keys.sh'));
    expect(find.textContaining('is missing: run tool/fetch_keys.sh'), findsWidgets);
    await _leave(tester);
  });
}
