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

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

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

/// A phone where an earlier proof used 1314 MB. Its provers use 900 MB, and give it back before they answer.
/// The first measured proof still finds 1059 MB from the one before it.
/// Returns the circuits' provers that were called.
List<String> _fakePhone(WidgetTester tester, {bool Function(int proof)? verifies}) {
  final proofs = <String>[];
  var used = 300 * _mb;
  Future<Object?> prove(String method, Object? proof) async {
    proofs.add(method);
    if (used < 900 * _mb) used = 900 * _mb;
    // The stopwatch runs in real time. This makes the first measured proof the middle one.
    sleep(Duration(milliseconds: const [0, 20, 0, 40][(proofs.length - 1) % 4]));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    used = (proofs.length % 4 == 1 ? 1059 : 300) * _mb;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return proof;
  }

  bool valid() => verifies?.call(proofs.length) ?? true;
  final coordinate = '1' * 77;

  IOOverrides.global = _Files(() => ['VmHWM: ${1314 * 1024} kB', 'VmRSS: ${used ~/ 1024} kB']);
  final messenger = tester.binding.defaultBinaryMessenger;
  void answer(String channel, Future<Object?>? Function(MethodCall) handler) =>
      messenger.setMockMethodCallHandler(MethodChannel(channel), handler);
  answer('plugins.flutter.io/path_provider', (call) async => call.method == 'getApplicationDocumentsDirectory' ? '/documents' : throw MissingPluginException());
  answer('com.deimos.imp1/prover', (call) async => call.method == 'generateProof'
      ? await prove(call.method, {'proof': 'x' * 700, 'publicInputs': '[]', 'provingTimeMs': 1, 'proofSizeBytes': 700})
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

  const key = 'assets/groth16/zkey/sha256_16.zkey';
  messenger.allMessagesHandler = (channel, handler, message) {
    final asset = channel == 'flutter/assets' ? utf8.decode(message!.buffer.asUint8List()) : '';
    if (asset == key) return Future.value(ByteData(8));
    final reply = handler?.call(message);
    if (asset != 'AssetManifest.bin') return reply;
    const codec = StandardMessageCodec();
    return reply!.then((manifest) => codec.encodeMessage({...codec.decodeMessage(manifest) as Map, key: [{'asset': key}]}));
  };
  rootBundle.clear();
  addTearDown(() {
    IOOverrides.global = null;
    messenger.allMessagesHandler = null;
    for (final channel in ['plugins.flutter.io/path_provider', 'com.deimos.imp1/prover', 'mopro_flutter']) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
    rootBundle.clear();
  });
  return proofs;
}

// The app takes a test for a simulator. So this shows for every result that it would save.
final _saved = find.text("Not uploaded: simulators don't send results");

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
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

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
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
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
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

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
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
    for (final (framework, circuit, value, named) in [
      for (final framework in CircuitRegistry.circuits.keys) (framework, 'MD5', '1', 'MD5'),
      for (final framework in CircuitRegistry.circuits.keys) (framework, CircuitRegistry.circuits[framework]!.first, 'abc', 'abc'),
      ('risc0', 'SHA256', '300', '300'),
    ]) {
      final input = InputData(name: 'Input 16', description: '', values: [value]);
      navigator.push(MaterialPageRoute<void>(
          builder: (_) => ProofResultPage(framework: framework, algorithm: circuit, selectedInputName: input.name, selectedInputData: input)));
      await _waitFor(tester, find.textContaining('Error'));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('Error.*$named')), findsOneWidget, reason: '$framework $circuit $value');
      expect(find.text('● COMPLETE'), findsNothing);
      expect(_saved, findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();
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
