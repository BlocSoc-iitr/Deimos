import 'dart:io';

// ignore: avoid_relative_lib_imports
import '../lib/utils/circuit_registry.dart';

void main() {
  for (final algorithm in CircuitRegistry.circuits['barretenberg']!) {
    for (final inputName in CircuitRegistry.inputsFor('barretenberg', algorithm)) {
      final settings = CircuitRegistry.barretenbergSettings(algorithm, inputName);
      stdout.writeln([
        CircuitRegistry.noirName(algorithm, inputName),
        settings.circuitPath,
        settings.srsPath,
        settings.onChain,
        settings.lowMemoryMode,
        CircuitRegistry.inputPath(inputName),
      ].join('\t'));
    }
  }
}
