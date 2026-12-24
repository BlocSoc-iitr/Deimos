import 'dart:io';

import 'package:Deimos/utils/benchmark_references.dart';
import 'package:Deimos/utils/circuit_registry.dart';
import 'package:Deimos/utils/circuit_utils.dart';
import 'package:flutter_test/flutter_test.dart';

const _runAllCounts = {'arkworks': 48, 'rapidsnark': 48, 'barretenberg': 63, 'cairo': 7, 'imp1': 48, 'provekit': 28};

List<String> _files(String framework, String algorithm, String input) {
  final size = input.split(' ').last;
  switch (framework) {
    case 'arkworks':
    case 'rapidsnark':
      return [CircuitUtils.getZkeyPath(algorithm, input)];
    case 'imp1':
      final name = CircuitUtils.getImp1CircuitName(algorithm, input);
      return ['assets/groth16/zkey/$name.zkey', 'assets/groth16/vk/${name}_vk.json', 'assets/groth16/wtns/$name.wtns'];
    case 'provekit':
      final name = CircuitUtils.getProveKitCircuitName(algorithm, input);
      return ['assets/provekit/$name.pkp', 'assets/provekit/$name.pkv'];
    case 'barretenberg':
      final name = algorithm == 'RescuePrime' ? 'rescue_prime' : algorithm.toLowerCase();
      final kind = size.endsWith('f') ? 'field' : 'bytes';
      final path = 'assets/barretenberg/${name}_${kind}_${size.replaceAll('f', '')}';
      return ['$path.json', '$path.srs'];
    default:
      return [];
  }
}

void main() {
  test('every framework in the menu has circuits, and the other way round', () {
    expect(CircuitRegistry.circuits.keys.toSet(), BenchmarkReferences.frameworks.map((f) => f.id).toSet());
    expect(BenchmarkReferences.baselineTotalMs.keys.toSet(), CircuitRegistry.circuits.keys.toSet());
  });

  test('every circuit has a family', () {
    for (final algorithm in CircuitRegistry.circuits.values.expand((a) => a)) {
      expect(BenchmarkReferences.getCircuitFamily(algorithm), isNot('Circuit'),
          reason: 'add $algorithm to _circuitFamilies in benchmark_references.dart');
    }
  });

  test('every circuit has its files in the app', () {
    final missing = <String>{
      for (final MapEntry(key: framework, value: algorithms) in CircuitRegistry.circuits.entries)
        for (final algorithm in algorithms)
          for (final input in CircuitRegistry.inputsFor(framework, algorithm))
            for (final file in _files(framework, algorithm, input))
              if (!File(file).existsSync()) file,
    };
    expect(missing, isEmpty, reason: 'add these files, or remove the circuit from circuit_registry.dart');
  });

  test('every input size has a file', () {
    for (final MapEntry(key: folder, value: sizes) in CircuitRegistry.inputSizes.entries) {
      for (final size in sizes) {
        expect(File('inputs/$folder/input$size.json').existsSync(), isTrue, reason: 'inputs/$folder/input$size.json');
      }
    }
  });

  test('Run All covers the same circuits as before', () {
    final counts = <String, int>{};
    for (final item in CircuitRegistry.getFullBenchmarkSuite()) {
      counts[item.framework] = (counts[item.framework] ?? 0) + 1;
    }
    expect(counts, _runAllCounts);
  });
}
