import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../lib/utils/circuit_registry.dart';

void main() {
  for (final system in ['arkworks', 'rapidsnark']) {
    for (final algorithm in CircuitRegistry.circuits[system]!) {
      for (final inputName in CircuitRegistry.inputsFor(system, algorithm)) {
        stdout.writeln([
          '${CircuitRegistry.groth16Name(algorithm, inputName)}/$system',
          CircuitRegistry.zkeyPath(algorithm, inputName),
          CircuitRegistry.inputPath(inputName),
        ].join('\t'));
      }
    }
  }
}
