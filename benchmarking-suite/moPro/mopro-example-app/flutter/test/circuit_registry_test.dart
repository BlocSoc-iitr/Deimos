import 'dart:io';

import 'package:Deimos/utils/benchmark_references.dart';
import 'package:Deimos/utils/circuit_registry.dart';
import 'package:flutter_test/flutter_test.dart';

const _runAllCounts = {'arkworks': 48, 'rapidsnark': 48, 'barretenberg': 63, 'cairo': 7, 'imp1': 48, 'provekit': 28};

List<String> _files(String framework, String algorithm, String input) {
  switch (framework) {
    case 'arkworks':
    case 'rapidsnark':
      return [CircuitRegistry.zkeyPath(algorithm, input)];
    case 'imp1':
      final name = CircuitRegistry.groth16Name(algorithm, input);
      return ['assets/groth16/zkey/$name.zkey', 'assets/groth16/vk/${name}_vk.json', 'assets/groth16/wtns/$name.wtns'];
    case 'provekit':
      final name = CircuitRegistry.noirName(algorithm, input);
      return ['assets/provekit/$name.pkp', 'assets/provekit/$name.pkv'];
    case 'barretenberg':
      final settings = CircuitRegistry.barretenbergSettings(algorithm, input);
      return [settings.circuitPath, settings.srsPath];
    case 'cairo':
      return [CircuitRegistry.cairoSettings(algorithm, []).programPath];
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
    final keys = {for (final line in File('assets/groth16/zkey/SHA256SUMS').readAsLinesSync()) 'assets/groth16/zkey/${line.split(' ').last}'};
    final missing = <String>{
      for (final MapEntry(key: framework, value: algorithms) in CircuitRegistry.circuits.entries)
        for (final algorithm in algorithms)
          for (final input in CircuitRegistry.inputsFor(framework, algorithm))
            for (final file in _files(framework, algorithm, input))
              if (!(file.endsWith('.zkey') ? keys.contains(file) : File(file).existsSync())) file,
    };
    expect(missing, isEmpty, reason: 'add these files (a key to SHA256SUMS), or remove the circuit from circuit_registry.dart');
  });

  test('every input size has a file', () {
    for (final size in CircuitRegistry.inputSizes.values.expand((sizes) => sizes)) {
      final path = CircuitRegistry.inputPath('Input $size');
      expect(File(path).existsSync(), isTrue, reason: path);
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
